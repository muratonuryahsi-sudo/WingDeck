//
//  LocalModel.swift
//  WingDeck
//
//  Lokales Modell: Statusdateien des Befehls `yerel` und Erreichbarkeit des Modellservers.
//  Die Serveradresse steht nur in der lokalen Datei `sunucu.json`, nie im Repository.
//

import Foundation

/// Ein Lauf von `yerel` (`<id>.json`). Enthält nie den übergebenen Text oder die Antwort.
nonisolated struct LocalModelRun: Decodable, Equatable, Sendable {
    enum Status: String, Decodable, Sendable {
        case queued = "wartet"
        case running = "laeuft"
        case done = "fertig"
        case failed = "fehler"
    }

    let id: String
    let pid: Int32
    let status: Status
    let model: String?
    let cwd: String?
    let task: String
    let part: Int?
    let parts: Int?
    let isMerging: Bool?
    let tokens: Int
    let tokensPerSecond: Double?
    /// Agent, der den Auftrag gestartet hat (`claude`, `codex`, `agy`, `copilot`), und seine Sitzung.
    let starter: String?
    let starterSession: String?
    private let started: Double
    private let runningSince: Double?
    private let updated: Double

    enum CodingKeys: String, CodingKey {
        case id, pid, status, cwd
        case model = "modell", task = "aufgabe", part = "teil", parts = "teile", isMerging = "zusammenfuehren"
        case tokens = "token", tokensPerSecond = "tokenProSekunde", starter, starterSession = "sitzung"
        case started = "gestartet", runningSince = "laeuftSeit", updated = "aktualisiert"
    }

    var startedAt: Date { Date(timeIntervalSince1970: started) }
    var runningSinceAt: Date? { runningSince.map(Date.init(timeIntervalSince1970:)) }
    var updatedAt: Date { Date(timeIntervalSince1970: updated) }

    static func parse(_ data: Data) -> LocalModelRun? {
        try? JSONDecoder().decode(LocalModelRun.self, from: data)
    }
}

/// Ordner, in den `yerel` schreibt.
nonisolated enum LocalModelFolder {
    static let serverFile = "sunucu.json"

    static var url: URL {
        URL.applicationSupportDirectory.appending(path: "WingDeck/yerel", directoryHint: .isDirectory)
    }

    /// Alle lesbaren Läufe der letzten 24 Stunden.
    static func runs(in directory: URL = url, now: Date) -> [LocalModelRun] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" && $0.lastPathComponent != serverFile }
            .compactMap { (try? Data(contentsOf: $0)).flatMap(LocalModelRun.parse) }
            .filter { now.timeIntervalSince($0.updatedAt) <= ReaderLimits.maxFileAge }
    }
}

/// Anzeigename und Logo der lokalen Modelle.
nonisolated enum LocalModelName {
    static func display(_ raw: String) -> String {
        // Der Server meldet nur „bonsai“, ohne Größe.
        if raw == "bonsai" { return "Bonsai 27B" }
        return raw.split(whereSeparator: { "-:/".contains($0) }).map { token in
            // „9b“ ist die Modellgröße.
            token.first?.isNumber == true ? token.uppercased() : token.prefix(1).uppercased() + token.dropFirst()
        }.joined(separator: " ")
    }

    /// Dateiname in `agent-icons`; nil bei Modellen ohne hinterlegtes Logo.
    static func emblem(_ raw: String?) -> String? {
        ["bonsai", "ornith"].first { raw?.hasPrefix($0) == true }
    }

    static func speed(_ value: Double) -> String {
        "\(Int(value.rounded())) Token/s"
    }

    static func tokens(_ count: Int) -> String {
        "\(count.formatted(.number.locale(Locale(identifier: "de_DE")))) Token"
    }
}

/// Zustand von Bonsai für „KI-Limits“: kein Kontingent, deshalb keine Prozentangabe.
nonisolated struct LocalModelStatus: Equatable, Sendable {
    enum Availability: CaseIterable, Sendable {
        case ready, loading, off

        /// 200 = bereit, 503 = Modell wird geladen, alles andere (auch keine Verbindung) = aus.
        init(httpStatus: Int?) {
            switch httpStatus {
            case 200: self = .ready
            case 503: self = .loading
            default: self = .off
            }
        }

        var label: String {
            switch self {
            case .ready: "bereit"
            case .loading: "lädt"
            case .off: "aus"
            }
        }
    }

    let availability: Availability
    let tokensPerSecond: Double?
    let tokensToday: Int

    var speedText: String? {
        tokensPerSecond.map { (availability == .ready ? "" : "zuletzt ") + LocalModelName.speed($0) }
    }

    var todayText: String { "Heute \(LocalModelName.tokens(tokensToday))" }

    static func tokensToday(in runs: [LocalModelRun], now: Date) -> Int {
        runs.filter { $0.model == "bonsai" && Calendar.current.isDate($0.updatedAt, inSameDayAs: now) }
            .reduce(0) { $0 + $1.tokens }
    }

    private struct Server: Decodable {
        let bonsaiHost: String
        let tokenProSekunde: Double?
    }

    /// Ohne `sunucu.json` wurde `yerel` nie benutzt: dann gibt es keinen Eintrag.
    static func load(directory: URL = LocalModelFolder.url, now: Date = Date(),
                     probe: @Sendable (URL) async -> Int? = probe) async -> [ProviderUsage] {
        guard let data = try? Data(contentsOf: directory.appending(path: LocalModelFolder.serverFile)),
              let server = try? JSONDecoder().decode(Server.self, from: data),
              let host = URL(string: server.bonsaiHost), host.scheme?.hasPrefix("http") == true else { return [] }
        let availability = Availability(httpStatus: await probe(host.appending(path: "health")))
        let status = LocalModelStatus(availability: availability, tokensPerSecond: server.tokenProSekunde,
                                      tokensToday: tokensToday(in: LocalModelFolder.runs(in: directory, now: now), now: now))
        return [ProviderUsage(name: "Bonsai", meters: [], local: status)]
    }

    /// HTTP-Status oder nil. Kurze Zeitgrenze: Bei ausgeschaltetem Rechner antwortet niemand.
    /// Über curl, weil App Transport Security unverschlüsseltes HTTP zum eigenen Server sperrt und
    /// eine Ausnahme für die ganze App gelten oder die Adresse im Repository nennen müsste.
    static func probe(_ url: URL) async -> Int? {
        let output = try? await CommandLine.run("curl", [
            "--silent", "--max-time", "2", "--noproxy", "*", "--output", "/dev/null",
            "--write-out", "%{http_code}", "--url", url.absoluteString,
        ], timeout: 4)
        return output.flatMap { Int(String(decoding: $0, as: UTF8.self)) }
    }
}
