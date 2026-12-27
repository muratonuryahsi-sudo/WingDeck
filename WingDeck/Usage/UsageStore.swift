//
//  UsageStore.swift
//  WingDeck
//
//  Lädt die Limits aller AI-Tools: lokale Dateien oft, Kommandozeilen-Abfragen seltener.
//

import Foundation
import Observation

@Observable
final class UsageStore {
    /// Ein Eintrag pro Quelle; Fehler stehen neben dem letzten gültigen Stand.
    nonisolated struct Source: Identifiable, Sendable {
        let id: String
        var usages: [ProviderUsage] = []
        var error: String?
        var fetchedAt: Date?
    }

    private(set) var sources: [Source] = [
        Source(id: "Claude"), Source(id: "Codex"), Source(id: "Copilot"), Source(id: "Antigravity"),
        Source(id: "Bonsai"),
    ]
    private(set) var isRefreshing = false
    private(set) var isDemoMode = false

    nonisolated static var claudeFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/WingDeck/claude-usage.json")
    }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastSlowRefresh = Date.distantPast
    /// Letzte erfolgreiche CLI-Abfrage bei Claude und deren Fehler.
    @ObservationIgnored private var claudePolled: ProviderUsage?
    @ObservationIgnored private var claudePollError: Error?
    @ObservationIgnored private var claudeFailures = 0
    @ObservationIgnored private var nextClaudePoll = Date.distantPast
    /// gh und agy fragen Server ab: höchstens alle 5 Minuten.
    private static let slowInterval: TimeInterval = 300

    /// Bonsai erscheint erst, wenn `yerel` auf diesem Mac schon benutzt wurde.
    var visibleSources: [Source] {
        sources.filter { $0.id != "Bonsai" || !$0.usages.isEmpty }
    }

    func applyDemo(sources: [Source]) {
        timer?.invalidate()
        timer = nil
        isDemoMode = true
        self.sources = sources
    }

    func start() {
        guard !isDemoMode, timer == nil else { return }
        Task { await refresh(force: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh(force: false) }
        }
    }

    func refresh(force: Bool) async {
        guard !isDemoMode, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        async let claude = Self.capture { try await Self.loadClaude() }
        async let codex = Self.capture { try await Self.loadCodex() }
        // Wartet höchstens rund 2 Sekunden; ein ausgeschalteter Laptop ist kein Fehler.
        update("Bonsai", with: .success(await LocalModelStatus.load()))
        let slow = force || Date().timeIntervalSince(lastSlowRefresh) >= Self.slowInterval
        if slow {
            lastSlowRefresh = Date()
            async let copilot = Self.capture { try await Self.loadCopilot() }
            async let antigravity = Self.capture { try await Self.loadAntigravity() }
            let poll = force || Date() >= nextClaudePoll
            async let claudePoll = poll ? Self.capture { try await Self.pollClaude() } : nil
            update("Copilot", with: await copilot)
            update("Antigravity", with: await antigravity)
            switch await claudePoll {
            case nil: break
            case .success(let usages):
                claudeFailures = 0
                nextClaudePoll = .distantPast
                claudePolled = usages.first
                claudePollError = nil
            case .failure(let error):
                claudeFailures = min(claudeFailures + 1, 4)
                let delay = min(Self.slowInterval * pow(2.0, Double(claudeFailures - 1)), 1800)
                nextClaudePoll = lastSlowRefresh.addingTimeInterval(delay)
                claudePollError = error
            }
        }
        update("Claude", with: Self.newestClaude(bridge: await claude, polled: claudePolled, pollError: claudePollError))
        // Sind die angezeigten Werte veraltet, den Grund der fehlgeschlagenen CLI-Abfrage zeigen statt ihn zu schlucken.
        if let pollError = claudePollError,
           let index = sources.firstIndex(where: { $0.id == "Claude" }),
           UsageFreshness.staleAge(updatedAt: sources[index].usages.first?.updatedAt, now: Date()) != nil {
            let message = (pollError as? UsageError)?.message ?? pollError.localizedDescription
            sources[index].error = "Claude: \(message)"
        }
        update("Codex", with: await codex)
    }

    private func update(_ id: String, with result: Result<[ProviderUsage], Error>) {
        guard let index = sources.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case .success(let usages):
            sources[index].usages = usages
            sources[index].error = nil
            sources[index].fetchedAt = Date()
        case .failure(let error):
            sources[index].error = error.localizedDescription
        }
    }

    private nonisolated static func capture(_ work: @Sendable () async throws -> [ProviderUsage]) async -> Result<[ProviderUsage], Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    /// Claude hat zwei Quellen: Bridge-Datei (nur bei Claude Code im Terminal) und CLI-Abfrage.
    /// Angezeigt wird die frischere; ein Fehler nur, wenn keine Quelle Werte hat.
    private static func newestClaude(bridge: Result<[ProviderUsage], Error>, polled: ProviderUsage?,
                                     pollError: Error?) -> Result<[ProviderUsage], Error> {
        let fromBridge = (try? bridge.get())?.first
        let candidates = [fromBridge, polled].compactMap { $0 }
        if let newest = candidates.max(by: { ($0.updatedAt ?? .distantPast) < ($1.updatedAt ?? .distantPast) }) {
            return .success([newest])
        }
        if let pollError { return .failure(pollError) }
        return bridge
    }

    // MARK: - Quellen

    /// Anmeldung und Tokenwechsel bleiben vollständig bei Claude Code.
    private nonisolated static func pollClaude() async throws -> [ProviderUsage] {
        let start = Date()
        let output = try await CommandLine.run("claude", [
            "-p", "/usage", "--output-format", "json", "--tools", "",
            "--strict-mcp-config", "--setting-sources", "", "--no-session-persistence"
        ], timeout: 20)
        return [try ClaudeUsage.parseCLI(output, at: start)]
    }

    private nonisolated static func loadClaude() async throws -> [ProviderUsage] {
        guard let data = try? Data(contentsOf: claudeFile) else {
            throw UsageError(message: "Noch keine Daten: Statusline-Bridge einrichten (scripts/claude-statusline-bridge.sh)")
        }
        return [try ClaudeUsage.parse(data)]
    }

    private nonisolated static func loadCodex() async throws -> [ProviderUsage] {
        let sessions = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")
        // Neueste Sitzungen zuerst; ältere nur, falls die neueste noch keine Limits enthält.
        for file in try newestFiles(in: sessions, extension: "jsonl", limit: 5) {
            if let data = try? Data(contentsOf: file), let usage = CodexUsage.parse(log: data) {
                return [usage]
            }
        }
        throw UsageError(message: "Keine Codex-Sitzung mit Limits gefunden")
    }

    private nonisolated static func loadCopilot() async throws -> [ProviderUsage] {
        let output = try await CommandLine.run("gh", ["api", "/copilot_internal/user"])
        return [try CopilotUsage.parse(output)]
    }

    private nonisolated static func loadAntigravity() async throws -> [ProviderUsage] {
        let output = try await CommandLine.run("agy", ["usage", "--json"])
        return try AntigravityUsage.parse(output)
    }

    /// Neueste Dateien in einem Verzeichnisbaum nach Änderungsdatum.
    private nonisolated static func newestFiles(in directory: URL, extension ext: String, limit: Int) throws -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: keys) else {
            throw UsageError(message: "Codex-Ordner fehlt: \(directory.path)")
        }
        var files: [(URL, Date)] = []
        for case let url as URL in enumerator where url.pathExtension == ext {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true { files.append((url, values?.contentModificationDate ?? .distantPast)) }
        }
        return files.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }
}

/// Startet Kommandozeilen-Tools. GUI-Apps erben keinen Shell-PATH, deshalb feste Suchpfade.
nonisolated enum CommandLine {
    private static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]

    /// Desktop installiert die CLI in einem versions- und buildabhängigen Unterordner.
    static func claudePath(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let files = FileManager.default
        let root = home.appending(path: "Library/Application Support/Claude/claude-code")
        let versions = (try? files.contentsOfDirectory(atPath: root.path)) ?? []
        for version in versions.sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
            let folder = root.appending(path: version)
            for build in (try? files.contentsOfDirectory(atPath: folder.path))?.sorted() ?? [] {
                let path = folder.appending(path: "\(build)/claude.app/Contents/MacOS/claude").path
                if files.isExecutableFile(atPath: path) { return path }
            }
        }
        let local = home.appending(path: ".local/bin/claude").path
        return files.isExecutableFile(atPath: local) ? local : nil
    }

    static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval = 30) async throws -> Data {
        let preferred = tool == "claude" ? claudePath() : nil
        guard let path = preferred ?? searchPaths.map({ "\($0)/\(tool)" }).first(where: FileManager.default.isExecutableFile) else {
            throw UsageError(message: "\(tool) nicht gefunden")
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                var environment = ProcessInfo.processInfo.environment
                environment["PATH"] = (searchPaths + ["/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
                process.environment = environment
                let output = Pipe(), errors = Pipe()
                process.standardOutput = output
                process.standardError = errors
                if tool == "claude" {
                    process.currentDirectoryURL = URL(fileURLWithPath: "/")
                    process.standardInput = FileHandle.nullDevice
                    process.standardError = FileHandle.nullDevice
                }
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }
                if tool == "claude" {
                    continuation.resume(with: Result {
                        try readClaude(process, output: output.fileHandleForReading, timeout: timeout)
                    })
                    return
                }
                let killer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let data = output.fileHandleForReading.readDataToEndOfFile()
                let errorData = errors.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                killer.cancel()
                if process.terminationStatus == 0 {
                    continuation.resume(returning: data)
                } else {
                    let message = String(decoding: errorData, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: UsageError(
                        message: "\(tool) Fehler \(process.terminationStatus): \(message.prefix(160))"))
                }
            }
        }
    }

    /// Auch ein geerbtes, offenes Schreibende darf die nächste Aktualisierung nicht blockieren.
    static func readClaude(_ process: Process, output: FileHandle, timeout: TimeInterval) throws -> Data {
        let deadline = DispatchTime.now() + timeout
        var descriptor = pollfd(fd: output.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        defer { try? output.close() }
        while DispatchTime.now() < deadline {
            let ready = poll(&descriptor, 1, 100)
            if ready == 0 {
                if !process.isRunning { break }
                continue
            }
            if ready < 0 && errno == EINTR { continue }
            let count = ready < 0 ? -1 : read(descriptor.fd, &buffer, buffer.count)
            if count < 0 {
                if process.isRunning { process.terminate() }
                throw UsageError(message: "Claude: CLI-Ausgabe nicht lesbar")
            }
            if count == 0 {
                if !process.isRunning { break }
                Thread.sleep(forTimeInterval: 0.02)
            } else {
                data.append(contentsOf: buffer.prefix(count))
            }
        }
        if process.isRunning {
            let pid = process.processIdentifier
            if pid > 0 { kill(getpgid(pid) == pid ? -pid : pid, SIGKILL) }
            throw UsageError(message: "Claude: Zeitüberschreitung bei /usage")
        }
        guard process.terminationStatus == 0 else {
            throw UsageError(message: "Claude: /usage fehlgeschlagen (Exit \(process.terminationStatus)). Anmeldung in Claude Code prüfen.")
        }
        return data
    }
}
