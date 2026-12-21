//
//  DeckConfigStore.swift
//  WingDeck
//

import Foundation
import Observation

/// Lädt deck.json, legt beim ersten Start die Standardbelegung an und lädt bei Änderungen neu.
@Observable
final class DeckConfigStore {
    private(set) var config: DeckConfig = .default
    /// Fehlermeldung des letzten Ladeversuchs; die zuletzt gültige Config bleibt aktiv.
    private(set) var error: String?
    private(set) var isDemoMode = false

    let fileURL: URL

    @ObservationIgnored private var directoryWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var fileWatcher: DispatchSourceFileSystemObject?

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("WingDeck", isDirectory: true)
            .appendingPathComponent("deck.json")
    }

    init(fileURL: URL = DeckConfigStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    func applyDemo(config: DeckConfig) {
        isDemoMode = true
        self.config = config
        self.error = nil
    }

    func load() {
        guard !isDemoMode else { return }
        let manager = FileManager.default
        do {
            if !manager.fileExists(atPath: fileURL.path) {
                try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try DeckConfig.encoder.encode(DeckConfig.default).write(to: fileURL, options: .atomic)
            }
            let data = try Data(contentsOf: fileURL)
            config = try JSONDecoder().decode(DeckConfig.self, from: data)
            error = nil
        } catch let decodingError as DecodingError {
            error = "deck.json: \(Self.describe(decodingError))"
        } catch {
            self.error = "deck.json: \(error.localizedDescription)"
        }
    }

    /// Beobachtet Ordner und Datei: Der Ordner meldet atomares Speichern (Datei wird ersetzt),
    /// die Datei meldet Änderungen in place. Nach jedem Ereignis wird die Datei neu beobachtet,
    /// weil sie beim Ersetzen eine neue Identität bekommt.
    func startWatching() {
        guard !isDemoMode, directoryWatcher == nil else { return }
        directoryWatcher = Self.watch(path: fileURL.deletingLastPathComponent().path, events: .write) { [weak self] in
            self?.fileDidChange()
        }
        watchFile()
    }

    private func fileDidChange() {
        load()
        watchFile()
    }

    private func watchFile() {
        fileWatcher?.cancel()
        fileWatcher = Self.watch(path: fileURL.path, events: [.write, .extend, .delete, .rename]) { [weak self] in
            self?.fileDidChange()
        }
    }

    private static func watch(
        path: String,
        events: DispatchSource.FileSystemEvent,
        handler: @escaping @MainActor () -> Void
    ) -> DispatchSourceFileSystemObject? {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: events, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { handler() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .dataCorrupted(let context):
            return "ungültiges JSON (\(context.debugDescription))"
        case .keyNotFound(let key, let context):
            return "Feld \"\(key.stringValue)\" fehlt bei \(path(context))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "falscher Wert bei \(path(context)): \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }

    private static func path(_ context: DecodingError.Context) -> String {
        context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
    }
}

extension DeckConfigStore {
    enum EditError: LocalizedError {
        case changed, unsupported
        var errorDescription: String? {
            switch self {
            case .changed: "Das Deck wurde extern geändert. Bitte neu laden."
            case .unsupported: "Diese Konfiguration enthält unbekannte Felder und bleibt unverändert."
            }
        }
    }

    func save(_ draft: DeckConfig, replacing original: DeckConfig) throws {
        guard !isDemoMode, error == nil, config == original else { throw EditError.changed }
        var coordinationError: NSError?
        var outcome: Result<Void, Error> = .failure(EditError.changed)
        NSFileCoordinator().coordinate(writingItemAt: fileURL, options: .forReplacing, error: &coordinationError) { url in
            outcome = Result { try write(draft, replacing: original, at: url) }
        }
        if let coordinationError { throw coordinationError }
        try outcome.get()
        config = draft
    }

    private func write(_ draft: DeckConfig, replacing original: DeckConfig, at url: URL) throws {
        let current = try Data(contentsOf: url)
        guard try JSONDecoder().decode(DeckConfig.self, from: current) == original else { throw EditError.changed }
        // Unbekannte Erweiterungen beim erneuten Kodieren nicht unbemerkt löschen.
        let encoded = try DeckConfig.encoder.encode(original)
        guard original.version == 1, draft.version == original.version,
              var source = try JSONSerialization.jsonObject(with: current) as? [String: Any],
              var buttons = source["buttons"] as? [[String: Any]] else { throw EditError.unsupported }
        // Codable lässt optionale Felder mit null beim Schreiben aus.
        for i in buttons.indices {
            for key in ["symbol", "color", "group", "icon"] where buttons[i][key] is NSNull {
                buttons[i][key] = nil
            }
            if var action = buttons[i]["action"] as? [String: Any], action["device"] is NSNull {
                action["device"] = nil
                buttons[i]["action"] = action
            }
        }
        source["buttons"] = buttons
        guard (source as NSDictionary).isEqual(try JSONSerialization.jsonObject(with: encoded)) else {
            throw EditError.unsupported
        }
        let data = try DeckConfig.encoder.encode(draft)
        try current.write(to: url.appendingPathExtension("bak"), options: .atomic)
        guard try Data(contentsOf: url) == current else { throw EditError.changed }
        try data.write(to: url, options: .atomic)
    }
}
