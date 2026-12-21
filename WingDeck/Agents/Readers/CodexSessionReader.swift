//
//  CodexSessionReader.swift
//  WingDeck
//
//  Liest Codex-Sitzungen aus `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`.
//

import Foundation

/// Leser für OpenAI Codex CLI / `codex_exec` (`~/.codex/sessions/**/rollout-*.jsonl`).
nonisolated enum CodexSessionReader {
    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")
    }

    /// Durchsucht `~/.codex/sessions` nach `rollout-*.jsonl`-Dateien der letzten 24 Stunden.
    static func scan(rootDirectory: URL = defaultDirectory, now: Date = Date()) -> [AgentSession] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        guard let enumerator = fm.enumerator(
            at: rootDirectory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let cutoff = now.addingTimeInterval(-ReaderLimits.maxFileAge)
        var sessions: [AgentSession] = []

        for case let fileURL as URL in enumerator {
            guard fileURL.pathExtension == "jsonl",
                  fileURL.lastPathComponent.hasPrefix("rollout-") else {
                continue
            }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  let modifiedAt = values.contentModificationDate,
                  modifiedAt >= cutoff else {
                continue
            }

            let fileID = fileURL.deletingPathExtension().lastPathComponent
            guard let tailData = TailFileReader.readTail(of: fileURL) else { continue }
            let headData = TailFileReader.readHead(of: fileURL)

            if let session = parse(
                id: fileID,
                headData: headData,
                tailData: tailData,
                fileModifiedAt: modifiedAt,
                now: now
            ) {
                sessions.append(session)
            }
        }

        return sessions
    }

    // MARK: - Reine Parse-Funktion

    /// Parst eine Codex-Rollout-Datei aus Anfangs- (`session_meta`) und End-Chunk (letzte 256 KB).
    static func parse(
        id: String,
        headData: Data? = nil,
        tailData: Data,
        fileModifiedAt: Date,
        now: Date = Date()
    ) -> AgentSession? {
        var sessionID = id
        var cwd: String?
        var originator: String?
        var rawModel: String?
        var explicitEffort: String?
        var firstUserPrompt: String?
        var earliestDate: Date?
        var activities: [AgentActivity] = []
        var lastTurnEnded = false
        var hasOpenFunctionCall = false
        var sawAnyValidJSON = false

        func processLine(_ line: Data, collectActivities: Bool) {
            guard let dict = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
            sawAnyValidJSON = true

            let eventDate = (dict["timestamp"] as? String).flatMap(AgentDateParser.parseISO8601)
            if let eventDate, earliestDate == nil || eventDate < earliestDate! {
                earliestDate = eventDate
            }

            let type = dict["type"] as? String
            let payload = dict["payload"] as? [String: Any]

            switch type {
            case "session_meta":
                if let metaID = payload?["id"] as? String, !metaID.isEmpty {
                    sessionID = metaID
                }
                if let dir = payload?["cwd"] as? String, !dir.isEmpty {
                    cwd = dir
                }
                if let orig = payload?["originator"] as? String, !orig.isEmpty {
                    originator = orig
                }
                if let ts = (payload?["timestamp"] as? String).flatMap(AgentDateParser.parseISO8601),
                   earliestDate == nil || ts < earliestDate! {
                    earliestDate = ts
                }

            case "turn_context":
                if let dir = payload?["cwd"] as? String, !dir.isEmpty {
                    cwd = dir
                }
                if let model = payload?["model"] as? String, !model.isEmpty {
                    rawModel = model
                }
                if let effort = extractEffort(from: payload) {
                    explicitEffort = effort
                }

            case "response_item":
                guard let payload else { return }
                let itemType = payload["type"] as? String
                if itemType == "message" {
                    let role = payload["role"] as? String
                    if role == "user", firstUserPrompt == nil, let text = extractMessageText(from: payload),
                       !AgentText.isInjectedContext(text) {
                        firstUserPrompt = text
                    }
                    if role == "user" {
                        lastTurnEnded = false
                        hasOpenFunctionCall = false
                    } else if role == "assistant" {
                        lastTurnEnded = true
                        hasOpenFunctionCall = false
                    }
                } else if itemType == "function_call" || itemType == "custom_tool_call" || itemType == "local_shell_call" {
                    hasOpenFunctionCall = true
                    lastTurnEnded = false
                    if collectActivities, let activity = extractFunctionCall(from: payload, timestamp: eventDate) {
                        activities.append(activity)
                    }
                } else if itemType == "function_call_output" || itemType == "custom_tool_call_output" {
                    hasOpenFunctionCall = false
                    lastTurnEnded = false
                }

            case "event_msg":
                guard let payload else { return }
                let msgType = payload["type"] as? String
                if msgType == "user_message" {
                    if firstUserPrompt == nil, let msg = payload["message"] as? String, !msg.isEmpty,
                       !AgentText.isInjectedContext(msg) {
                        firstUserPrompt = msg
                    }
                    lastTurnEnded = false
                    hasOpenFunctionCall = false
                } else if msgType == "task_complete" || msgType == "turn_complete" || msgType == "agent_message" {
                    lastTurnEnded = true
                    hasOpenFunctionCall = false
                } else if msgType == "exec_command_begin", collectActivities {
                    hasOpenFunctionCall = true
                    lastTurnEnded = false
                    if let cmd = extractExecCommand(from: payload) {
                        activities.append(AgentActivity(timestamp: eventDate, tool: "Shell", input: ["command": cmd]))
                    }
                }

            default:
                break
            }
        }

        // Kopf zuerst für session_meta, ersten Prompt und Startzeit.
        if let headData {
            for line in TailFileReader.lines(from: headData) {
                processLine(line, collectActivities: false)
            }
        }

        // Danach das Datei-Ende für aktuelles Modell, Effort, Zustand und letzte Tätigkeiten.
        activities.removeAll()
        for line in TailFileReader.lines(from: tailData) {
            processLine(line, collectActivities: true)
        }

        guard sawAnyValidJSON else { return nil }

        let modelDisplay = rawModel.map(ModelName.display)
        let effort = explicitEffort ?? modelDisplay?.effort
        let projectInfo = AgentText.projectInfo(from: cwd)

        let delegatedTitle = firstUserPrompt.flatMap(DelegationParser.parse(prompt:))
        let isDelegated = delegatedTitle != nil
        let isExec = originator == "codex_exec"

        let title: String
        if let delegatedTitle {
            title = delegatedTitle
        } else if let prompt = firstUserPrompt {
            title = AgentText.truncate(prompt, maxLength: 64)
        } else {
            title = projectInfo.name ?? "Codex"
        }

        let role: String?
        if isDelegated {
            role = "Delegiert"
        } else if isExec {
            role = "CLI"
        } else {
            role = nil
        }

        let age = now.timeIntervalSince(fileModifiedAt)
        let state: AgentState
        if age > ReaderLimits.activeWindow {
            state = .finished
        } else if !isExec && lastTurnEnded && !hasOpenFunctionCall && age > ReaderLimits.waitingThreshold {
            state = .waiting
        } else {
            state = .working
        }

        let recentActivities = Array(activities.suffix(ReaderLimits.maxActivities).reversed())
        let startedAt = earliestDate ?? fileModifiedAt

        return AgentSession(
            id: "codex:\(sessionID)",
            tool: .codex,
            parentID: nil,
            title: title,
            role: role,
            model: modelDisplay?.name,
            effort: effort,
            project: projectInfo.name,
            projectPath: projectInfo.path,
            isDelegated: isDelegated,
            state: state,
            activity: recentActivities.first?.displayLine,
            activities: recentActivities,
            startedAt: min(startedAt, fileModifiedAt),
            updatedAt: fileModifiedAt
        )
    }

    // MARK: - Hilfsfunktionen

    private static func extractEffort(from payload: [String: Any]?) -> String? {
        guard let payload else { return nil }
        for key in ["effort", "reasoning_effort", "model_reasoning_effort"] {
            if let value = payload[key] as? String {
                let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !cleaned.isEmpty { return cleaned }
            }
        }
        if let mode = payload["collaboration_mode"] as? [String: Any],
           let settings = mode["settings"] as? [String: Any],
           let value = settings["reasoning_effort"] as? String {
            let cleaned = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !cleaned.isEmpty { return cleaned }
        }
        return nil
    }

    private static func extractMessageText(from payload: [String: Any]) -> String? {
        if let content = payload["content"] as? String {
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let items = payload["content"] as? [[String: Any]] {
            for item in items {
                if let text = item["text"] as? String {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
        }
        return nil
    }

    private static func extractFunctionCall(from payload: [String: Any], timestamp: Date?) -> AgentActivity? {
        let name = (payload["name"] as? String) ?? (payload["type"] as? String) ?? "Befehl"
        let displayTool = friendlyToolName(name)
        let callID = payload["call_id"] as? String

        var input: [String: Any] = [:]
        if let argDict = payload["arguments"] as? [String: Any] {
            input = argDict
        } else if let raw = (payload["arguments"] ?? payload["input"]) as? String {
            input = AgentText.jsonObject(raw) ?? [:]
            if name == "apply_patch" {
                let files = patchedFiles(in: (input["input"] as? String) ?? raw)
                let summary = files.first.map { URL(fileURLWithPath: $0).lastPathComponent } ?? ""
                return AgentActivity(id: callID, timestamp: timestamp, tool: displayTool, summary: summary, phrase: .patch(files: files))
            }
        } else if let action = payload["action"] as? [String: Any] {
            input = action
        }
        return AgentActivity(id: callID, timestamp: timestamp, tool: displayTool, input: input)
    }

    /// Dateinamen aus „*** Update File: …“-Zeilen; der Patch-Inhalt selbst wird nie angezeigt.
    private static func patchedFiles(in patch: String) -> [String] {
        patch.split(whereSeparator: \.isNewline).compactMap { line in
            for marker in ["*** Update File: ", "*** Add File: ", "*** Delete File: "] where line.hasPrefix(marker) {
                return String(line.dropFirst(marker.count))
            }
            return nil
        }
    }

    private static func extractExecCommand(from payload: [String: Any]) -> String? {
        if let command = payload["command"] as? [String], !command.isEmpty {
            return command.joined(separator: " ")
        }
        if let command = payload["command"] as? String, !command.isEmpty {
            return command
        }
        return nil
    }

    private static func friendlyToolName(_ raw: String) -> String {
        switch raw {
        case "exec_command", "shell_command", "local_shell_call", "shell": "Shell"
        case "apply_patch": "Patch"
        default: raw
        }
    }
}
