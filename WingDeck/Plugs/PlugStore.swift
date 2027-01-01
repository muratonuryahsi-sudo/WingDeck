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
    private(set) var isDemoMode = false

    var pricePerKWh: Double {
        didSet {
            if !isDemoMode {
                UserDefaults.standard.set(pricePerKWh, forKey: Self.priceKey)
            }
        }
    }

    static let priceKey = "plugPricePerKWh"
    static let defaultPrice = 0.35

    nonisolated static var supportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/WingDeck")
    }
    nonisolated static var liveFile: URL { supportDirectory.appending(path: "plugs-live.json") }
    /// Lokale Lastprofile je Steckdose (z. B. „Desktop“/„Spielen“), nie im Repository.
    nonisolated static var profilesFile: URL { supportDirectory.appending(path: "plug-profiles.json") }
    /// Eigene Steckdosennamen, ebenfalls nur lokal (enthält Geräte-IDs).
    nonisolated static var namesFile: URL { supportDirectory.appending(path: "plug-names.json") }
    nonisolated static var logFile: URL { supportDirectory.appending(path: "plugs.log") }
    nonisolated static var helper: URL { supportDirectory.appending(path: "bin/wingdeck-plugs.py") }
    nonisolated static var python: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".tuya-local/venv/bin/python")
    }
    nonisolated static var keys: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".tuya-local/devices.json")
    }

    var isConfigured: Bool { isDemoMode || helperProcess.isConfigured }

    @ObservationIgnored private let helperProcess = HelperProcess(python: PlugStore.python, script: PlugStore.helper,
                                                                  logFile: PlugStore.logFile, requiredFiles: [PlugStore.keys])
    @ObservationIgnored private var timer: Timer?

    /// Lastprofile je Steckdosenname, aus `plug-profiles.json`.
    private(set) var profiles: [String: PlugLoadProfile] = PlugLoadProfile.load(from: PlugStore.profilesFile)

    /// Eigene Namen je Geräte-ID.
    private(set) var names: [String: String] = PlugNames.load(from: PlugStore.namesFile)

    init() {
        let stored = UserDefaults.standard.double(forKey: Self.priceKey)
        pricePerKWh = stored > 0 ? stored : Self.defaultPrice
    }

    func applyDemo(snapshot: PlugSnapshot, pricePerKWh: Double = PlugStore.defaultPrice) {
        stop()
        isDemoMode = true
        names = [:]
        self.pricePerKWh = pricePerKWh
        self.snapshot = snapshot
        self.error = nil
    }

    func start() {
        guard !isDemoMode, timer == nil else { return }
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
        helperProcess.stop()
    }

    func reload() {
        guard let data = try? Data(contentsOf: Self.liveFile) else { return }
        do {
            let fresh = try PlugSnapshot.decode(data)
            // Während ein Schaltbefehl läuft, den vorweggenommenen Zustand behalten.
            var merged = fresh
            for index in merged.plugs.indices {
                merged.plugs[index].customName = names[merged.plugs[index].id]
            }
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

    /// Benennt eine Steckdose um; ein leerer Name stellt den aus Smart Life wieder her.
    func rename(_ id: String, to name: String) {
        var updated = names
        updated[id] = PlugNames.cleaned(name)
        if !isDemoMode {
            do {
                try PlugNames.save(updated, to: Self.namesFile)
                self.error = nil
            } catch {
                self.error = "Name nicht gespeichert: \(error.localizedDescription)"
                return
            }
        }
        names = updated
        if var current = snapshot, let index = current.plugs.firstIndex(where: { $0.id == id }) {
            current.plugs[index].customName = updated[id]
            snapshot = current
        }
    }

    /// Startet den Helfer, falls er nicht läuft (höchstens alle 30 s ein neuer Versuch).
    private func ensureDaemon() {
        switch helperProcess.ensureRunning() {
        case .notConfigured:
            error = "Helfer nicht eingerichtet (Python-Umgebung, Skript oder Schlüssel fehlen)."
        case .failed(let message):
            error = "Helfer startet nicht: \(message)"
        case .started:
            error = nil
        case .running, .waiting:
            break
        }
    }

    /// Schaltet eine Steckdose; der Zustand springt sofort um und wird vom Helfer bestätigt.
    func setPower(_ plug: PlugReading, on: Bool) async {
        guard !pending.contains(plug.id) else { return }
        if isDemoMode {
            updateState(of: plug.id, to: on)
            return
        }
        pending.insert(plug.id)
        defer { pending.remove(plug.id) }
        let previous = plug.on
        updateState(of: plug.id, to: on)
        do {
            _ = try await helperProcess.run(["set", plug.id, on ? "on" : "off"])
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
}
