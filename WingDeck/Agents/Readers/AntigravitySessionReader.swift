//
//  AntigravitySessionReader.swift
//  WingDeck
//
//  Liest Antigravity-Sitzungen ausschließlich über temporäre Kopien der SQLite-Dateien
//  (`conversation_summaries.db` und `conversations/<id>.db`). Liest niemals `daemon/*.json`.
//

import Foundation
import SQLite3

/// Leser für Antigravity (`~/.gemini/antigravity/`).
nonisolated enum AntigravitySessionReader {
    /// Reine Zeilendarstellung aus `conversation_summaries` für testbare Weiterverarbeitung.
    struct SummaryRow: Equatable, Sendable {
        let conversationID: String
        let title: String
        let status: String
        let agentName: String?
        let parentConversationID: String?
        let nestingDepth: Int
        let notFullyIdle: Bool
        let stepCount: Int
        let lastModifiedTime: Date
        let workspaceURIs: String?
    }

    static var defaultDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".gemini/antigravity")
    }

    private static let modelPattern = #"gemini-[a-z0-9.\-]+|claude-(opus|sonnet|haiku)-[0-9\-]+"#

    /// Zwischenspeicher, damit nicht bei jedem Scan (alle 3 s) große Datenbanken kopiert werden:
    /// Zusammenfassungen nur neu lesen, wenn sich `conversation_summaries.db` (oder ihr WAL) geändert hat;
    /// Modelle je Konversation nur, wenn sie neu ist oder höchstens alle 10 min bei laufenden Konversationen.
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var root: String?
        var summariesStamp: Date?
        var rows: [SummaryRow] = []
        var models: [String: (info: (name: String, effort: String?)?, readAt: Date)] = [:]
    }
    private static let cache = Cache()
    private static let modelRefreshInterval: TimeInterval = 600
    /// Änderungen jünger als das gelten als laufende Arbeit.
    static let freshWindow: TimeInterval = 30

    /// Liest Sitzungen der letzten 24 Stunden aus kopierten SQLite-Datenbanken.
    /// `daemon/*.json` wird bewusst niemals angefasst.
    static func scan(rootDirectory: URL = defaultDirectory, now: Date = Date()) -> [AgentSession] {
        let summariesURL = rootDirectory.appendingPathComponent("conversation_summaries.db")
        let cutoff = now.addingTimeInterval(-ReaderLimits.maxFileAge)
        let stamp = [summariesURL, URL(fileURLWithPath: summariesURL.path + "-wal")]
            .compactMap { (try? FileManager.default.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date }
            .max()

        cache.lock.lock()
        if cache.root != rootDirectory.path {
            // Anderes Verzeichnis (z. B. in Tests): Zwischenspeicher verwerfen.
            cache.root = rootDirectory.path
            cache.summariesStamp = nil
            cache.rows = []
            cache.models = [:]
        }
        let cachedStamp = cache.summariesStamp
        let cachedRows = cache.rows
        cache.lock.unlock()

        let rows: [SummaryRow]
        if let stamp, stamp == cachedStamp {
            rows = cachedRows.filter { $0.lastModifiedTime >= cutoff }
        } else {
            guard let fresh = SQLiteCopy.withCopiedDatabase(at: summariesURL, { copiedURL in
                readSummaryRows(fromDatabaseAt: copiedURL, since: cutoff)
            }) else {
                return []
            }
            rows = fresh
            cache.lock.lock()
            cache.summariesStamp = stamp
            cache.rows = fresh
            cache.lock.unlock()
        }

        let conversationsDir = rootDirectory.appendingPathComponent("conversations", isDirectory: true)
        let processRuns = AgyProcessModels.runningRuns()
        // Pro Ordner nur die jüngste Unterhaltung mit einem laufenden Prozess verknüpfen.
        var claimedPaths = Set<String>()
        let newestFirst = rows.sorted { $0.lastModifiedTime > $1.lastModifiedTime }
        var sessions: [String: AgentSession] = [:]
        for row in newestFirst {
            let stored = model(for: row, in: conversationsDir, now: now)
            var session = buildSession(from: row, modelInfo: stored, now: now)
            let path = session.projectPath.map { ($0 as NSString).standardizingPath }
            if row.parentConversationID?.isEmpty ?? true,
               let path, !claimedPaths.contains(path),
               let run = AgyProcessModels.match(projectPath: path, in: processRuns, allowSingleFallback: false) {
                // Prozess läuft noch: arbeitet, Modell aus den Argumenten (CLI speichert es nicht).
                claimedPaths.insert(path)
                let info = stored ?? (run.model.map(AgyProcessModels.displayName) ?? "Antigravity", run.effort)
                session = buildSession(from: row, modelInfo: info, now: now)
                session.state = .working
            } else if stored == nil, session.state == .working, row.parentConversationID?.isEmpty ?? true,
                      let run = AgyProcessModels.match(projectPath: path, in: processRuns) {
                session = buildSession(
                    from: row,
                    modelInfo: (run.model.map(AgyProcessModels.displayName) ?? "Antigravity", run.effort),
                    now: now
                )
            }
            sessions[row.conversationID] = session
        }
        return rows.compactMap { sessions[$0.conversationID] }
    }

    private static func model(for row: SummaryRow, in directory: URL, now: Date) -> (name: String, effort: String?)? {
        cache.lock.lock()
        let cached = cache.models[row.conversationID]
        cache.lock.unlock()
        let running = row.status.contains("RUNNING") || row.notFullyIdle
        if let cached, !(running && now.timeIntervalSince(cached.readAt) > modelRefreshInterval) {
            return cached.info
        }
        let convDB = directory.appendingPathComponent("\(row.conversationID).db")
        let info: (name: String, effort: String?)? = SQLiteCopy.withCopiedDatabase(at: convDB) { copied in
            readModel(fromConversationDB: copied)
        }
        cache.lock.lock()
        cache.models[row.conversationID] = (info, now)
        cache.lock.unlock()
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

    /// Wandelt eine Zeile aus `conversation_summaries` samt optionalem Modell in eine `AgentSession`.
    static func buildSession(
        from row: SummaryRow,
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

        let delegatedTitle = DelegationParser.parse(prompt: row.title)
        let isDelegated = delegatedTitle != nil
        let cleanTitle = AgentText.truncate(row.title, maxLength: 64)
        let cleanRole = row.agentName.map(AgentText.cleanLine).flatMap { $0.isEmpty ? nil : $0 }

        let title: String
        if let delegatedTitle {
            title = delegatedTitle
        } else if !cleanTitle.isEmpty {
            title = cleanTitle
        } else if let cleanRole {
            title = cleanRole
        } else if let folder = parseWorkspaceProject(from: row.workspaceURIs).name {
            // Ohne Titel (z. B. `agy -p`): Ordnername zeigen, damit man erkennt, woran gearbeitet wird.
            title = "\(folder) · CLI"
        } else {
            title = "Antigravity"
        }

        let upperStatus = row.status.uppercased()
        let age = now.timeIntervalSince(row.lastModifiedTime)
        let state: AgentState
        // Kommandozeilen-Läufe (`agy -p`) bleiben in der Zusammenfassung auf IDLE, während sie arbeiten;
        // die Datenbank wird dann aber alle paar Sekunden aktualisiert. Frische Änderung = arbeitet.
        if upperStatus.contains("RUNNING") || row.notFullyIdle || age <= Self.freshWindow {
            state = .working
        } else if upperStatus.contains("WAITING") {
            state = .waiting
        } else if upperStatus.contains("IDLE") {
            if parentID == nil && age <= ReaderLimits.activeWindow {
                state = .waiting
            } else {
                state = .finished
            }
        } else if age <= ReaderLimits.activeWindow {
            state = .working
        } else {
            state = .finished
        }

        let projectInfo = parseWorkspaceProject(from: row.workspaceURIs)
        let stepText: String? = row.stepCount > 0
            ? (row.stepCount == 1 ? "1 Schritt" : "\(row.stepCount) Schritte")
            : nil

        let activities: [AgentActivity] = stepText.map { text in
            [AgentActivity(
                id: "agy-steps-\(row.conversationID)-\(row.stepCount)",
                timestamp: row.lastModifiedTime,
                tool: state == .working ? "Läuft" : (state == .waiting ? "Wartet" : "Abgeschlossen"),
                summary: text
            )]
        } ?? []

        return AgentSession(
            id: "antigravity:\(row.conversationID)",
            tool: .antigravity,
            parentID: parentID,
            title: title,
            role: cleanRole,
            model: modelInfo?.name,
            effort: modelInfo?.effort,
            project: projectInfo.name,
            projectPath: projectInfo.path,
            isDelegated: isDelegated,
            state: state,
            activity: stepText,
            activities: activities,
            startedAt: row.lastModifiedTime,
            updatedAt: row.lastModifiedTime
        )
    }

    // MARK: - SQLite-Lesezugriffe (ausschließlich auf Kopien)

    /// Liest Zeilen aus einer bereits kopierten `conversation_summaries.db`.
    static func readSummaryRows(fromDatabaseAt dbURL: URL, since cutoff: Date) -> [SummaryRow] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return []
        }
        defer { sqlite3_close(db) }

        let sql = """
        SELECT conversation_id, title, status, agent_name, parent_conversation_id,
               nesting_depth, not_fully_idle, step_count, last_modified_time, workspace_uris
        FROM conversation_summaries
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return []
        }
        defer { sqlite3_finalize(stmt) }

        var rows: [SummaryRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let id = columnString(stmt, 0), !id.isEmpty else { continue }
            guard let modified = columnDate(stmt, 8), modified >= cutoff else { continue }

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
        return rows
    }

    /// Liest alle Blob-/Text-Spalten aus `gen_metadata` einer kopierten Konversations-Datenbank.
    static func readModel(fromConversationDB dbURL: URL) -> (name: String, effort: String?)? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dbURL.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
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
