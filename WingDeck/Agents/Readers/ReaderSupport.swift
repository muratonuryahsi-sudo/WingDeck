//
//  ReaderSupport.swift
//  WingDeck
//
//  Gemeinsame Hilfen für die Agenten-Leser: Tail-Lesen großer JSONL-Dateien,
//  Datums-/Text-Helfer und sichere SQLite-Kopie (inkl. -wal/-shm).
//

import Foundation

/// Feste Schwellenwerte für alle Sitzungsleser.
nonisolated enum ReaderLimits {
    /// Maximale Bytes am Dateiende für JSONL-Protokolle (256 KB).
    static let tailBytes = 256 * 1024
    /// Maximale Bytes am Dateianfang für Metadaten und erste Nutzerzeile (32 KB).
    static let headBytes = 32 * 1024
    /// Nur Dateien berücksichtigen, die innerhalb der letzten 24 Stunden geändert wurden.
    static let maxFileAge: TimeInterval = 24 * 3600
    /// Aktivitätsfenster: innerhalb von 2 Minuten geänderte Datei gilt als aktiv.
    static let activeWindow: TimeInterval = 120
    /// Nach 20 Sekunden ohne weitere Änderung nach abgeschlossener Antwort gilt eine Sitzung als „wartet“.
    static let waitingThreshold: TimeInterval = 20
    /// Höchstzahl gespeicherter Tätigkeiten je Sitzung fürs Detailblatt.
    static let maxActivities = 15
}

/// Liest gezielt den Anfang oder das Ende großer Text-/JSONL-Dateien ohne komplette Datei in den Speicher zu laden.
nonisolated enum TailFileReader {
    /// Liest die letzten `maxBytes` einer Datei und verwirft eine eventuell angeschnittene erste Zeile.
    static func readTail(of url: URL, maxBytes: Int = ReaderLimits.tailBytes) -> Data? {
        guard maxBytes > 0, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        do {
            let fileSize = try handle.seekToEnd()
            guard fileSize > 0 else { return Data() }

            if fileSize <= UInt64(maxBytes) {
                try handle.seek(toOffset: 0)
                return try handle.readToEnd()
            }

            let offset = fileSize - UInt64(maxBytes)
            try handle.seek(toOffset: offset)
            guard let chunk = try handle.readToEnd() else { return nil }

            // Angeschnittene erste Zeile bis zum ersten Zeilenumbruch verwerfen.
            if let newlineIndex = chunk.firstIndex(of: UInt8(ascii: "\n")) {
                let next = chunk.index(after: newlineIndex)
                return next < chunk.endIndex ? Data(chunk[next...]) : Data()
            }
            return chunk
        } catch {
            return nil
        }
    }

    /// Liest die ersten `maxBytes` einer Datei (z. B. für `session_meta` oder die erste Nutzerzeile).
    static func readHead(of url: URL, maxBytes: Int = ReaderLimits.headBytes) -> Data? {
        guard maxBytes > 0, let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        do {
            let fileSize = try handle.seekToEnd()
            guard fileSize > 0 else { return Data() }
            try handle.seek(toOffset: 0)
            guard let chunk = try handle.read(upToCount: maxBytes) else { return nil }
            if fileSize <= UInt64(maxBytes) {
                return chunk
            }
            // Angeschnittene letzte Zeile abschneiden, falls die Datei größer war.
            if let lastNewline = chunk.lastIndex(of: UInt8(ascii: "\n")) {
                return Data(chunk[..<lastNewline])
            }
            return chunk
        } catch {
            return nil
        }
    }

    /// Zerlegt Rohdaten zeilenweise und entfernt leere Zeilen sowie `\r`.
    static func lines(from data: Data) -> [Data] {
        guard !data.isEmpty else { return [] }
        return data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true).compactMap { slice in
            var end = slice.endIndex
            while end > slice.startIndex && slice[slice.index(before: end)] == UInt8(ascii: "\r") {
                end = slice.index(before: end)
            }
            guard end > slice.startIndex else { return nil }
            return Data(slice[slice.startIndex..<end])
        }
    }
}

/// Parst ISO-8601-Zeitstempel (inkl. Mikrosekunden) sowie Unix-Zeitstempel (s/ms/µs/ns).
nonisolated enum AgentDateParser {
    // Einmal anlegen: Der Formatter ist thread-sicher, seine Erzeugung pro Protokollzeile kostete dauerhaft einen CPU-Kern.
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()

    static func parseISO8601(_ text: String) -> Date? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // SQLite-Stil „2026-12-13 19:38:06.9+00:00“ (Leerzeichen statt T), z. B. bei Antigravity.
        if trimmed.count > 10, trimmed[trimmed.index(trimmed.startIndex, offsetBy: 10)] == " " {
            trimmed.replaceSubrange(
                trimmed.index(trimmed.startIndex, offsetBy: 10)...trimmed.index(trimmed.startIndex, offsetBy: 10),
                with: "T"
            )
        }

        if let date = fractional.date(from: trimmed) {
            return date
        }

        // ISO8601DateFormatter unterstützt nur Millisekunden: Mikro-/Nanosekunden auf 3 Stellen kürzen.
        if let dot = trimmed.firstIndex(of: "."),
           let zone = trimmed[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" || $0 == "z" }) {
            let fraction = trimmed[trimmed.index(after: dot)..<zone].prefix(3)
            let normalized = String(trimmed[..<dot]) + "." + fraction + String(trimmed[zone...])
            if let date = fractional.date(from: normalized) {
                return date
            }
        }

        return plain.date(from: trimmed)
    }

    /// Wandelt Sekunden, Millisekunden, Mikrosekunden oder Nanosekunden seit 1970 in `Date`.
    static func parseUnixTimestamp(_ value: Double) -> Date? {
        guard value.isFinite, value > 0 else { return nil }
        if value > 1e16 {
            return Date(timeIntervalSince1970: value / 1_000_000_000)
        }
        if value > 1e13 {
            return Date(timeIntervalSince1970: value / 1_000_000)
        }
        if value > 1e11 {
            return Date(timeIntervalSince1970: value / 1_000)
        }
        return Date(timeIntervalSince1970: value)
    }
}

/// Text- und Pfad-Aufbereitung für kompakte Tätigkeitszeilen und Projektnamen.
nonisolated enum AgentText {
    /// Vom Tool eingefügter Kontext (AGENTS.md, Umgebung), kein echter Auftrag: nicht als Titel nehmen.
    static func isInjectedContext(_ text: String) -> Bool {
        let head = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80).lowercased()
        return head.hasPrefix("# agents.md") || head.hasPrefix("<instructions>") || head.hasPrefix("<environment_context>")
            || head.hasPrefix("<user_instructions>") || head.contains("agents.md instructions")
    }

    /// Verdichtet Leerzeichen/Zeilenumbrüche auf eine Zeile und kürzt mit „…“.
    static func truncate(_ text: String, maxLength: Int = 80) -> String {
        let compact = cleanLine(text)
        guard compact.count > maxLength, maxLength > 1 else { return compact }
        let cutoff = compact.index(compact.startIndex, offsetBy: maxLength - 1)
        return String(compact[..<cutoff]).trimmingCharacters(in: .whitespaces) + "…"
    }

    static func cleanLine(_ text: String) -> String {
        text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Extrahiert Ordnername und normalisierten Pfad aus einem Pfad oder einer `file://`-URI.
    static func projectInfo(from rawPathOrURI: String?) -> (name: String?, path: String?) {
        guard let raw = rawPathOrURI?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return (nil, nil)
        }
        let path: String
        if raw.hasPrefix("file://"), let url = URL(string: raw) {
            path = url.path
        } else {
            path = raw
        }
        var normalized = path
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        guard !normalized.isEmpty, normalized != "/" else { return (nil, nil) }
        let name = URL(fileURLWithPath: normalized).lastPathComponent
        return (name.isEmpty ? nil : name, normalized)
    }

    /// Baut aus Werkzeugname und optionalem Parameter eine kurze Tätigkeitszeile.
    static func formatActivity(tool: String, parameter: String?) -> String {
        let cleanTool = cleanLine(tool)
        guard let parameter else { return cleanTool }
        let cleanParam = truncate(parameter, maxLength: 60)
        guard !cleanParam.isEmpty else { return cleanTool }
        guard !cleanTool.isEmpty else { return cleanParam }
        return "\(cleanTool): \(cleanParam)"
    }

    /// Liest den aussagekräftigsten kurzen Parameter aus einem Tool-Input-Dictionary.
    static func shortParameter(from input: [String: Any], toolName: String) -> String? {
        let pathKeys = ["file_path", "filePath", "path", "target_file", "notebook_path",
                        "AbsolutePath", "TargetFile", "Path", "DirectoryPath"]
        for key in pathKeys {
            if let path = input[key] as? String, !path.isEmpty {
                let fileName = URL(fileURLWithPath: path).lastPathComponent
                return truncate(fileName.isEmpty ? path : fileName, maxLength: 48)
            }
        }

        let commandKeys = ["command", "cmd", "CommandLine"]
        for key in commandKeys {
            if let command = input[key] as? String, !command.isEmpty {
                // Datenschutz: nur Programm und erstes Argument, keine Parameter (können Geheimnisse enthalten).
                return commandHead(command)
            }
            if let parts = input[key] as? [String], !parts.isEmpty {
                return commandHead(parts.joined(separator: " "))
            }
        }

        // Datenschutz: keine Prompts, Suchanfragen oder ganzen URLs; nur Beschreibung/Typ, bei URLs der Host.
        for key in ["description", "subagent_type"] {
            if let value = input[key] as? String, !value.isEmpty {
                return truncate(value, maxLength: 52)
            }
        }
        if let url = ((input["url"] ?? input["Url"]) as? String).flatMap(URL.init(string:)), let host = url.host() {
            return host
        }
        return nil
    }

    /// "cd app && /usr/bin/git status --short" → "git status"; Pfade auf den Dateinamen gekürzt.
    static func commandHead(_ command: String) -> String {
        let words = AgentShell.mainCommand(command).prefix(2).map { text -> String in
            return text.contains("/") ? (text.split(separator: "/").last.map(String.init) ?? text) : text
        }
        guard let program = words.first else { return "" }
        // Zweites Wort nur, wenn es ein harmloses Unterkommando ist (git status, swift test),
        // keine Zuweisung, kein Wert, keine Option mit Inhalt.
        if words.count > 1, let sub = words.last, sub.count <= 16, !sub.contains("="),
           sub.allSatisfy({ $0.isLetter || $0 == "-" }), sub.first?.isLetter == true {
            return truncate("\(program) \(sub)", maxLength: 40)
        }
        return truncate(program, maxLength: 40)
    }

    /// Parst einen JSON-Argument-String (wie bei Codex/Copilot) und extrahiert einen kurzen Parameter.
    static func shortParameter(fromJSONString raw: String, toolName: String) -> String? {
        // Kein JSON (z. B. Code-Schnipsel): Datenschutz geht vor, nur der Werkzeugname wird gezeigt.
        jsonObject(raw).flatMap { shortParameter(from: $0, toolName: toolName) }
    }

    static func jsonObject(_ raw: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
    }
}

/// Kopiert eine SQLite-Datenbank samt optionaler `-wal`- und `-shm`-Dateien in ein temporäres
/// Verzeichnis, damit laufende WAL-Datenbanken niemals direkt geöffnet werden.
nonisolated enum SQLiteCopy {
    static func withCopiedDatabase<T>(at sourceURL: URL, _ body: (URL) -> T?) -> T? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else { return nil }

        let tempDir = fm.temporaryDirectory
            .appendingPathComponent("wingdeck-sqlite-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        defer {
            try? fm.removeItem(at: tempDir)
        }

        let fileName = sourceURL.lastPathComponent
        let destDB = tempDir.appendingPathComponent(fileName)
        do {
            try fm.copyItem(at: sourceURL, to: destDB)
        } catch {
            return nil
        }

        for suffix in ["-wal", "-shm"] {
            let sidecarSource = URL(fileURLWithPath: sourceURL.path + suffix)
            if fm.fileExists(atPath: sidecarSource.path) {
                let sidecarDest = URL(fileURLWithPath: destDB.path + suffix)
                try? fm.copyItem(at: sidecarSource, to: sidecarDest)
            }
        }

        return body(destDB)
    }
}
