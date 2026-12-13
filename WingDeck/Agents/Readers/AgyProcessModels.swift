//
//  AgyProcessModels.swift
//  WingDeck
//
//  Kommandozeilen-Läufe von Antigravity (`agy -p … --model … --effort …`) schreiben ihr Modell nicht in
//  eine Datei, solange sie laufen. Dieses Hilfsmodul liest es aus den Argumenten der laufenden Prozesse.
//

import Darwin
import Foundation

nonisolated enum AgyProcessModels {
    struct Run: Equatable, Sendable {
        let workingDirectory: String?
        let model: String?
        let effort: String?
    }

    /// Alle laufenden `agy`-Prozesse mit `--model`/`--effort`; `agy --hub` (Desktop-Helfer) wird übersprungen.
    static func runningRuns() -> [Run] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard filled > 0 else { return [] }

        var runs: [Run] = []
        for pid in pids.prefix(Int(filled)) where pid > 0 {
            guard let arguments = arguments(of: pid),
                  let executable = arguments.first,
                  (executable as NSString).lastPathComponent == "agy",
                  let run = parse(arguments: Array(arguments.dropFirst()), workingDirectory: workingDirectory(of: pid))
            else { continue }
            runs.append(run)
        }
        return runs
    }

    /// Wertet die Argumente eines `agy`-Aufrufs aus. Nil für Hub-Prozesse oder Aufrufe ohne Modell.
    static func parse(arguments: [String], workingDirectory: String?) -> Run? {
        guard !arguments.contains(where: { $0 == "--hub" || $0.hasPrefix("--hub-") }) else { return nil }
        func value(_ flag: String) -> String? {
            if let index = arguments.firstIndex(of: flag), index + 1 < arguments.count { return arguments[index + 1] }
            return arguments.first(where: { $0.hasPrefix(flag + "=") }).map { String($0.dropFirst(flag.count + 1)) }
        }
        let model = value("--model")
        let effort = value("--effort")
        guard model != nil || effort != nil else { return nil }
        return Run(workingDirectory: workingDirectory, model: model, effort: effort)
    }

    /// Passenden Lauf für eine Sitzung wählen: gleicher Ordner, sonst der einzige laufende.
    static func match(projectPath: String?, in runs: [Run], allowSingleFallback: Bool = true) -> Run? {
        if let projectPath {
            let normalized = (projectPath as NSString).standardizingPath
            if let hit = runs.first(where: { $0.workingDirectory.map { ($0 as NSString).standardizingPath } == normalized }) {
                return hit
            }
        }
        // Nur ein Lauf mit unbekanntem Ordner darf ohne Ordnervergleich zugeordnet werden.
        guard allowSingleFallback, runs.count == 1, let only = runs.first, only.workingDirectory == nil else { return nil }
        return only
    }

    /// „gemini-4-neon“ → „Gemini 4 Neon“.
    static func displayName(_ raw: String) -> String {
        raw.split(separator: "-").map { part in
            part.first.map { String($0).uppercased() + part.dropFirst() } ?? ""
        }.joined(separator: " ")
    }

    private static func arguments(of pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return nil }
        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        var index = 4
        // Ausführbarer Pfad, danach Auffüll-Nullen.
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var result: [String] = []
        while index < size, result.count < Int(argc) {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            result.append(String(decoding: buffer[start..<index], as: UTF8.self))
            index += 1
        }
        return result.isEmpty ? nil : result
    }

    private static func workingDirectory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafePointer(to: &info.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
    }
}
