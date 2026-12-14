import Foundation
import SQLite3

/// Die ChatGPT-App führt Work-Sitzungen auch ohne lokale Codex-Rollout-Datei.
nonisolated enum ChatGPTWorkReader {
    static var defaultDatabase: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sqlite/codex.db")
    }

    static var defaultLogs: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/com.openai.codex")
    }

    static func scan(database: URL = defaultDatabase, logs: URL = defaultLogs, now: Date = Date()) -> [AgentSession] {
        let catalog = readCatalog(database: database, now: now)
        // Bei neuen Aufträgen erscheint der Katalogeintrag erst nach der Antwort.
        return catalog + liveSessions(logs: logs, now: now).filter { live in
            !catalog.contains { $0.id == live.id }
        }
    }

    private static func liveSessions(logs: URL, now: Date) -> [AgentSession] {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "yyyy/MM/dd"
        // Nach einem Absturz fehlt ggf. die Abschlusszeile.
        let cutoff = now.addingTimeInterval(-3600)
        let days = Set([format.string(from: now), format.string(from: cutoff)])
        var starts: [String: Date] = [:]
        var ends: [String: Date] = [:]
        for day in days {
            let directory = logs.appending(path: day)
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey]
            )) ?? []
            for file in files where file.lastPathComponent.hasPrefix("codex-desktop-") && file.pathExtension == "log" {
                guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      modified >= cutoff, let data = TailFileReader.readTail(of: file) else { continue }
                for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                    guard let marker = line.range(of: " local Work session route conversationId="),
                          let stamp = AgentDateParser.parseISO8601(String(line.prefix(24))),
                          stamp >= cutoff, stamp <= now,
                          let raw = line[marker.upperBound...].split(separator: " ").first else { continue }
                    let id = String(raw)
                    guard id.hasPrefix("local-chatgpt:") || UUID(uuidString: id) != nil else { continue }
                    let prefix = line[..<marker.lowerBound]
                    if prefix.hasSuffix("IAB_LIFECYCLE prepared") {
                        starts[id] = max(starts[id] ?? .distantPast, stamp)
                    } else if prefix.hasSuffix("IAB_LIFECYCLE canceled") {
                        ends[id] = max(ends[id] ?? .distantPast, stamp)
                    }
                }
            }
        }
        return starts.compactMap { id, start in
            guard start > (ends[id] ?? .distantPast) else { return nil }
            return AgentSession(id: "codex:\(id)", tool: .codex, title: "ChatGPT · Codex",
                                state: .working, startedAt: start, updatedAt: start)
        }
    }

    private static func readCatalog(database: URL, now: Date) -> [AgentSession] {
        SQLiteCopy.withCopiedDatabase(at: database) { url in
            var handle: OpaquePointer?
            defer { sqlite3_close(handle) }
            guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }

            // Nur Work-Metadaten. Gewöhnliche Chats und lokale CLI-Threads bleiben außen vor.
            let sql = """
                SELECT t.thread_id, t.display_title, t.cwd, t.source_created_at, t.source_updated_at,
                       (SELECT MAX(observed_at_ms) FROM active_chat_turns WHERE thread_id = t.thread_id)
                FROM local_thread_catalog t
                WHERE t.missing_candidate = 0 AND t.conversation_origin = 'tpp'
                  AND t.source_kind = 'chatgpt' AND t.source_updated_at BETWEEN ? AND ?
                """
            var query: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &query, nil) == SQLITE_OK else { return nil }
            defer { sqlite3_finalize(query) }
            sqlite3_bind_double(query, 1, now.timeIntervalSince1970 - ReaderLimits.maxFileAge)
            sqlite3_bind_double(query, 2, now.timeIntervalSince1970)

            var sessions: [AgentSession] = []
            while sqlite3_step(query) == SQLITE_ROW {
                func text(_ column: Int32) -> String? {
                    sqlite3_column_text(query, column).map { String(cString: $0) }
                }
                guard let id = text(0), !id.isEmpty else { continue }
                let title = AgentText.truncate(text(1) ?? "", maxLength: 64)
                let project = AgentText.projectInfo(from: text(2))
                let start = Date(timeIntervalSince1970: sqlite3_column_double(query, 3))
                let updated = Date(timeIntervalSince1970: sqlite3_column_double(query, 4))
                let observed = Date(timeIntervalSince1970: sqlite3_column_double(query, 5) / 1000)
                let last = max(updated, observed)
                let state: AgentState
                if now.timeIntervalSince(last) > ReaderLimits.activeWindow {
                    state = .finished
                } else {
                    state = sqlite3_column_type(query, 5) == SQLITE_NULL ? .waiting : .working
                }
                sessions.append(AgentSession(
                    id: "codex:\(id)", tool: .codex, title: title.isEmpty ? "Codex" : title,
                    role: "ChatGPT", project: project.name, projectPath: project.path,
                    state: state, startedAt: min(start, last), updatedAt: last
                ))
            }
            return sessions
        } ?? []
    }
}
