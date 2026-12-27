//
//  AgentModels.swift
//  WingDeck
//
//  Reine Modelle, Modellnamen-Formatierung, Delegations-Erkennung und Baumaufbau
//  für den Abschnitt „Agenten“.
//

import Foundation
import SwiftUI

/// Unterstützte KI-Agenten-Werkzeuge.
nonisolated enum AgentTool: String, CaseIterable, Identifiable, Sendable, Hashable {
    case claude
    case codex
    case antigravity
    case copilot
    case local

    var id: Self { self }

    /// Voller Anzeigename.
    var title: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .copilot: "Copilot"
        case .local: "Lokal"
        }
    }

    /// Kompakter Name für Punkte und Chips.
    var shortTitle: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .copilot: "Copilot"
        case .local: "Lokal"
        }
    }

    /// SF-Symbol für Sitzungskarten und Detailansicht.
    /// Dateiname (ohne .png) des lokalen Emblems.
    var emblemName: String {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .antigravity: "antigravity"
        case .copilot: "copilot"
        case .local: "bonsai"
        }
    }

    var symbol: String {
        switch self {
        case .claude: "sparkles"
        case .codex: "terminal.fill"
        case .antigravity: "atom"
        case .copilot: "chevron.left.forwardslash.chevron.right"
        case .local: "cpu"
        }
    }

    /// Werkzeugfarbe laut Design-Spezifikation (nonisolated, damit reine Modelle ohne MainActor auskommen).
    var color: Color {
        switch self {
        case .claude: Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255)
        case .codex: Color(red: 229 / 255, green: 229 / 255, blue: 234 / 255)
        case .antigravity: Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255)
        case .copilot: Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255)
        case .local: Color(red: 64 / 255, green: 200 / 255, blue: 200 / 255)
        }
    }
}

/// Laufzustand einer Agenten-Sitzung.
nonisolated enum AgentState: String, Sendable, Equatable, Hashable, Comparable {
    case waiting
    case working
    /// Steht hinter einem anderen Auftrag an; anders als `waiting` muss niemand etwas tun.
    case queued
    case finished

    /// Sortierrang: wartet zuerst, dann arbeitet, dann Warteschlange, dann fertig.
    var sortOrder: Int {
        switch self {
        case .waiting: 0
        case .working: 1
        case .queued: 2
        case .finished: 3
        }
    }

    static func < (lhs: AgentState, rhs: AgentState) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }

    /// Kurze Beschriftung für die Zustand-Kapsel.
    var label: String {
        switch self {
        case .working: "arbeitet"
        case .waiting: "wartet"
        case .queued: "in Warteschlange"
        case .finished: "fertig"
        }
    }

    /// Ausführliche Beschriftung für das Detailblatt.
    var detailedLabel: String {
        switch self {
        case .working: "arbeitet"
        case .waiting: "wartet auf dich"
        case .queued: "in Warteschlange"
        case .finished: "fertig"
        }
    }

    /// Farbe für Zustand-Kapsel und Hervorhebung.
    var color: Color {
        switch self {
        case .working: Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
        case .waiting: Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255)
        case .queued: Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255)
        case .finished: Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
        }
    }
}

/// Einzelner Tätigkeitseintrag (z. B. Werkzeugaufruf) für die Detailansicht.
nonisolated struct AgentActivity: Identifiable, Equatable, Sendable, Hashable {
    /// "mcp__ccd_turn__update_plan" → "update_plan"; MCP-Präfixe sind für die Anzeige nur Rauschen.
    static func displayTool(_ raw: String) -> String {
        guard raw.hasPrefix("mcp__") else { return raw }
        return raw.components(separatedBy: "__").last.flatMap { $0.isEmpty ? nil : $0 } ?? raw
    }

    let id: String
    let timestamp: Date?
    let tool: String
    let summary: String
    /// Verständliche Beschreibung („Liest README.md“); nil bei reinen Statusangaben wie „9 Schritte“.
    let phrase: AgentActivityPhrase?

    /// Werkzeugaufruf: erzeugt neben dem technischen Kurztext auch einen verständlichen Satz.
    init(id: String? = nil, timestamp: Date? = nil, tool: String, input: [String: Any], summary: String? = nil) {
        self.init(
            id: id,
            timestamp: timestamp,
            tool: tool,
            summary: summary ?? AgentText.shortParameter(from: input, toolName: tool) ?? "",
            phrase: .describe(tool: tool, input: input)
        )
    }

    init(id: String? = nil, timestamp: Date? = nil, tool: String, summary: String, phrase: AgentActivityPhrase? = nil) {
        self.phrase = phrase
        self.timestamp = timestamp
        self.tool = Self.displayTool(tool)
        self.summary = summary
        if let id {
            self.id = id
        } else {
            let stamp = timestamp.map { String(Int($0.timeIntervalSince1970 * 1000)) } ?? "none"
            self.id = "\(stamp)-\(tool)-\(summary)"
        }
    }

    /// Einzeilige Darstellung: verständlicher Satz samt Erklärung, sonst „Werkzeug: Parameter“.
    var displayLine: String {
        if let phrase {
            return phrase.note.map { "\(phrase.headline) – \($0)" } ?? phrase.headline
        }
        return technicalLine
    }

    /// Zweite Zeile der Detailansicht: Erklärung des Agenten, sonst die technische Kurzform.
    var detailLine: String? {
        guard let phrase else { return nil }
        if let note = phrase.note { return note }
        // „Read: README.md“ unter „Liest README.md“ wäre nur eine Wiederholung.
        return summary.isEmpty || phrase.headline.contains(summary) ? nil : technicalLine
    }

    /// Technische Kurzform für die Detailansicht: „Werkzeug: Parameter“.
    var technicalLine: String {
        if tool.isEmpty { return summary }
        if summary.isEmpty { return tool }
        return "\(tool): \(summary)"
    }
}

/// Eine einzelne Sitzung (Wurzel oder Unteragent).
nonisolated struct AgentSession: Identifiable, Equatable, Sendable {
    let id: String
    let tool: AgentTool
    var parentID: String? = nil
    var title: String
    var role: String? = nil
    var model: String? = nil
    var effort: String? = nil
    var project: String? = nil
    /// Vollständiger Projektpfad nur für die lokale Delegationszuordnung (wird nicht angezeigt).
    var projectPath: String? = nil
    var isDelegated: Bool = false
    /// Werkzeug, das den Auftrag gestartet hat (nur bei lokalen Modellen bekannt).
    var launcher: AgentTool? = nil
    /// Logo des lokalen Modells; siehe `emblemName`.
    var modelEmblem: String? = nil
    var state: AgentState
    var activity: String? = nil
    /// Bis zu 15 letzte Tätigkeiten (neueste zuerst).
    var activities: [AgentActivity] = []
    var startedAt: Date
    var updatedAt: Date

    /// Lokal zählt das Modell, sonst das Werkzeug. nil = kein Logo bekannt.
    var emblemName: String? { tool == .local ? modelEmblem : tool.emblemName }

    /// Hauptzeile der Karte: Titel, sonst Rolle, sonst Werkzeugname.
    var displayTitle: String {
        if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        if let role, !role.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return role
        }
        return tool.title
    }

    /// Tätigkeitszeile der Karte. Arbeitet der Agent nicht mehr, ist es seine letzte Tätigkeit.
    var statusLine: String? {
        guard let activity, !activity.isEmpty else { return nil }
        guard state != .working, activities.first?.phrase != nil else { return activity }
        return "Zuletzt: \(activity)"
    }

    /// Sekundärzeile: „Modell · Stufe · Projekt“.
    var metadataLine: String {
        var parts: [String] = []
        if let model, !model.isEmpty { parts.append(model) }
        if let effort, !effort.isEmpty { parts.append(effort) }
        if let project, !project.isEmpty { parts.append(project) }
        return parts.joined(separator: " · ")
    }

    /// Kompakte Laufzeit: bei beendeten Sitzungen Gesamtdauer, sonst seit Start.
    func runtimeText(at now: Date) -> String {
        let end = state == .finished ? max(updatedAt, startedAt) : max(now, startedAt)
        let seconds = max(0, Int(end.timeIntervalSince(startedAt)))
        if seconds < 60 {
            return "\(max(1, seconds)) s"
        }
        let minutes = seconds / 60
        let hours = minutes / 60
        if hours > 0 {
            let remMinutes = minutes % 60
            return remMinutes > 0 ? "\(hours) h \(remMinutes) m" : "\(hours) h"
        }
        return "\(minutes) m"
    }
}

/// Knoten im Sitzungsbaum (Wurzel oder eingerückter Unteragent).
nonisolated struct AgentNode: Identifiable, Equatable, Sendable {
    var session: AgentSession
    var children: [AgentNode] = []

    var id: String { session.id }
}

/// Zusammenfassung für das Überblick-Widget und den Abschnittsuntertitel.
nonisolated struct AgentOverview: Equatable, Sendable {
    let workingCount: Int
    let waitingCount: Int
    let finishedLastHourCount: Int
    let activeCountByTool: [AgentTool: Int]

    var subtitle: String {
        var parts: [String] = []
        if workingCount > 0 {
            parts.append("\(workingCount) aktiv")
        }
        if waitingCount > 0 {
            parts.append("\(waitingCount) wartet")
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if finishedLastHourCount > 0 {
            return "\(finishedLastHourCount) fertig (1 Std)"
        }
        return "Kein Agent aktiv"
    }
}

// MARK: - Modellnamen-Formatierung

/// Formatiert technische Modell-IDs in gut lesbare Namen und extrahiert eingebettete Stufen (Effort).
nonisolated enum ModelName {
    private static let effortTokens: Set<String> = [
        "xhigh", "veryhigh", "high", "medium", "low", "minimal", "max",
    ]
    private static let noiseTokens: Set<String> = [
        "tiered", "preview", "latest",
    ]
    private static let claudeFamilies: Set<String> = [
        "opus", "sonnet", "haiku",
    ]

    static func display(_ raw: String) -> (name: String, effort: String?) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return ("", nil) }

        // Kontext-Suffixe wie „[1m]“ entfernen.
        if let bracket = cleaned.firstIndex(of: "[") {
            cleaned = String(cleaned[..<bracket]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Schrägstrich-Präfixe wie „anthropic/claude-...“ oder „openai/gpt-...“ kürzen.
        if let slash = cleaned.lastIndex(of: "/") {
            cleaned = String(cleaned[cleaned.index(after: slash)...])
        }

        var tokens = cleaned
            .split(separator: "-")
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return (cleaned, nil) }

        var effort: String? = nil

        // Stufe, Rausch-Tokens („tiered“) und 8-stellige Datumsstempel vom Ende entfernen.
        while tokens.count > 1, let last = tokens.last {
            let lower = last.lowercased()
            if effort == nil, effortTokens.contains(lower) {
                effort = lower
                tokens.removeLast()
            } else if noiseTokens.contains(lower) || isDateStamp(lower) {
                tokens.removeLast()
            } else {
                break
            }
        }

        let lowerFirst = tokens[0].lowercased()

        if lowerFirst == "claude" {
            let rest = Array(tokens.dropFirst())
            guard !rest.isEmpty else { return ("Claude", effort) }
            return (formatClaude(rest), effort)
        }

        if lowerFirst == "gpt" {
            return (formatGPT(tokens), effort)
        }

        if lowerFirst == "gemini" {
            return (formatGemini(tokens), effort)
        }

        let fallback = tokens.map(formatGeneralToken).joined(separator: " ")
        return (fallback, effort)
    }

    private static func formatClaude(_ tokens: [String]) -> String {
        var family: String?
        var versionParts: [String] = []
        var extras: [String] = []

        for token in tokens {
            let lower = token.lowercased()
            if family == nil, claudeFamilies.contains(lower) {
                family = lower.capitalized
            } else if isNumericVersionToken(token) {
                versionParts.append(token)
            } else if !noiseTokens.contains(lower), !isDateStamp(lower) {
                extras.append(formatGeneralToken(token))
            }
        }

        var result: [String] = []
        if let family {
            result.append(family)
        } else {
            result.append("Claude")
        }
        if !versionParts.isEmpty {
            result.append(versionParts.joined(separator: "."))
        }
        result.append(contentsOf: extras)
        return result.joined(separator: " ")
    }

    private static func formatGPT(_ tokens: [String]) -> String {
        guard tokens.count >= 2 else { return "GPT" }
        let version = tokens[1]
        var parts = ["GPT-\(version)"]
        for token in tokens.dropFirst(2) {
            let lower = token.lowercased()
            if noiseTokens.contains(lower) || isDateStamp(lower) { continue }
            parts.append(formatGeneralToken(token))
        }
        return parts.joined(separator: " ")
    }

    private static func formatGemini(_ tokens: [String]) -> String {
        var parts = ["Gemini"]
        var index = 1
        while index < tokens.count {
            let token = tokens[index]
            let lower = token.lowercased()
            if noiseTokens.contains(lower) || isDateStamp(lower) {
                index += 1
                continue
            }
            // Aufeinanderfolgende Ziffern wie ["2", "5"] zu "2.5" zusammenziehen.
            if isPureDigits(token),
               index + 1 < tokens.count,
               isPureDigits(tokens[index + 1]),
               tokens[index + 1].count == 1 {
                parts.append("\(token).\(tokens[index + 1])")
                index += 2
                continue
            }
            parts.append(formatGeneralToken(token))
            index += 1
        }
        return parts.joined(separator: " ")
    }

    private static func formatGeneralToken(_ token: String) -> String {
        let lower = token.lowercased()
        switch lower {
        case "gpt": return "GPT"
        case "codex": return "Codex"
        case "ai": return "AI"
        case "o1", "o3", "o4": return lower
        default:
            if token.first?.isNumber == true {
                return token
            }
            return lower.capitalized
        }
    }

    private static func isPureDigits(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy(\.isNumber)
    }

    private static func isNumericVersionToken(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isNumber || $0 == "." }
    }

    private static func isDateStamp(_ s: String) -> Bool {
        s.count == 8 && s.allSatisfy(\.isNumber)
    }
}

// MARK: - Delegation durch sb-delegate

/// Erkennt von `sb-delegate` gestartete Aufträge und liest die Aufgaben-Überschrift `# G-###: Titel`.
nonisolated enum DelegationParser {
    private static let marker = "Du bist ein delegierter Agent"

    static func isDelegated(text: String) -> Bool {
        text.localizedCaseInsensitiveContains(marker)
    }

    /// Extrahiert den Anzeigetitel, z. B. „Delegiert · G-015 Neues UI im Stil der Apple-Widgets“.
    static func parse(prompt: String) -> String? {
        guard isDelegated(text: prompt) else { return nil }
        if let heading = extractTaskHeading(from: prompt) {
            return "Delegiert · \(heading)"
        }
        return "Delegiert"
    }

    private static func extractTaskHeading(from text: String) -> String? {
        guard let regex = try? NSRegularExpression(
            pattern: #"(?m)^#\s+(G-\d+)\s*[:\-–—]?\s*(.+)$"#
        ) else { return nil }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges >= 3 else { return nil }
        let code = nsText.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        let title = nsText.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return code }
        return "\(code) \(title)"
    }
}

// MARK: - Baumaufbau, Delegationszuordnung & Sortierung

/// Baut aus einer flachen Sitzungsliste den sortierten Baum mit Unteragenten und delegierten Sitzungen.
nonisolated enum AgentTree {
    /// Standard-Haltezeit für beendete Sitzungen in der Feed-Ansicht (10 Minuten).
    static let finishedRetention: TimeInterval = 600

    /// Baut den sortierten Sitzungsbaum inklusive Delegationszuordnung auf.
    static func build(_ sessions: [AgentSession]) -> [AgentNode] {
        guard !sessions.isEmpty else { return [] }

        let byID = Dictionary(sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, second in
            first.updatedAt >= second.updatedAt ? first : second
        })
        let uniqueSessions = Array(byID.values)

        // Eltern-Zuordnung: erst direkte parentIDs, dann Delegationen an passende Claude-Wurzeln
        // bzw. bei lokalen Modellen an Sitzungen des Werkzeugs, das den Auftrag gestartet hat.
        var parentMap: [String: String] = [:]
        for session in uniqueSessions {
            if let parentID = session.parentID, parentID != session.id, byID[parentID] != nil {
                parentMap[session.id] = parentID
            }
        }

        let claudeRoots = uniqueSessions.filter {
            $0.tool == .claude && parentMap[$0.id] == nil
        }

        for session in uniqueSessions where session.isDelegated && session.tool != .claude && parentMap[session.id] == nil {
            let candidates = session.launcher.map { launcher in uniqueSessions.filter { $0.tool == launcher } } ?? claudeRoots
            if let matchedParent = matchDelegatedParent(for: session, among: candidates) {
                parentMap[session.id] = matchedParent.id
            }
        }

        // Kinder je Eltern-ID gruppieren.
        var childrenByParent: [String: [AgentSession]] = [:]
        var roots: [AgentSession] = []
        for session in uniqueSessions {
            if let parentID = parentMap[session.id] {
                childrenByParent[parentID, default: []].append(session)
            } else {
                roots.append(session)
            }
        }

        func makeNode(_ session: AgentSession, visited: Set<String>) -> AgentNode {
            var nextVisited = visited
            nextVisited.insert(session.id)
            let directChildren = (childrenByParent[session.id] ?? [])
                .filter { !nextVisited.contains($0.id) }
                .sorted(by: sortOrder)
                .map { makeNode($0, visited: nextVisited) }
            return AgentNode(session: session, children: directChildren)
        }

        return roots
            .sorted(by: sortOrder)
            .map { makeNode($0, visited: []) }
    }

    /// Filtert beendete Sitzungen heraus, die älter als `finishedRetention` sind, und baut den Baum.
    static func visibleNodes(
        from sessions: [AgentSession],
        now: Date = Date(),
        finishedRetention: TimeInterval = AgentTree.finishedRetention
    ) -> [AgentNode] {
        let visible = sessions.filter { session in
            guard session.state == .finished else { return true }
            return now.timeIntervalSince(session.updatedAt) <= finishedRetention
        }
        return build(visible)
    }

    /// Berechnet die Zähler für das Überblick-Widget (aktiv, wartet, fertig in der letzten Stunde).
    static func overview(from sessions: [AgentSession], now: Date = Date()) -> AgentOverview {
        var working = 0
        var waiting = 0
        var finishedLastHour = 0
        var byTool: [AgentTool: Int] = [:]

        for session in sessions {
            switch session.state {
            case .working:
                working += 1
                byTool[session.tool, default: 0] += 1
            case .waiting:
                waiting += 1
                byTool[session.tool, default: 0] += 1
            case .queued:
                break
            case .finished:
                if now.timeIntervalSince(session.updatedAt) <= 3600 {
                    finishedLastHour += 1
                }
            }
        }

        return AgentOverview(
            workingCount: working,
            waitingCount: waiting,
            finishedLastHourCount: finishedLastHour,
            activeCountByTool: byTool
        )
    }

    /// Sortierung: wartet zuerst, dann arbeitet, dann fertig; innerhalb nach `updatedAt` absteigend.
    static func sortOrder(_ lhs: AgentSession, _ rhs: AgentSession) -> Bool {
        if lhs.state != rhs.state {
            return lhs.state < rhs.state
        }
        if lhs.updatedAt != rhs.updatedAt {
            return lhs.updatedAt > rhs.updatedAt
        }
        return lhs.id < rhs.id
    }

    /// Prüft, ob zwei Sitzungen zum selben Projektordner oder zu Worktree-Geschwistern gehören.
    static func projectsMatch(_ a: AgentSession, _ b: AgentSession) -> Bool {
        if let pathA = normalizePath(a.projectPath), let pathB = normalizePath(b.projectPath) {
            if pathA == pathB { return true }
            if pathA.hasPrefix(pathB + "/") || pathB.hasPrefix(pathA + "/") { return true }

            let urlA = URL(fileURLWithPath: pathA)
            let urlB = URL(fileURLWithPath: pathB)
            if urlA.deletingLastPathComponent().path == urlB.deletingLastPathComponent().path {
                return worktreeBaseName(urlA.lastPathComponent) == worktreeBaseName(urlB.lastPathComponent)
            }
            return false
        }

        if let nameA = a.project?.trimmingCharacters(in: .whitespacesAndNewlines),
           let nameB = b.project?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nameA.isEmpty, !nameB.isEmpty {
            return worktreeBaseName(nameA) == worktreeBaseName(nameB)
        }

        return false
    }

    private static func matchDelegatedParent(
        for child: AgentSession,
        among sessions: [AgentSession]
    ) -> AgentSession? {
        let candidates = sessions.filter { parent in
            projectsMatch(parent, child) && overlapsInTime(parent: parent, child: child)
        }
        // Bevorzugt eine aktive/wartende Elternsitzung, sonst die zeitlich nächstliegende.
        return candidates.min { lhs, rhs in
            let lhsActive = lhs.state != .finished
            let rhsActive = rhs.state != .finished
            if lhsActive != rhsActive { return lhsActive }
            let lhsDelta = abs(lhs.updatedAt.timeIntervalSince(child.updatedAt))
            let rhsDelta = abs(rhs.updatedAt.timeIntervalSince(child.updatedAt))
            if lhsDelta != rhsDelta { return lhsDelta < rhsDelta }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    /// Zeitliche Überschneidung mit kleiner Toleranz (60 s vor Elternstart, 5 min nach letztem Eltern-Event).
    private static func overlapsInTime(parent: AgentSession, child: AgentSession) -> Bool {
        let parentStart = parent.startedAt.addingTimeInterval(-60)
        let parentEnd = max(parent.updatedAt, parent.startedAt).addingTimeInterval(300)
        let childStart = child.startedAt
        let childEnd = max(child.updatedAt, child.startedAt)
        return childStart <= parentEnd && childEnd >= parentStart
    }

    private static func normalizePath(_ raw: String?) -> String? {
        guard var path = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty else {
            return nil
        }
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }

    /// Ermittelt den gemeinsamen Basisnamen von Worktree-Geschwistern (z. B. „WingDeck“ und „WingDeck-agents“ → „wingdeck“).
    private static func worktreeBaseName(_ folderName: String) -> String {
        let lower = folderName.lowercased()
        if let separator = lower.firstIndex(where: { $0 == "-" || $0 == "_" }) {
            let prefix = String(lower[..<separator])
            if prefix.count >= 3 {
                return prefix
            }
        }
        return lower
    }
}
