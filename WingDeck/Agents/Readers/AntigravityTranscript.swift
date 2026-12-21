//
//  AntigravityTranscript.swift
//  WingDeck
//
//  Liest das Schrittprotokoll einer Antigravity-Unterhaltung:
//  `brain/<id>/.system_generated/logs/transcript.jsonl` (eine JSON-Zeile je Schritt).
//  Gedankengänge (`thinking`), Antworten und Befehlsausgaben werden nie übernommen.
//

import Foundation

/// Ausgewertetes Schrittprotokoll, unabhängig von der aktuellen Uhrzeit (dadurch zwischenspeicherbar).
nonisolated struct AntigravityTranscript: Equatable, Sendable {
    /// Letzte Änderung der Protokolldatei.
    var modifiedAt: Date
    var startedAt: Date?
    /// Erster Auftrag, gekürzt.
    var title: String?
    /// Titel, falls der Auftrag über `sb-delegate` kam.
    var delegatedTitle: String?
    var model: String?
    var effort: String?
    /// Arbeitsordner des ersten Befehls (Ersatz, wenn sonst kein Projekt bekannt ist).
    var workingDirectory: String?
    /// Neueste zuerst.
    var activities: [AgentActivity] = []
    /// Das Modell hat seine Antwort abgeschlossen.
    var turnEnded = false
    /// Eine Frage oder Erlaubnis ist offen.
    var asksUser = false
    /// Unterhaltungen, die diese hier als Unteragenten gestartet hat.
    var childIDs: Set<String> = []

    static func parse(headData: Data?, tailData: Data, modifiedAt: Date) -> AntigravityTranscript? {
        var result = AntigravityTranscript(modifiedAt: modifiedAt)
        var activities: [AgentActivity] = []
        var sawStep = false

        func process(_ line: Data, isTail: Bool) {
            guard let step = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let index = step["step_index"] as? Int else { return }
            sawStep = true
            let type = step["type"] as? String ?? ""
            let source = step["source"] as? String ?? ""
            let content = step["content"] as? String ?? ""
            let date = (step["created_at"] as? String).flatMap(AgentDateParser.parseISO8601)
            if let date { result.startedAt = min(result.startedAt ?? date, date) }

            if type == "USER_INPUT" {
                if result.title == nil, let request = userRequest(in: content), !AgentText.isInjectedContext(request) {
                    result.title = AgentText.truncate(request, maxLength: 64)
                    result.delegatedTitle = DelegationParser.parse(prompt: request)
                }
                if let selection = selectedModel(in: content) {
                    (result.model, result.effort) = selection
                }
                result.turnEnded = false
                result.asksUser = false
                return
            }
            // Systemhinweise und Verlaufsmarken sagen nichts darüber aus, ob gearbeitet wird.
            guard source == "MODEL" else { return }

            if type == "INVOKE_SUBAGENT" { result.childIDs.formUnion(conversationIDs(in: content)) }

            let calls = step["tool_calls"] as? [[String: Any]] ?? []
            result.asksUser = false
            let status = step["status"] as? String
            // Abgebrochen (z. B. verweigerte Erlaubnis bei `agy -p`): danach kommt keine Antwort mehr.
            result.turnEnded = status == "CANCELED"
                || (type == "PLANNER_RESPONSE" && calls.isEmpty && !content.isEmpty && status != "RUNNING")

            for (offset, call) in calls.enumerated() {
                guard let name = call["name"] as? String, !name.isEmpty else { continue }
                let input = (call["args"] as? [String: Any] ?? [:]).mapValues(decoded)
                if ["ask_question", "ask_permission"].contains(name) { result.asksUser = true }
                if result.workingDirectory == nil, let folder = input["Cwd"] as? String,
                   folder.hasPrefix("/"), !folder.contains("/.gemini/") {
                    result.workingDirectory = folder
                }
                if isTail {
                    activities.append(AgentActivity(id: "agy-\(index)-\(offset)", timestamp: date, tool: name, input: input))
                }
            }
        }

        // Anfang für Auftrag, Modell und Startzeit; Ende für Zustand und Tätigkeiten.
        for line in headData.map(TailFileReader.lines(from:)) ?? [] { process(line, isTail: false) }
        for line in TailFileReader.lines(from: tailData) { process(line, isTail: true) }
        guard sawStep else { return nil }

        result.activities = activities.suffix(ReaderLimits.maxActivities).reversed()
        return result
    }

    /// Nur der Text zwischen `<USER_REQUEST>`-Marken ist der Auftrag; der Rest sind Metadaten.
    private static func userRequest(in content: String) -> String? {
        var text = Substring(content)
        if let open = text.range(of: "<USER_REQUEST>") { text = text[open.upperBound...] }
        for marker in ["</USER_REQUEST>", "<ADDITIONAL_METADATA>", "<USER_SETTINGS_CHANGE>"] {
            if let end = text.range(of: marker) { text = text[..<end.lowerBound] }
        }
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // `agy --mode plan` stellt dem Auftrag „/plan“ voran.
        if trimmed.hasPrefix("/plan ") { trimmed = String(trimmed.dropFirst(6)) }
        return trimmed.isEmpty ? nil : trimmed
    }

    /// „… `Model Selection` from None to Gemini 3.5 Flash (High). …“ → („Gemini 3.5 Flash“, „high“)
    private static func selectedModel(in content: String) -> (String?, String?)? {
        guard let start = content.range(of: "`Model Selection` from "),
              let to = content[start.upperBound...].range(of: " to ") else { return nil }
        var name = content[to.upperBound...].prefix { !$0.isNewline }
        if let end = name.range(of: ". ") { name = name[..<end.lowerBound] }
        var model = name.trimmingCharacters(in: CharacterSet(charactersIn: " .`"))
        guard !model.isEmpty, model != "None" else { return nil }
        var effort: String?
        if model.hasSuffix(")"), let open = model.lastIndex(of: "(") {
            effort = model[model.index(after: open)...].dropLast().lowercased()
            model = model[..<open].trimmingCharacters(in: .whitespaces)
        }
        return (model, effort)
    }

    private static func conversationIDs(in content: String) -> [String] {
        content.components(separatedBy: "\"conversationId\"").dropFirst().compactMap { part in
            let id = part.drop { $0 == ":" || $0 == "\"" || $0.isWhitespace }.prefix(36)
            return UUID(uuidString: String(id)) == nil ? nil : String(id)
        }
    }

    /// In `transcript.jsonl` ist jeder Parameter ein zweites Mal als JSON verpackt (`"\"/tmp/a.txt\""`).
    private static func decoded(_ value: Any) -> Any {
        guard let text = value as? String, text.count > 1, text.hasPrefix("\""), text.hasSuffix("\"") else { return value }
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed)) as? String ?? value
    }
}
