//
//  LocalSessionReader.swift
//  WingDeck
//
//  Macht aus den Statusdateien von `yerel` Sitzungen für den Abschnitt „Agenten“.
//

import Darwin
import Foundation

nonisolated enum LocalSessionReader {
    static func scan(directory: URL = LocalModelFolder.url, now: Date = Date(),
                     isAlive: (Int32, Date) -> Bool = isProcessAlive) -> [AgentSession] {
        LocalModelFolder.runs(in: directory, now: now).map { run in
            session(for: run, isAlive: isAlive(run.pid, run.startedAt))
        }
    }

    static func session(for run: LocalModelRun, isAlive: Bool) -> AgentSession {
        let state: AgentState = switch run.status {
        case .queued where isAlive: .queued
        case .running where isAlive: .working
        default: .finished
        }
        let launcher = launcher(run.starter)
        let parentID = parentID(launcher: launcher, session: run.starterSession)
        let project = AgentText.projectInfo(from: run.cwd)
        let line = activity(for: run, state: state)
        return AgentSession(
            id: "local:\(run.id)",
            tool: .local,
            parentID: parentID,
            title: AgentText.cleanLine(run.task),
            model: run.model.map(LocalModelName.display),
            project: project.name,
            projectPath: project.path,
            // Mit bekannter Sitzung nie zusätzlich raten.
            isDelegated: launcher != nil && parentID == nil,
            launcher: launcher,
            // In der Warteschlange steht das Modell noch nicht fest: Standard ist Bonsai.
            modelEmblem: LocalModelName.emblem(run.model ?? "bonsai"),
            state: state,
            activity: line,
            activities: [AgentActivity(id: run.id, timestamp: run.updatedAt, tool: "", summary: line)],
            startedAt: run.runningSinceAt ?? run.startedAt,
            updatedAt: run.updatedAt
        )
    }

    private static func activity(for run: LocalModelRun, state: AgentState) -> String {
        if state == .queued { return "Wartet auf anderen lokalen Auftrag" }
        if run.status == .failed { return "Fehlgeschlagen" }
        var facts: [String] = []
        if let parts = run.parts {
            if state == .finished {
                facts.append("\(parts) Teile")
            } else if run.isMerging == true {
                facts.append("Führt Teile zusammen")
            } else if let part = run.part {
                facts.append("Teil \(part)/\(parts)")
            }
        }
        if run.tokens > 0 {
            facts.append(LocalModelName.tokens(run.tokens))
            if let speed = run.tokensPerSecond { facts.append(LocalModelName.speed(speed)) }
        }
        if facts.isEmpty { return state == .finished ? "Abgeschlossen" : "Wartet auf erste Antwort" }
        return facts.joined(separator: " · ")
    }

    private static func launcher(_ name: String?) -> AgentTool? {
        switch name {
        case "claude": .claude
        case "codex": .codex
        case "agy": .antigravity
        case "copilot": .copilot
        default: nil
        }
    }

    /// Gleiche Kennungen wie in den Lesern für Claude Code und Codex.
    private static func parentID(launcher: AgentTool?, session: String?) -> String? {
        guard let session else { return nil }
        switch launcher {
        case .claude: return "claude:\(session)"
        case .codex: return "codex:\(session)"
        default: return nil
        }
    }

    /// Lebt der Prozess noch? Eine inzwischen neu vergebene pid zählt nicht: Sie startete später als der Lauf.
    static func isProcessAlive(pid: Int32, startedBefore date: Date) -> Bool {
        guard pid > 0 else { return false }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return false }
        return Double(info.pbi_start_tvsec) <= date.timeIntervalSince1970 + 1
    }
}
