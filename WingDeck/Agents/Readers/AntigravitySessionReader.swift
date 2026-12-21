//
//  AntigravitySessionReader.swift
//  WingDeck
//
//  Liest Antigravity-Sitzungen ausschließlich über temporäre Kopien der SQLite-Dateien
//  (`conversation_summaries.db` und `conversations/<id>.db`) sowie über die Schrittprotokolle
//  (siehe `AntigravityTranscript`). Liest niemals `daemon/*.json`.
//

import Foundation
import SQLite3

/// Leser für Antigravity. App, Kommandozeile (`agy`) und IDE haben je einen eigenen Ordner unter `~/.gemini`.
nonisolated enum AntigravitySessionReader {
    /// Reine Zeilendarstellung aus `conversation_summaries` für testbare Weiterverarbeitung.
    struct SummaryRow: Equatable, Sendable {
        let conversationID: String
        let title: String
        let status: String
        let agentName: String?
        var parentConversationID: String?
        let nestingDepth: Int
        let notFullyIdle: Bool
        let stepCount: Int
        let lastModifiedTime: Date
        var workspaceURIs: String?
    }

    static var defaultDirectories: [URL] {
        ["antigravity", "antigravity-cli", "antigravity-ide"].map {
            FileManager.default.homeDirectoryForCurrentUser.appending(path: ".gemini/\($0)")
        }
    }

    private static let modelPattern = #"gemini-[a-z0-9.\-]+|claude-(opus|sonnet|haiku)-[0-9\-]+"#

    /// Zwischenspeicher, damit nicht bei jedem Scan (alle 3 s) große Dateien gelesen werden:
    /// Zusammenfassungen, Protokolle und Projektzuordnung nur neu lesen, wenn sich die Datei geändert hat;
    /// Modelle je Konversation nur, wenn sie neu ist oder höchstens alle 10 min bei laufenden Konversationen.
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var summaries: [String: (stamp: Date, rows: [SummaryRow])] = [:]
        var workspaces: [String: (stamp: Date, paths: [String: String])] = [:]
        var transcripts: [String: AntigravityTranscript] = [:]
        var models: [String: (info: (name: String, effort: String?)?, readAt: Date)] = [:]

        func with<T>(_ body: (Cache) -> T) -> T {
            lock.lock()
            defer { lock.unlock() }
            return body(self)
        }
    }
    private static let cache = Cache()
    private static let modelRefreshInterval: TimeInterval = 600
    /// Änderungen jünger als das gelten als laufende Arbeit.
    static let freshWindow: TimeInterval = 30
    /// So lange darf ein begonnener Schritt still sein (langer Build, langes Nachdenken), bevor er als abgebrochen gilt.
    static let openTurnWindow: TimeInterval = 600

    /// Eine Unterhaltung aus Zusammenfassung und/oder Schrittprotokoll.
    private struct Conversation {
        var row: SummaryRow
        var transcript: AntigravityTranscript?
        let root: URL

        var updatedAt: Date { max(row.lastModifiedTime, transcript?.modifiedAt ?? .distantPast) }
    }

    /// Liest Sitzungen der letzten 24 Stunden aus allen Antigravity-Ordnern.
    /// `daemon/*.json` wird bewusst niemals angefasst.
    static func scan(rootDirectories: [URL] = defaultDirectories, now: Date = Date()) -> [AgentSession] {
        // Nach einem Umzug kann dieselbe Unterhaltung in mehreren Ordnern liegen: die jüngste zählt.
        var byID: [String: Conversation] = [:]
        for root in rootDirectories {
            for conversation in conversations(in: root, now: now) {
                let id = conversation.row.conversationID
                if let known = byID[id], known.updatedAt >= conversation.updatedAt { continue }
                byID[id] = conversation
            }
        }

        // Die Zusammenfassung kennt Eltern nicht immer; das Protokoll der Eltern nennt seine Unteragenten.
        for (parentID, parent) in byID {
            for childID in parent.transcript?.childIDs ?? [] where childID != parentID {
                if byID[childID]?.row.parentConversationID?.isEmpty ?? true {
                    byID[childID]?.row.parentConversationID = parentID
                }
            }
        }

        let processRuns = AgyProcessModels.runningRuns()
        // Pro Ordner nur die jüngste Unterhaltung mit einem laufenden Prozess verknüpfen.
        var claimedPaths = Set<String>()
        let newestFirst = byID.values.sorted {
            $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt : $0.row.conversationID < $1.row.conversationID
        }
        return newestFirst.map { conversation in
            let row = conversation.row
            let transcript = conversation.transcript
            let stored = model(for: conversation, now: now)
            func build(_ info: (name: String, effort: String?)?) -> AgentSession {
                buildSession(from: row, transcript: transcript, modelInfo: info, now: now)
            }
            var session = build(stored)
            let path = session.projectPath.map { ($0 as NSString).standardizingPath }
            let isRoot = row.parentConversationID?.isEmpty ?? true
            if isRoot, let path, !claimedPaths.contains(path),
               let run = AgyProcessModels.match(projectPath: path, in: processRuns, allowSingleFallback: false) {
                // Prozess läuft noch: arbeitet, Modell aus den Argumenten (CLI speichert es nicht).
                claimedPaths.insert(path)
                session = build(stored ?? (run.model.map(AgyProcessModels.displayName) ?? "Antigravity", run.effort))
                // Ein offenes `agy`-Fenster nach fertiger Antwort arbeitet nicht, es wartet auf dich.
                let idle = transcript.map { $0.turnEnded || $0.asksUser } ?? false
                if !idle { session.state = .working }
            } else if stored == nil, transcript?.model == nil, session.state == .working, isRoot,
                      let run = AgyProcessModels.match(projectPath: path, in: processRuns) {
                session = build((run.model.map(AgyProcessModels.displayName) ?? "Antigravity", run.effort))
            }
            return session
        }
    }

    private static func conversations(in root: URL, now: Date) -> [Conversation] {
        let cutoff = now.addingTimeInterval(-ReaderLimits.maxFileAge)
        var result: [String: Conversation] = [:]
        for row in summaryRows(in: root) {
            result[row.conversationID] = Conversation(row: row, root: root)
        }
        for (id, transcript) in transcripts(in: root, since: cutoff) {
            // Noch nicht (oder gar nicht) in der Zusammenfassung: allein aus dem Protokoll anzeigen.
            result[id, default: Conversation(
                row: SummaryRow(
                    conversationID: id, title: "", status: "", agentName: nil, parentConversationID: nil,
                    nestingDepth: 0, notFullyIdle: false, stepCount: 0, lastModifiedTime: transcript.modifiedAt,
                    workspaceURIs: nil
                ),
                root: root
            )].transcript = transcript
        }

        let workspaces = workspacePaths(in: root)
        return result.values.filter { $0.updatedAt >= cutoff }.map { conversation in
            var conversation = conversation
            if parseWorkspaceProject(from: conversation.row.workspaceURIs).path == nil {
                conversation.row.workspaceURIs = workspaces[conversation.row.conversationID]
                    ?? conversation.transcript?.workingDirectory
            }
            return conversation
        }
    }

    private static func modificationDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    private static func summaryRows(in root: URL) -> [SummaryRow] {
        let url = root.appendingPathComponent("conversation_summaries.db")
        guard let stamp = [url.path, url.path + "-wal"].compactMap(modificationDate).max() else { return [] }
        let known = cache.with { $0.summaries[url.path] }
        if let known, known.stamp == stamp { return known.rows }

        guard let rows = SQLiteCopy.withCopiedDatabase(at: url, { readSummaryRows(fromDatabaseAt: $0) }) else {
            // Kopie mitten im Schreiben erwischt: letzten guten Stand behalten und beim nächsten Scan neu versuchen.
            return known?.rows ?? []
        }
        cache.with { $0.summaries[url.path] = (stamp, rows) }
        return rows
    }

    /// Schrittprotokolle unter `brain/<id>/.system_generated/logs/`.
    private static func transcripts(in root: URL, since cutoff: Date) -> [String: AntigravityTranscript] {
        let brain = root.appendingPathComponent("brain", isDirectory: true)
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: brain.path)) ?? []
        var result: [String: AntigravityTranscript] = [:]
        for id in ids where !id.hasPrefix(".") {
            let logs = brain.appendingPathComponent("\(id)/.system_generated/logs", isDirectory: true)
            // Die gekürzte Fassung genügt und passt eher ins gelesene Dateiende.
            for name in ["transcript.jsonl", "transcript_full.jsonl"] {
                let url = logs.appendingPathComponent(name)
                guard let modified = modificationDate(url.path) else { continue }
                guard modified >= cutoff else { break }
                if let known = cache.with({ $0.transcripts[url.path] }), known.modifiedAt == modified {
                    result[id] = known
                    break
                }
                guard let tail = TailFileReader.readTail(of: url),
                      let transcript = AntigravityTranscript.parse(
                        headData: TailFileReader.readHead(of: url), tailData: tail, modifiedAt: modified
                      ) else { continue }
                cache.with { $0.transcripts[url.path] = transcript }
                result[id] = transcript
                break
            }
        }
        return result
    }

    /// `history.jsonl` der Kommandozeile ordnet Unterhaltungen ihrem Projektordner zu. Prompts darin bleiben ungenutzt.
    private static func workspacePaths(in root: URL) -> [String: String] {
        let url = root.appendingPathComponent("history.jsonl")
        guard let stamp = modificationDate(url.path) else { return [:] }
        if let known = cache.with({ $0.workspaces[url.path] }), known.stamp == stamp { return known.paths }
        guard let data = TailFileReader.readTail(of: url) else { return [:] }
        var paths: [String: String] = [:]
        for line in TailFileReader.lines(from: data) {
            guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let id = entry["conversationId"] as? String,
                  let workspace = entry["workspace"] as? String else { continue }
            paths[id] = workspace
        }
        cache.with { $0.workspaces[url.path] = (stamp, paths) }
        return paths
    }

    private static func model(for conversation: Conversation, now: Date) -> (name: String, effort: String?)? {
        let row = conversation.row
        let url = conversation.root.appendingPathComponent("conversations/\(row.conversationID).db")
        let active = row.status.contains("RUNNING") || row.notFullyIdle
            || now.timeIntervalSince(conversation.updatedAt) <= ReaderLimits.activeWindow
        if let known = cache.with({ $0.models[url.path] }),
           !(active && now.timeIntervalSince(known.readAt) > modelRefreshInterval) {
            return known.info
        }
        let info: (name: String, effort: String?)? = SQLiteCopy.withCopiedDatabase(at: url) { copied in
            readModel(fromConversationDB: copied)
        }
        cache.with { $0.models[url.path] = (info, now) }
        return info
    }

    // MARK: - Reine Parse-Funktionen

    /// Ermittelt den häufigsten Modellnamen aus den Roh-Blobs der Tabelle `gen_metadata`.
    static func parseModel(fromBlobs blobs: [Data]) -> (name: String, effort: String?)? {
        guard !blobs.isEmpty,
              let regex = try? NSRegularExpression(pattern: modelPattern, options: [.caseInsensitive]) else {
            return nil
        }

        var counts: [String: Int] = [:]
        for blob in blobs where !blob.isEmpty {
            // ISO-Latin-1 bildet jedes Byte 1:1 ab, sodass ASCII-Modellnamen im Protobuf-Blob intakt bleiben.
            guard let text = String(bytes: blob, encoding: .isoLatin1) else { continue }
            let nsText = text as NSString
            let range = NSRange(location: 0, length: nsText.length)
            let matches = regex.matches(in: text, range: range)
            for match in matches {
                let matched = nsText.substring(with: match.range)
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
                    .lowercased()
                guard !matched.isEmpty else { continue }
                counts[matched, default: 0] += 1
            }
        }

        guard let winner = counts.max(by: { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            if lhs.key.count != rhs.key.count { return lhs.key.count < rhs.key.count }
            return lhs.key > rhs.key
        })?.key else {
            return nil
        }

        let formatted = ModelName.display(winner)
        return formatted.name.isEmpty ? nil : formatted
    }

    /// Extrahiert Projektname und Pfad aus `workspace_uris` (JSON-Array, URI-Liste oder Einzelpfad).
    static func parseWorkspaceProject(from raw: String?) -> (name: String?, path: String?) {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return (nil, nil)
        }

        if raw.hasPrefix("["),
           let data = raw.data(using: .utf8),
           let array = (try? JSONSerialization.jsonObject(with: data)) as? [String],
           let first = array.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return AgentText.projectInfo(from: first)
        }

        let separators = CharacterSet(charactersIn: ",\n;")
        let candidates = raw.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'"))) }
            .filter { !$0.isEmpty }

        if let first = candidates.first {
            return AgentText.projectInfo(from: first)
        }
        return (nil, nil)
    }

    /// Bestimmt den Zustand aus Zusammenfassung und Schrittprotokoll.
    static func state(for row: SummaryRow, transcript: AntigravityTranscript?, isRoot: Bool, now: Date) -> AgentState {
        let status = row.status.uppercased()
        let running = status.contains("RUNNING") || row.notFullyIdle

        if let transcript {
            let age = now.timeIntervalSince(max(row.lastModifiedTime, transcript.modifiedAt))
            // Hinkt die Zusammenfassung dem Protokoll hinterher, zählt nur das Protokoll.
            let summaryIsCurrent = row.lastModifiedTime.addingTimeInterval(freshWindow) >= transcript.modifiedAt
            if transcript.asksUser, age <= openTurnWindow { return .waiting }
            if summaryIsCurrent, running { return .working }
            if summaryIsCurrent, status.contains("WAITING") { return .waiting }
            guard transcript.turnEnded else { return age <= openTurnWindow ? .working : .finished }
            if age <= ReaderLimits.waitingThreshold { return .working }
            return isRoot && age <= ReaderLimits.activeWindow ? .waiting : .finished
        }

        let age = now.timeIntervalSince(row.lastModifiedTime)
        // Kommandozeilen-Läufe (`agy -p`) bleiben in der Zusammenfassung auf IDLE, während sie arbeiten;
        // die Datenbank wird dann aber alle paar Sekunden aktualisiert. Frische Änderung = arbeitet.
        if running || age <= freshWindow { return .working }
        if status.contains("WAITING") { return .waiting }
        guard age <= ReaderLimits.activeWindow else { return .finished }
        guard status.contains("IDLE") else { return .working }
        return isRoot ? .waiting : .finished
    }

    /// Wandelt eine Zeile aus `conversation_summaries` samt optionalem Protokoll und Modell in eine `AgentSession`.
    static func buildSession(
        from row: SummaryRow,
        transcript: AntigravityTranscript? = nil,
        modelInfo: (name: String, effort: String?)?,
        now: Date = Date()
    ) -> AgentSession {
        let parentID: String?
        if let rawParent = row.parentConversationID?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawParent.isEmpty {
            parentID = "antigravity:\(rawParent)"
        } else {
            parentID = nil
        }

        let delegatedTitle = transcript?.delegatedTitle ?? DelegationParser.parse(prompt: row.title)
        let isDelegated = delegatedTitle != nil
        let cleanTitle = AgentText.truncate(row.title, maxLength: 64)
        // „self“ ist nur Antigravitys interner Name für eine Kopie des Hauptagenten.
        let cleanRole = row.agentName.map(AgentText.cleanLine).flatMap { $0.isEmpty || $0 == "self" ? nil : $0 }

        let title: String
        if let delegatedTitle {
            title = delegatedTitle
        } else if !cleanTitle.isEmpty {
            title = cleanTitle
        } else if let prompt = transcript?.title {
            title = prompt
        } else if let cleanRole {
            title = cleanRole
        } else if let folder = parseWorkspaceProject(from: row.workspaceURIs).name {
            // Ohne Titel (z. B. `agy -p`): Ordnername zeigen, damit man erkennt, woran gearbeitet wird.
            title = "\(folder) · CLI"
        } else {
            title = "Antigravity"
        }

        let state = state(for: row, transcript: transcript, isRoot: parentID == nil, now: now)
        let projectInfo = parseWorkspaceProject(from: row.workspaceURIs)
        let stepText: String? = row.stepCount > 0
            ? (row.stepCount == 1 ? "1 Schritt" : "\(row.stepCount) Schritte")
            : nil

        // Ohne Protokoll ist nur die Zahl der Schritte bekannt.
        let steps: [AgentActivity] = stepText.map { text in
            [AgentActivity(
                id: "agy-steps-\(row.conversationID)-\(row.stepCount)",
                timestamp: row.lastModifiedTime,
                tool: state == .working ? "Läuft" : (state == .waiting ? "Wartet" : "Abgeschlossen"),
                summary: text
            )]
        } ?? []
        let activities = transcript.map(\.activities).flatMap { $0.isEmpty ? nil : $0 } ?? steps
        let updatedAt = max(row.lastModifiedTime, transcript?.modifiedAt ?? .distantPast)

        return AgentSession(
            id: "antigravity:\(row.conversationID)",
            tool: .antigravity,
            parentID: parentID,
            title: title,
            role: cleanRole,
            model: modelInfo?.name ?? transcript?.model,
            effort: modelInfo == nil ? transcript?.effort : modelInfo?.effort,
            project: projectInfo.name,
            projectPath: projectInfo.path,
            isDelegated: isDelegated,
            state: state,
            activity: transcript?.activities.first?.displayLine ?? stepText,
            activities: activities,
            startedAt: min(transcript?.startedAt ?? updatedAt, updatedAt),
            updatedAt: updatedAt
        )
    }

    // MARK: - SQLite-Lesezugriffe (ausschließlich auf Kopien)

    /// Schreibbar, weil SQLite eine Datenbank im WAL-Modus ohne `-wal`/`-shm` sonst nicht öffnen kann.
    /// `agy` räumt beide beim Beenden weg. Betrifft nur die temporäre Kopie, nie das Original.
    private static let copyOpenFlags = SQLITE_OPEN_READWRITE

    /// Liest Zeilen aus einer bereits kopierten `conversation_summaries.db`; nil, wenn sie nicht lesbar ist.
    static func readSummaryRows(fromDatabaseAt dbURL: URL) -> [SummaryRow]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, copyOpenFlags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }

        // Ältere und neuere Fassungen kennen nicht alle Spalten: Fehlende als NULL lesen, statt gar nichts zu zeigen.
        let existing = columnNames(of: "conversation_summaries", in: db)
        guard existing.contains("conversation_id"), existing.contains("last_modified_time") else { return nil }
        let columns = [
            "conversation_id", "title", "status", "agent_name", "parent_conversation_id",
            "nesting_depth", "not_fully_idle", "step_count", "last_modified_time", "workspace_uris",
        ].map { existing.contains($0) ? $0 : "NULL" }
        let sql = "SELECT \(columns.joined(separator: ", ")) FROM conversation_summaries"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        var rows: [SummaryRow] = []
        var result = sqlite3_step(stmt)
        while result == SQLITE_ROW {
            defer { result = sqlite3_step(stmt) }
            guard let id = columnString(stmt, 0), !id.isEmpty else { continue }
            guard let modified = columnDate(stmt, 8) else { continue }

            let title = columnString(stmt, 1) ?? ""
            let status = columnString(stmt, 2) ?? ""
            let agentName = columnString(stmt, 3)
            let parentID = columnString(stmt, 4)
            let nestingDepth = Int(sqlite3_column_int64(stmt, 5))
            let notFullyIdle = sqlite3_column_int64(stmt, 6) != 0
            let stepCount = Int(sqlite3_column_int64(stmt, 7))
            let workspaceURIs = columnString(stmt, 9)

            rows.append(SummaryRow(
                conversationID: id,
                title: title,
                status: status,
                agentName: agentName,
                parentConversationID: parentID,
                nestingDepth: nestingDepth,
                notFullyIdle: notFullyIdle,
                stepCount: stepCount,
                lastModifiedTime: modified,
                workspaceURIs: workspaceURIs
            ))
        }
        return result == SQLITE_DONE ? rows : nil
    }

    private static func columnNames(of table: String, in db: OpaquePointer) -> Set<String> {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var names = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let name = columnString(stmt, 1) { names.insert(name) }
        }
        return names
    }

    /// Liest alle Blob-/Text-Spalten aus `gen_metadata` einer kopierten Konversations-Datenbank.
    static func readModel(fromConversationDB dbURL: URL) -> (name: String, effort: String?)? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, copyOpenFlags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return nil
        }
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT * FROM gen_metadata ORDER BY rowid DESC LIMIT 5", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        defer { sqlite3_finalize(stmt) }

        let columnCount = sqlite3_column_count(stmt)
        var blobs: [Data] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            for col in 0..<columnCount {
                let type = sqlite3_column_type(stmt, col)
                if type == SQLITE_BLOB, let bytes = sqlite3_column_blob(stmt, col) {
                    let count = Int(sqlite3_column_bytes(stmt, col))
                    if count > 0 {
                        blobs.append(Data(bytes: bytes, count: count))
                    }
                } else if type == SQLITE_TEXT, let text = columnString(stmt, col), !text.isEmpty {
                    blobs.append(Data(text.utf8))
                }
            }
        }
        return parseModel(fromBlobs: blobs)
    }

    private static func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0 else { return "" }
        return String(decoding: UnsafeBufferPointer(start: ptr, count: count), as: UTF8.self)
    }

    private static func columnDate(_ stmt: OpaquePointer?, _ index: Int32) -> Date? {
        switch sqlite3_column_type(stmt, index) {
        case SQLITE_TEXT:
            guard let text = columnString(stmt, index) else { return nil }
            if let iso = AgentDateParser.parseISO8601(text) { return iso }
            if let number = Double(text) { return AgentDateParser.parseUnixTimestamp(number) }
            return nil
        case SQLITE_INTEGER:
            return AgentDateParser.parseUnixTimestamp(Double(sqlite3_column_int64(stmt, index)))
        case SQLITE_FLOAT:
            return AgentDateParser.parseUnixTimestamp(sqlite3_column_double(stmt, index))
        default:
            return nil
        }
    }
}
