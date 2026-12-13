//
//  CopilotSessionReader.swift
//  WingDeck
//
//  Liest GitHub-Copilot-Sitzungen aus `~/.copilot/session-state/<id>/workspace.yaml` und `events.jsonl`.
//

import Foundation

/// Leser für GitHub Copilot CLI (`~/.copilot/session-state/<id>/`).
nonisolated enum CopilotSessionReader {
    /// Metadaten aus `workspace.yaml`.
    struct WorkspaceMeta: Equatable, Sendable {
        var cwd: String?
        var name: String?
        var clientName: String?
        var createdAt: Date?
        var updatedAt: Date?
    }

    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".copilot/session-state")
    }

    /// Durchsucht `~/.copilot/session-state` nach Sitzungen der letzten 24 Stunden.
    static func scan(rootDirectory: URL = defaultDirectory, now: Date = Date()) -> [AgentSession] {
        let fm = FileManager.default
        guard let sessionDirs = try? fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let cutoff = now.addingTimeInterval(-ReaderLimits.maxFileAge)
        var sessions: [AgentSession] = []

        for dir in sessionDirs {
            guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                continue
            }
            let eventsURL = dir.appendingPathComponent("events.jsonl")
            guard let values = try? eventsURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
                  values.isRegularFile == true,
                  let modifiedAt = values.contentModificationDate,
                  modifiedAt >= cutoff else {
                continue
            }

            let workspaceURL = dir.appendingPathComponent("workspace.yaml")
            let workspaceYAML = try? String(contentsOf: workspaceURL, encoding: .utf8)
            guard let tailData = TailFileReader.readTail(of: eventsURL) else { continue }
            let headData = TailFileReader.readHead(of: eventsURL)

            if let session = parse(
                id: dir.lastPathComponent,
                workspaceYAML: workspaceYAML,
                eventsHeadData: headData,
                eventsTailData: tailData,
                fileModifiedAt: modifiedAt,
                now: now
            ) {
                sessions.append(session)
            }
        }

        return sessions
    }

    // MARK: - Reine Parse-Funktionen

    /// Parst einfache Schlüssel-Wert-Paare (inkl. mehrzeiliger Block-Skalare) aus `workspace.yaml`.
    static func parseWorkspaceYAML(_ text: String) -> WorkspaceMeta {
        var meta = WorkspaceMeta()
        let lines = text.components(separatedBy: .newlines)
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || line.first?.isWhitespace == true {
                index += 1
                continue
            }
            guard let colon = line.firstIndex(of: ":") else {
                index += 1
                continue
            }

            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)

            // Mehrzeiliger YAML-Block (`|` oder `>`).
            if value == "|" || value == "|-" || value == ">" || value == ">-" {
                var blockLines: [String] = []
                index += 1
                while index < lines.count {
                    let nextLine = lines[index]
                    if nextLine.first?.isWhitespace == true || nextLine.trimmingCharacters(in: .whitespaces).isEmpty {
                        blockLines.append(nextLine.trimmingCharacters(in: .whitespaces))
                        index += 1
                    } else {
                        break
                    }
                }
                value = blockLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                value = unquoteYAML(value)
                index += 1
            }

            guard !value.isEmpty else { continue }
            switch key {
            case "cwd": meta.cwd = value
            case "name": meta.name = value
            case "client_name": meta.clientName = value
            case "created_at": meta.createdAt = AgentDateParser.parseISO8601(value)
            case "updated_at": meta.updatedAt = AgentDateParser.parseISO8601(value)
            default: break
            }
        }

        return meta
    }

    /// Parst eine Copilot-Sitzung aus `workspace.yaml` und `events.jsonl`.
    static func parse(
        id: String,
        workspaceYAML: String?,
        eventsHeadData: Data? = nil,
        eventsTailData: Data,
        fileModifiedAt: Date,
        now: Date = Date()
    ) -> AgentSession? {
        let workspace = workspaceYAML.map(parseWorkspaceYAML) ?? WorkspaceMeta()

        var cwd = workspace.cwd
        var rawModel: String?
        var explicitEffort: String?
        var firstUserPrompt: String?
        var earliestDate = workspace.createdAt
        var activities: [AgentActivity] = []
        var lastEventWasIdleOrTurnEnd = false
        var hasOpenTool = false
        var sawAnyValidJSON = false

        func processLine(_ line: Data, collectActivities: Bool) {
            guard let dict = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
            sawAnyValidJSON = true

            let eventDate = (dict["timestamp"] as? String).flatMap(AgentDateParser.parseISO8601)
            if let eventDate, earliestDate == nil || eventDate < earliestDate! {
                earliestDate = eventDate
            }

            let type = (dict["type"] as? String) ?? ""
            let data = dict["data"] as? [String: Any] ?? [:]

            if let dir = (data["cwd"] as? String) ?? (dict["cwd"] as? String), !dir.isEmpty {
                cwd = dir
            }

            for modelKey in ["selectedModel", "model", "newModel"] {  // newModel: session.model_change
                if let model = (data[modelKey] as? String) ?? (dict[modelKey] as? String), !model.isEmpty {
                    rawModel = model
                }
            }

            for effortKey in ["reasoningEffort", "reasoning_effort", "effort"] {
                if let effort = (data[effortKey] as? String) ?? (dict[effortKey] as? String) {
                    let cleaned = effort.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !cleaned.isEmpty { explicitEffort = cleaned }
                }
            }

            switch type {
            case "user.message":
                if firstUserPrompt == nil, let prompt = extractPrompt(from: data) {
                    firstUserPrompt = prompt
                }
                lastEventWasIdleOrTurnEnd = false
                hasOpenTool = false

            case "tool.execution_start", "tool.call", "tool_use":
                hasOpenTool = true
                lastEventWasIdleOrTurnEnd = false
                if collectActivities, let activity = extractToolActivity(from: data, fallback: dict, timestamp: eventDate) {
                    if let existing = activities.firstIndex(where: { $0.id == activity.id }) {
                        activities[existing] = activity
                    } else {
                        activities.append(activity)
                    }
                }

            case "tool.execution_complete", "tool.result":
                hasOpenTool = false
                lastEventWasIdleOrTurnEnd = false

            case "assistant.message":
                let toolRequests = data["toolRequests"] as? [[String: Any]] ?? []
                if !toolRequests.isEmpty {
                    hasOpenTool = true
                    lastEventWasIdleOrTurnEnd = false
                    if collectActivities {
                        for req in toolRequests {
                            if let activity = extractToolActivity(from: req, fallback: [:], timestamp: eventDate),
                               !activities.contains(where: { $0.id == activity.id }) {
                                activities.append(activity)
                            }
                        }
                    }
                } else {
                    hasOpenTool = false
                    lastEventWasIdleOrTurnEnd = true
                }

            case "assistant.turn_end", "session.idle":
                hasOpenTool = false
                lastEventWasIdleOrTurnEnd = true

            case "assistant.turn_start":
                lastEventWasIdleOrTurnEnd = false

            default:
                break
            }
        }

        if let eventsHeadData {
            for line in TailFileReader.lines(from: eventsHeadData) {
                processLine(line, collectActivities: false)
            }
        }

        activities.removeAll()
        for line in TailFileReader.lines(from: eventsTailData) {
            processLine(line, collectActivities: true)
        }

        guard sawAnyValidJSON || workspace.name != nil else { return nil }

        let modelDisplay = rawModel.map(ModelName.display)
        let effort = explicitEffort ?? modelDisplay?.effort
        let projectInfo = AgentText.projectInfo(from: cwd)

        let promptSource = firstUserPrompt ?? workspace.name ?? ""
        let delegatedTitle = DelegationParser.parse(prompt: promptSource)
            ?? workspace.name.flatMap(DelegationParser.parse(prompt:))
        let isDelegated = delegatedTitle != nil

        let title: String
        if let delegatedTitle {
            title = delegatedTitle
        } else if let name = workspace.name, !name.isEmpty {
            title = AgentText.truncate(name, maxLength: 64)
        } else if let firstUserPrompt {
            title = AgentText.truncate(firstUserPrompt, maxLength: 64)
        } else {
            title = projectInfo.name ?? "Copilot"
        }

        let role: String?
        if isDelegated {
            role = "Delegiert"
        } else if let client = workspace.clientName, !client.isEmpty, client != "copilot-cli" {
            role = client
        } else {
            role = nil
        }

        let age = now.timeIntervalSince(fileModifiedAt)
        let state: AgentState
        if age > ReaderLimits.activeWindow {
            state = .finished
        } else if lastEventWasIdleOrTurnEnd && !hasOpenTool && age > ReaderLimits.waitingThreshold {
            state = .waiting
        } else {
            state = .working
        }

        let recentActivities = Array(activities.suffix(ReaderLimits.maxActivities).reversed())
        let startedAt = earliestDate ?? fileModifiedAt

        return AgentSession(
            id: "copilot:\(id)",
            tool: .copilot,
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

    private static func unquoteYAML(_ raw: String) -> String {
        guard raw.count >= 2 else { return raw }
        if (raw.hasPrefix("\"") && raw.hasSuffix("\"")) || (raw.hasPrefix("'") && raw.hasSuffix("'")) {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }

    private static func extractPrompt(from data: [String: Any]) -> String? {
        for key in ["content", "prompt", "message", "text"] {
            if let text = data[key] as? String {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func extractToolActivity(
        from data: [String: Any],
        fallback: [String: Any],
        timestamp: Date?
    ) -> AgentActivity? {
        let name = (data["toolName"] as? String)
            ?? (data["name"] as? String)
            ?? (fallback["toolName"] as? String)
            ?? (fallback["name"] as? String)
        guard let name, !name.isEmpty else { return nil }

        var summary = ""
        for key in ["arguments", "input", "parameters"] {
            if let dict = data[key] as? [String: Any] {
                summary = AgentText.shortParameter(from: dict, toolName: name) ?? ""
                break
            }
            if let raw = data[key] as? String {
                summary = AgentText.shortParameter(fromJSONString: raw, toolName: name) ?? ""
                break
            }
        }

        let callID = (data["toolCallId"] as? String) ?? (data["id"] as? String)
        return AgentActivity(id: callID, timestamp: timestamp, tool: name, summary: summary)
    }
}
