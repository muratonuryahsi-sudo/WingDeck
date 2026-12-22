//
//  ClaudeSessionReader.swift
//  WingDeck
//
//  Liest Claude-Code-Sitzungen und deren Subagenten aus `~/.claude/projects/`.
//

import Foundation

/// Leser für Claude Code (`~/.claude/projects/<projekt-slug>/<session-id>.jsonl` und Subagenten).
nonisolated enum ClaudeSessionReader {
    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects")
    }

    /// Durchsucht alle Claude-Projektordner nach Sitzungen der letzten 24 Stunden.
    static func scan(rootDirectory: URL = defaultDirectory, now: Date = Date()) -> [AgentSession] {
        let fm = FileManager.default
        guard let projectDirs = try? fm.contentsOfDirectory(
            at: rootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        let cutoff = now.addingTimeInterval(-ReaderLimits.maxFileAge)
        var sessions: [AgentSession] = []

        for projectDir in projectDirs {
            guard (try? projectDir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                continue
            }
            guard let items = try? fm.contentsOfDirectory(
                at: projectDir,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }

            for fileURL in items where fileURL.pathExtension == "jsonl" {
                guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
                      values.isRegularFile == true,
                      let modifiedAt = values.contentModificationDate,
                      modifiedAt >= cutoff else {
                    continue
                }

                let sessionID = fileURL.deletingPathExtension().lastPathComponent
                let sessionFolder = projectDir.appendingPathComponent(sessionID, isDirectory: true)
                let customTitleURL = sessionFolder.appendingPathComponent("custom-title.json")
                let customTitle = (try? Data(contentsOf: customTitleURL)).flatMap(parseCustomTitle)

                guard let tailData = TailFileReader.readTail(of: fileURL) else { continue }
                let headData = TailFileReader.readHead(of: fileURL)

                if let session = parseSession(
                    id: sessionID,
                    tailData: tailData,
                    headData: headData,
                    customTitle: customTitle,
                    fileModifiedAt: modifiedAt,
                    now: now
                ), session.updatedAt >= cutoff {
                    sessions.append(session)
                    let subagents = scanSubagents(
                        in: sessionFolder.appendingPathComponent("subagents", isDirectory: true),
                        parent: session,
                        cutoff: cutoff,
                        now: now
                    )
                    sessions.append(contentsOf: subagents)
                }
            }
        }

        return sessions
    }

    // MARK: - Reine Parse-Funktionen

    /// Parst `custom-title.json` (Objekt mit `customTitle`/`title` oder reiner JSON-String).
    static func parseCustomTitle(_ data: Data) -> String? {
        if let obj = try? JSONSerialization.jsonObject(with: data) {
            if let dict = obj as? [String: Any] {
                for key in ["customTitle", "title", "name"] {
                    if let value = dict[key] as? String {
                        let cleaned = AgentText.cleanLine(value)
                        if !cleaned.isEmpty { return cleaned }
                    }
                }
            } else if let text = obj as? String {
                let cleaned = AgentText.cleanLine(text)
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return nil
    }

    /// Parst eine Claude-Code-Sitzung aus Kopf-/Enddaten der JSONL-Datei.
    ///
    /// Maßgeblich ist die letzte Nachricht, nicht das Änderungsdatum der Datei: Claude Code
    /// schreibt schon beim bloßen Öffnen Metazeilen. Ohne jede Nachricht gibt es keine Sitzung.
    static func parseSession(
        id: String,
        tailData: Data,
        headData: Data? = nil,
        customTitle: String? = nil,
        fileModifiedAt: Date,
        now: Date = Date()
    ) -> AgentSession? {
        var cwd: String?
        var earliestDate: Date?
        var firstUserMessage: String?
        var inlineCustomTitle: String?
        var sawConversation = false
        var lastConversationDate: Date?

        // Zuerst den Dateianfang für Startzeit, cwd und erste Nutzerzeile prüfen.
        if let headData {
            for line in TailFileReader.lines(from: headData) {
                guard let dict = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
                if let ts = (dict["timestamp"] as? String).flatMap(AgentDateParser.parseISO8601) {
                    if earliestDate == nil || ts < earliestDate! { earliestDate = ts }
                }
                if cwd == nil, let dir = dict["cwd"] as? String, !dir.isEmpty {
                    cwd = dir
                }
                if let title = extractCustomTitleEvent(from: dict) {
                    inlineCustomTitle = title
                }
                if firstUserMessage == nil, let userText = extractUserText(from: dict) {
                    firstUserMessage = userText
                }
                if isConversation(dict) { sawConversation = true }
            }
        }

        var rawModel: String?
        var activities: [AgentActivity] = []
        var lastConversationRole: String?
        var lastAssistantHasToolUse = false

        for line in TailFileReader.lines(from: tailData) {
            guard let dict = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            let eventDate = (dict["timestamp"] as? String).flatMap(AgentDateParser.parseISO8601)
            if let eventDate {
                if earliestDate == nil || eventDate < earliestDate! { earliestDate = eventDate }
            }

            if let dir = dict["cwd"] as? String, !dir.isEmpty {
                cwd = dir
            }

            if let title = extractCustomTitleEvent(from: dict) {
                inlineCustomTitle = title
            }

            if firstUserMessage == nil, let userText = extractUserText(from: dict) {
                firstUserMessage = userText
            }

            if isConversation(dict) {
                sawConversation = true
                if let eventDate { lastConversationDate = eventDate }
            }

            let eventType = dict["type"] as? String
            let message = dict["message"] as? [String: Any]
            let role = (message?["role"] as? String) ?? eventType

            if role == "assistant" {
                lastConversationRole = "assistant"
                if let model = message?["model"] as? String, !model.isEmpty {
                    rawModel = model
                }
                let stopReason = message?["stop_reason"] as? String
                let toolUses = extractToolUses(from: message, timestamp: eventDate)
                if !toolUses.isEmpty {
                    activities.append(contentsOf: toolUses)
                }
                lastAssistantHasToolUse = !toolUses.isEmpty || stopReason == "tool_use"
            } else if role == "user" {
                lastConversationRole = "user"
                lastAssistantHasToolUse = false
            }
        }

        guard sawConversation else { return nil }

        // Ohne Nachricht im Dateiende (einzelne Zeile größer als der Lesebereich) bleibt nur das Änderungsdatum.
        let updatedAt = lastConversationDate ?? fileModifiedAt
        let age = now.timeIntervalSince(updatedAt)
        let state: AgentState
        if age > ReaderLimits.activeWindow {
            state = .finished
        } else if lastConversationRole == "assistant" && !lastAssistantHasToolUse && age > ReaderLimits.waitingThreshold {
            state = .waiting
        } else {
            state = .working
        }

        let modelDisplay = rawModel.map(ModelName.display)
        let projectInfo = AgentText.projectInfo(from: cwd)
        let resolvedTitle = customTitle
            ?? inlineCustomTitle
            ?? firstUserMessage.map { AgentText.truncate($0, maxLength: 64) }
            ?? projectInfo.name
            ?? "Claude Code"

        let recentActivities = Array(activities.suffix(ReaderLimits.maxActivities).reversed())
        let startedAt = earliestDate ?? updatedAt

        return AgentSession(
            id: "claude:\(id)",
            tool: .claude,
            parentID: nil,
            title: resolvedTitle,
            role: nil,
            model: modelDisplay?.name,
            effort: modelDisplay?.effort,
            project: projectInfo.name,
            projectPath: projectInfo.path,
            isDelegated: false,
            state: state,
            activity: recentActivities.first?.displayLine,
            activities: recentActivities,
            startedAt: min(startedAt, updatedAt),
            updatedAt: updatedAt
        )
    }

    /// Parst einen Claude-Code-Subagenten aus `agent-*.meta.json` und optionalem `agent-*.jsonl`.
    static func parseSubagent(
        id: String,
        parentID: String,
        metaData: Data,
        jsonlTailData: Data?,
        project: String?,
        projectPath: String?,
        fileModifiedAt: Date,
        now: Date = Date()
    ) -> AgentSession? {
        struct SubagentMeta: Decodable {
            let description: String?
            let agentType: String?
            let model: String?
            let pickedEffortModel: String?
            let finished: Bool?
        }

        guard let meta = try? JSONDecoder().decode(SubagentMeta.self, from: metaData) else {
            return nil
        }

        var jsonlModel: String?
        var activities: [AgentActivity] = []
        var earliestDate: Date?
        var lastConversationDate: Date?

        if let jsonlTailData {
            for line in TailFileReader.lines(from: jsonlTailData) {
                guard let dict = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
                let eventDate = (dict["timestamp"] as? String).flatMap(AgentDateParser.parseISO8601)
                if let eventDate, earliestDate == nil || eventDate < earliestDate! {
                    earliestDate = eventDate
                }
                if isConversation(dict), let eventDate { lastConversationDate = eventDate }
                if let message = dict["message"] as? [String: Any] {
                    if let model = message["model"] as? String, !model.isEmpty {
                        jsonlModel = model
                    }
                    let toolUses = extractToolUses(from: message, timestamp: eventDate)
                    if !toolUses.isEmpty {
                        activities.append(contentsOf: toolUses)
                    }
                }
            }
        }

        let rawModel = meta.model ?? jsonlModel ?? meta.pickedEffortModel
        var displayModel = rawModel.map(ModelName.display)
        var effort = displayModel?.effort

        if effort == nil, let picked = meta.pickedEffortModel?.trimmingCharacters(in: .whitespacesAndNewlines), !picked.isEmpty {
            let knownEfforts: Set<String> = ["xhigh", "veryhigh", "high", "medium", "low", "minimal", "max"]
            let lower = picked.lowercased()
            if knownEfforts.contains(lower) {
                effort = lower
            } else {
                let parsed = ModelName.display(picked)
                effort = parsed.effort
                if displayModel == nil && !parsed.name.isEmpty {
                    displayModel = parsed
                }
            }
        }

        // Auch Subagenten-Dateien bekommen beim Öffnen der Sitzung ein neues Änderungsdatum.
        let updatedAt = lastConversationDate ?? fileModifiedAt
        let age = now.timeIntervalSince(updatedAt)
        let state: AgentState
        if meta.finished == true {
            state = .finished
        } else if age <= ReaderLimits.activeWindow {
            state = .working
        } else {
            state = .finished
        }

        let description = meta.description.map { AgentText.truncate($0, maxLength: 64) }
        let agentType = meta.agentType.map(AgentText.cleanLine)
        let title = (description?.isEmpty == false ? description : nil)
            ?? (agentType?.isEmpty == false ? agentType : nil)
            ?? "Unteragent"
        let role = (agentType?.isEmpty == false && agentType != title) ? agentType : nil

        let recentActivities = Array(activities.suffix(ReaderLimits.maxActivities).reversed())
        let startedAt = earliestDate ?? updatedAt

        return AgentSession(
            id: "claude-sub:\(parentID)/\(id)",
            tool: .claude,
            parentID: parentID,
            title: title,
            role: role,
            model: displayModel?.name,
            effort: effort,
            project: project,
            projectPath: projectPath,
            isDelegated: false,
            state: state,
            activity: recentActivities.first?.displayLine,
            activities: recentActivities,
            startedAt: min(startedAt, updatedAt),
            updatedAt: updatedAt
        )
    }

    // MARK: - Hilfsfunktionen

    private static func scanSubagents(
        in directory: URL,
        parent: AgentSession,
        cutoff: Date,
        now: Date
    ) -> [AgentSession] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var result: [AgentSession] = []
        for metaURL in files where metaURL.lastPathComponent.hasPrefix("agent-") && metaURL.lastPathComponent.hasSuffix(".meta.json") {
            let fileName = metaURL.lastPathComponent
            let stem = String(fileName.dropLast(".meta.json".count))
            let jsonlURL = directory.appendingPathComponent("\(stem).jsonl")

            let metaMod = (try? metaURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            let jsonlMod = (try? jsonlURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            let modifiedAt = [metaMod, jsonlMod].compactMap { $0 }.max() ?? parent.updatedAt
            guard modifiedAt >= cutoff else { continue }

            guard let metaData = try? Data(contentsOf: metaURL) else { continue }
            let jsonlTail = TailFileReader.readTail(of: jsonlURL)

            if let subagent = parseSubagent(
                id: stem,
                parentID: parent.id,
                metaData: metaData,
                jsonlTailData: jsonlTail,
                project: parent.project,
                projectPath: parent.projectPath,
                fileModifiedAt: modifiedAt,
                now: now
            ), subagent.updatedAt >= cutoff {
                result.append(subagent)
            }
        }
        return result
    }

    /// Echte Gesprächszeile (Nutzer oder Assistent) statt Metadaten.
    private static func isConversation(_ dict: [String: Any]) -> Bool {
        let type = dict["type"] as? String
        return type == "user" || type == "assistant"
    }

    private static func extractCustomTitleEvent(from dict: [String: Any]) -> String? {
        if let value = dict["customTitle"] as? String {
            let cleaned = AgentText.cleanLine(value)
            if !cleaned.isEmpty { return cleaned }
        }
        if (dict["type"] as? String) == "custom-title", let value = dict["title"] as? String {
            let cleaned = AgentText.cleanLine(value)
            if !cleaned.isEmpty { return cleaned }
        }
        return nil
    }

    private static func extractUserText(from dict: [String: Any]) -> String? {
        guard (dict["type"] as? String) == "user" || (dict["message"] as? [String: Any])?["role"] as? String == "user" else {
            return nil
        }
        guard let message = dict["message"] as? [String: Any] else { return nil }

        if let text = message["content"] as? String {
            return sanitizeUserPrompt(text)
        }
        if let blocks = message["content"] as? [[String: Any]] {
            for block in blocks where (block["type"] as? String) == "text" {
                if let text = block["text"] as? String, let clean = sanitizeUserPrompt(text) {
                    return clean
                }
            }
        }
        return nil
    }

    private static func sanitizeUserPrompt(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Interne Claude-Meta-Tags überspringen.
        if trimmed.hasPrefix("<local-command") || trimmed.hasPrefix("<command-name>") || trimmed.hasPrefix("<system-reminder>") {
            return nil
        }
        let line = AgentText.cleanLine(trimmed)
        return line.isEmpty ? nil : line
    }

    private static func extractToolUses(from message: [String: Any]?, timestamp: Date?) -> [AgentActivity] {
        guard let blocks = message?["content"] as? [[String: Any]] else { return [] }
        var activities: [AgentActivity] = []
        for (index, block) in blocks.enumerated() where (block["type"] as? String) == "tool_use" {
            guard let name = block["name"] as? String, !name.isEmpty else { continue }
            let input = block["input"] as? [String: Any] ?? [:]
            let blockID = (block["id"] as? String) ?? "\(timestamp?.timeIntervalSince1970 ?? 0)-\(index)-\(name)"
            activities.append(AgentActivity(id: blockID, timestamp: timestamp, tool: name, input: input))
        }
        return activities
    }
}
