//
//  PlugStore.swift
//  WingDeck
//
//  Strom-Seite: startet den Hintergrund-Helfer, liest dessen Messwerte und schaltet Steckdosen.
//

import Foundation
import Observation

@Observable
final class PlugStore {
    private(set) var snapshot: PlugSnapshot?
    private(set) var error: String?
    /// Steckdosen, deren Schaltbefehl gerade läuft.
    private(set) var pending: Set<String> = []

    var pricePerKWh: Double {
        didSet { UserDefaults.standard.set(pricePerKWh, forKey: Self.priceKey) }
    }

    static let priceKey = "plugPricePerKWh"
    static let defaultPrice = 0.35

    nonisolated static var supportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/WingDeck")
    }
    nonisolated static var liveFile: URL { supportDirectory.appending(path: "plugs-live.json") }
    nonisolated static var logFile: URL { supportDirectory.appending(path: "plugs.log") }
    nonisolated static var helper: URL { supportDirectory.appending(path: "bin/wingdeck-plugs.py") }
    nonisolated static var python: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".tuya-local/venv/bin/python")
    }
    nonisolated static var keys: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".tuya-local/devices.json")
    }

    var isConfigured: Bool {
        [Self.python, Self.helper, Self.keys].allSatisfy { FileManager.default.fileExists(atPath: $0.path) }
    }

    @ObservationIgnored private var daemon: Process?
    @ObservationIgnored private var lastDaemonStart = Date.distantPast
    @ObservationIgnored private var timer: Timer?

    init() {
        let stored = UserDefaults.standard.double(forKey: Self.priceKey)
        pricePerKWh = stored > 0 ? stored : Self.defaultPrice
    }

    func start() {
        guard timer == nil else { return }
        reload()
        ensureDaemon()
        // Der Timer läuft auf dem Haupt-RunLoop, also bereits auf dem MainActor.
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reload()
                self?.ensureDaemon()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        daemon?.terminate()
        daemon = nil
    }

    func reload() {
        guard let data = try? Data(contentsOf: Self.liveFile) else { return }
        do {
            let fresh = try PlugSnapshot.decode(data)
            // Während ein Schaltbefehl läuft, den vorweggenommenen Zustand behalten.
            var merged = fresh
            if let old = snapshot {
                for index in merged.plugs.indices where pending.contains(merged.plugs[index].id) {
                    merged.plugs[index].on = old.plugs.first { $0.id == merged.plugs[index].id }?.on
                }
            }
            if merged != snapshot { snapshot = merged }
        } catch {
            // Halb geschriebene Datei: beim nächsten Durchlauf erneut lesen.
        }
    }

    /// Startet den Helfer, falls er nicht läuft (höchstens alle 30 s ein neuer Versuch).
    private func ensureDaemon() {
        if daemon?.isRunning == true { return }
        guard Date().timeIntervalSince(lastDaemonStart) > 30 else { return }
        lastDaemonStart = Date()
        guard isConfigured else {
            error = "Helfer nicht eingerichtet (Python-Umgebung, Skript oder Schlüssel fehlen)."
            return
        }
        let process = Process()
        process.executableURL = Self.python
        process.arguments = [Self.helper.path, "daemon"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = Self.appendingLogHandle() ?? FileHandle.nullDevice
        do {
            try process.run()
            daemon = process
            error = nil
        } catch {
            self.error = "Helfer startet nicht: \(error.localizedDescription)"
        }
    }

    private static func appendingLogHandle() -> FileHandle? {
        let path = logFile.path
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        let handle = FileHandle(forWritingAtPath: path)
        handle?.seekToEndOfFile()
        return handle
    }

    /// Schaltet eine Steckdose; der Zustand springt sofort um und wird vom Helfer bestätigt.
    func setPower(_ plug: PlugReading, on: Bool) async {
        guard !pending.contains(plug.id) else { return }
        pending.insert(plug.id)
        defer { pending.remove(plug.id) }
        let previous = plug.on
        updateState(of: plug.id, to: on)
        do {
            _ = try await Self.run(Self.python, arguments: [Self.helper.path, "set", plug.id, on ? "on" : "off"])
            error = nil
        } catch {
            updateState(of: plug.id, to: previous)
            self.error = "\(plug.name.trimmingCharacters(in: .whitespaces)): \(error.localizedDescription)"
        }
    }

    private func updateState(of id: String, to on: Bool?) {
        guard var current = snapshot, let index = current.plugs.firstIndex(where: { $0.id == id }) else { return }
        current.plugs[index].on = on
        snapshot = current
    }

    struct CommandError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Führt ein Kommando aus und liefert stdout; Fehlertext aus stderr, Abbruch nach 20 s.
    nonisolated static func run(_ executable: URL, arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let output = Pipe(), errors = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = output
            process.standardError = errors
            process.terminationHandler = { process in
                let out = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let err = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                if process.terminationStatus == 0 {
                    continuation.resume(returning: out)
                } else {
                    let message = err.split(separator: "\n").last.map(String.init) ?? "Fehler \(process.terminationStatus)"
                    continuation.resume(throwing: CommandError(message: message))
                }
            }
            do {
                try process.run()
                DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
                    if process.isRunning { process.terminate() }
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
