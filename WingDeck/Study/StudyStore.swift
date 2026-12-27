//
//  StudyStore.swift
//  WingDeck
//
//  Holt Lernplan und Fortschritt vom eigenen Lernserver und reicht abgehakte Tage nach.
//  Die Serveradresse steht nur in den Einstellungen, nie im Repository.
//

import Foundation
import Observation

nonisolated enum StudyServer {
    static let addressKey = "studyServerAddress"

    /// Vervollständigt die eingegebene Adresse. nil, wenn daraus keine Webadresse wird.
    static func base(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while text.hasSuffix("/") { text.removeLast() }
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if !text.contains("://") { text = "http://" + text }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme), url.host()?.isEmpty == false else { return nil }
        return url
    }
}

nonisolated protocol StudyTransport: Sendable {
    func get(_ url: URL) async throws -> Data
    func post(_ body: Data, to url: URL) async throws
}

/// Über curl aus demselben Grund wie bei `LocalModelStatus.probe`: App Transport Security sperrt HTTP im eigenen Netz.
nonisolated struct CurlStudyTransport: StudyTransport {
    private static let common = ["--silent", "--fail", "--max-time", "4", "--noproxy", "*", "--proto", "=http,https"]

    func get(_ url: URL) async throws -> Data {
        try await CommandLine.run("curl", Self.common + ["--url", url.absoluteString], timeout: 6)
    }

    func post(_ body: Data, to url: URL) async throws {
        _ = try await CommandLine.run("curl", Self.common + [
            "--header", "Content-Type: application/json", "--data-raw", String(decoding: body, as: UTF8.self),
            "--url", url.absoluteString,
        ], timeout: 6)
    }
}

@Observable
final class StudyStore {
    private struct Snapshot: Codable {
        var courses: [StudyCourse] = []
        var plan: [StudyDay] = []
        var entries: [StudyEntry] = []
        var server: String?
        /// Stände anderer Server, damit beim Wechsel nichts Ungesendetes verloren geht.
        var parked: [String: [StudyEntry]]?
    }

    private(set) var courses: [StudyCourse] = []
    private(set) var plan: [StudyDay] = []
    private(set) var entries: [StudyEntry] = []
    /// Server zuletzt nicht erreichbar. Kein Fehler: angezeigt wird der letzte Stand.
    private(set) var isOffline = false
    private(set) var isRefreshing = false
    private(set) var isDemoMode = false
    private(set) var demoNow: Date?

    var address: String {
        didSet {
            guard !isDemoMode, address != oldValue else { return }
            defaults.set(address, forKey: StudyServer.addressKey)
        }
    }

    var baseURL: URL? { StudyServer.base(address) }
    var isConfigured: Bool { isDemoMode || baseURL != nil }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let cache: URL
    @ObservationIgnored private let transport: any StudyTransport
    @ObservationIgnored private var timer: Timer?
    /// Server, zu dem der geladene Stand gehört. Ein anderer Server bekommt ihn nicht.
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private var parked: [String: [StudyEntry]] = [:]

    init(defaults: UserDefaults = .standard,
         cache: URL = URL.applicationSupportDirectory.appending(path: "WingDeck/studium.json"),
         transport: any StudyTransport = CurlStudyTransport()) {
        self.defaults = defaults
        self.cache = cache
        self.transport = transport
        address = defaults.string(forKey: StudyServer.addressKey) ?? ""
        if !DemoMode.isEnabled(), let data = try? Data(contentsOf: cache),
           let saved = try? JSONDecoder().decode(Snapshot.self, from: data) {
            courses = saved.courses
            plan = saved.plan
            entries = saved.entries
            owner = saved.server
            parked = saved.parked ?? [:]
        }
    }

    func referenceDate() -> Date { demoNow ?? Date() }

    func applyDemo(courses: [StudyCourse], plan: [StudyDay], entries: [StudyEntry], now: Date) {
        stop()
        isDemoMode = true
        isOffline = false
        demoNow = now
        address = "lernserver.example"
        self.courses = courses
        self.plan = plan
        self.entries = entries
    }

    func start() {
        guard !isDemoMode, timer == nil else { return }
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() async {
        guard !isDemoMode, !isRefreshing, let base = baseURL else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let progress = base.appending(path: "api/stand")
        do {
            let decoder = JSONDecoder()
            let server = try decoder.decode([StudyEntry].self, from: await transport.get(progress))
            let newCourses = try decoder.decode([StudyCourse].self, from: await transport.get(base.appending(path: "themen.json")))
            let newPlan = try decoder.decode([StudyDay].self, from: await transport.get(base.appending(path: "plan.json")))
            // Wurde die Adresse währenddessen geändert, gehört die Antwort zum falschen Server.
            guard base == baseURL else { return }
            claim(base)
            let merged = StudyMath.merge(entries, server)
            if merged != entries { entries = merged }
            if newCourses != courses { courses = newCourses }
            if newPlan != plan { plan = newPlan }
            save()
            // In kleinen Paketen, damit die Befehlszeile kurz bleibt.
            let missing = StudyMath.missing(from: server, in: entries)
            for start in stride(from: 0, to: missing.count, by: 200) {
                try await transport.post(JSONEncoder().encode(Array(missing[start..<min(start + 200, missing.count)])), to: progress)
                guard base == baseURL else { return }
            }
            isOffline = false
        } catch {
            guard base == baseURL else { return }
            isOffline = true
        }
    }

    func setDone(_ tag: String, _ done: Bool) async {
        if !isDemoMode, let baseURL { claim(baseURL) }
        let entry = StudyEntry(t: Int64(Date().timeIntervalSince1970 * 1000), a: "tag/\(tag)", r: done ? 1 : 0)
        entries = StudyMath.merge(entries, [entry])
        guard !isDemoMode else { return }
        save()
        await refresh()
    }

    /// Ordnet den Stand diesem Server zu. Der Stand eines anderen wird beiseitegelegt.
    private func claim(_ base: URL) {
        let name = base.absoluteString
        if let owner, owner != name {
            parked[owner] = entries
            entries = parked.removeValue(forKey: name) ?? []
        }
        owner = name
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(Snapshot(courses: courses, plan: plan, entries: entries, server: owner, parked: parked)) else { return }
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: cache, options: .atomic)
    }
}
