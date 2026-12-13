//
//  RobotStore.swift
//  WingDeck
//
//  Roborock-Seite: startet den Helfer, liest dessen Status und schickt Befehle.
//

import Foundation
import Observation

@Observable
final class RobotStore {
    private(set) var snapshot: RobotSnapshot?
    private(set) var error: String?
    /// Befehl, der gerade läuft.
    private(set) var pending: RobotCommand?
    /// Gemeinsamer Reinigungsplan für Raum-Chips im Widget und das Detailblatt.
    var plan = RobotCleanPlan()
    private(set) var hasInitializedPlan = false
    private(set) var isDemoMode = false

    nonisolated static var supportDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/WingDeck")
    }
    nonisolated static var liveFile: URL { supportDirectory.appending(path: "roborock-live.json") }
    nonisolated static var logFile: URL { supportDirectory.appending(path: "roborock.log") }
    nonisolated static var helper: URL { supportDirectory.appending(path: "bin/wingdeck-roborock.py") }
    nonisolated static var python: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".roborock-local/venv/bin/python")
    }
    /// Anmeldung aus `roborock login` (E-Mail-Code), nur lokal.
    nonisolated static var login: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".roborock")
    }

    var isConfigured: Bool { isDemoMode || helperProcess.isConfigured }

    @ObservationIgnored private let helperProcess = HelperProcess(python: RobotStore.python, script: RobotStore.helper,
                                                                  logFile: RobotStore.logFile, requiredFiles: [RobotStore.login])
    @ObservationIgnored private var timer: Timer?

    func applyDemo(snapshot: RobotSnapshot) {
        stop()
        isDemoMode = true
        error = nil
        hasInitializedPlan = false
        applySnapshot(snapshot)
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
        guard let data = try? Data(contentsOf: Self.liveFile),
              let fresh = try? RobotSnapshot.decode(data) else { return }
        applySnapshot(fresh)
    }

    func applySnapshot(_ fresh: RobotSnapshot) {
        if fresh != snapshot { snapshot = fresh }
        if !hasInitializedPlan, fresh.options != nil {
            plan = RobotCleanPlan.from(fresh.status, options: fresh.options)
            hasInitializedPlan = true
        }
    }

    func toggleRoom(_ roomID: Int) {
        if plan.rooms.contains(roomID) {
            plan.rooms.remove(roomID)
        } else {
            plan.rooms.insert(roomID)
        }
    }

    func describePlan() -> String {
        RobotCleanPlan.describe(plan, rooms: snapshot?.rooms ?? [])
    }

    private func ensureDaemon() {
        switch helperProcess.ensureRunning() {
        case .notConfigured:
            error = "Roborock nicht eingerichtet (Python-Umgebung, Skript oder Anmeldung fehlen)."
        case .failed(let message):
            error = "Helfer startet nicht: \(message)"
        case .started:
            error = nil
        case .running, .waiting:
            break
        }
    }

    /// Setzt Modus und Stärken und startet die Reinigung (gewählte Räume oder alles).
    func clean(_ plan: RobotCleanPlan) async {
        guard !isDemoMode, pending == nil else { return }
        pending = .start
        defer { pending = nil }
        do {
            _ = try await helperProcess.run(plan.arguments, timeout: 60)
            error = nil
        } catch {
            self.error = "Starten: \(error.localizedDescription)"
        }
    }

    func send(_ command: RobotCommand) async {
        guard !isDemoMode, pending == nil else { return }
        pending = command
        defer { pending = nil }
        do {
            _ = try await helperProcess.run(["cmd", command.rawValue], timeout: 45)
            error = nil
        } catch {
            self.error = "\(command.title): \(error.localizedDescription)"
        }
    }
}
