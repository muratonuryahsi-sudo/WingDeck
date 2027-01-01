import ColorSync
import CoreGraphics
import Foundation

nonisolated enum DisplaySetting: String, CaseIterable, Sendable {
    case luminance, contrast, midtones, red, green, blue

    var title: String {
        switch self {
        case .luminance: "Helligkeit"
        case .contrast: "Kontrast"
        case .midtones: "Mitteltöne"
        case .red: "Rot"
        case .green: "Grün"
        case .blue: "Blau"
        }
    }
}

nonisolated struct DisplayLevels: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    var values: [String: Int] = [:]
    var limits: [String: Int] = [:]

    static func parseList(_ list: String) -> [Self] {
        list.split(whereSeparator: \.isNewline).compactMap { row in
            guard row.first == "[", let end = row.firstIndex(of: "]"), let start = row.lastIndex(of: "("),
                  end < start, row.last == ")",
                  let uuid = UUID(uuidString: String(row[row.index(after: start)..<row.index(before: row.endIndex)])) else { return nil }
            let name = row[row.index(after: end)..<start].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            return Self(id: uuid.uuidString, name: name)
        }
    }

    /// Lässt den MacBook-Bildschirm weg (kein DDC, bei m1ddc „Unknown Display“) und ordnet
    /// die Monitore von links nach rechts wie auf dem Tisch. Unbekannte bleiben am Ende.
    static func arrange(_ devices: [Self], places: [String: DisplayPlace]) -> [Self] {
        devices.filter { places[$0.id]?.isBuiltin != true }
            .sorted { (places[$0.id]?.x ?? .infinity) < (places[$1.id]?.x ?? .infinity) }
    }

    func target(_ value: Int, for key: String) -> Int? {
        guard let limit = limits[key], limit > 0, values[key] != nil else { return nil }
        return max(0, min(limit, value))
    }
}

/// Was macOS über einen angeschlossenen Bildschirm weiß und m1ddc nicht verrät.
nonisolated struct DisplayPlace: Sendable, Equatable {
    let isBuiltin: Bool
    /// Linke Kante in der Bildschirmanordnung von macOS.
    let x: Double

    static func online() -> [String: Self] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [:] }
        return ids.prefix(Int(count)).reduce(into: [:]) { result, id in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return }
            result[CFUUIDCreateString(nil, uuid) as String] = Self(isBuiltin: CGDisplayIsBuiltin(id) != 0,
                                                                   x: CGDisplayBounds(id).minX)
        }
    }
}

nonisolated enum DDCError: LocalizedError {
    case unavailable, timeout, invalid, rejected, restore
    var errorDescription: String? {
        switch self {
        case .unavailable: "m1ddc fehlt. Bitte mit Homebrew installieren."
        case .timeout: "Zeitüberschreitung am Monitor."
        case .invalid: "Keine gültige DDC-Antwort. Kabel und DDC/CI prüfen."
        case .restore: "Farbkurve prüfen. Wiederherstellung fehlgeschlagen."
        case .rejected: "Monitor hat den Wert nicht übernommen. Bildmodus prüfen."
        }
    }
}

/// Eine Warteschlange für beide Ausgänge am Dock. Kein Shell-Aufruf und keine Displaynummern.
nonisolated enum MonitorDDC {
    private static let bus = DispatchQueue(label: "WingDeck.DDC", qos: .userInitiated)

    static func run(_ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            bus.async { continuation.resume(with: Result { try execute(arguments) }) }
        }
    }

    /// Wartet blockierend. Nur fürs Beenden der App gedacht.
    static func runNow(_ arguments: [String]) throws -> String {
        try bus.sync { try execute(arguments) }
    }

    private static func execute(_ arguments: [String]) throws -> String {
        let process = Process()
        guard let path = ["/opt/homebrew/bin/m1ddc", "/usr/local/bin/m1ddc"].first(where: {
            FileManager.default.isExecutableFile(atPath: $0)
        }) else { throw DDCError.unavailable }
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["--read-wait", "100"] + arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        try process.run()
        guard done.wait(timeout: .now() + 3) == .success else {
            if process.isRunning { process.terminate() }
            throw DDCError.timeout
        }
        guard process.terminationStatus == 0 else { throw DDCError.invalid }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
