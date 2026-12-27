//
//  AgentStore.swift
//  WingDeck
//
//  Beobachtet laufende und kürzlich beendete KI-Agenten-Sitzungen (Claude Code, Codex,
//  Antigravity, Copilot, lokales Modell) alle 3 Sekunden im Hintergrund.
//

import Foundation
import Observation

/// Zentraler Store für den Abschnitt „Agenten“. Dateizugriffe laufen im Hintergrund,
/// Zustandsänderungen landen gebündelt auf dem MainActor.
@Observable
final class AgentStore {
    private(set) var sessions: [AgentSession] = []
    private(set) var isDemoMode = false
    private(set) var lastUpdatedAt: Date?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var demoReferenceDate: Date?

    /// Befüllt den Store mit festen, neutralen Demodaten und beendet laufende Hintergrund-Scans.
    func applyDemo(sessions: [AgentSession], now: Date = Date()) {
        stop()
        isDemoMode = true
        demoReferenceDate = now
        self.sessions = sessions
        self.lastUpdatedAt = now
    }

    /// Startet den zyklischen Hintergrund-Scan (Standard: alle 3 Sekunden).
    func start(interval: Duration = .seconds(3)) {
        guard !isDemoMode, task == nil else { return }

        task = Task { [weak self] in
            while !Task.isCancelled {
                let scanDate = Date()
                let scanned = await Task.detached(priority: .utility) {
                    Self.scanAll(now: scanDate)
                }.value

                guard let self, !Task.isCancelled else { return }
                if self.sessions != scanned {
                    self.sessions = scanned
                }
                self.lastUpdatedAt = scanDate

                try? await Task.sleep(for: interval)
            }
        }
    }

    /// Beendet den laufenden Hintergrund-Scan.
    func stop() {
        task?.cancel()
        task = nil
    }

    /// Führt einmalig einen sofortigen Hintergrund-Scan aus.
    func refreshNow() async {
        guard !isDemoMode else { return }
        let scanDate = Date()
        let scanned = await Task.detached(priority: .utility) {
            Self.scanAll(now: scanDate)
        }.value
        if sessions != scanned {
            sessions = scanned
        }
        lastUpdatedAt = scanDate
    }

    /// Aktueller Bezugszeitpunkt (im Demomodus fest, damit Beispieldaten nicht altern).
    func referenceDate(for now: Date = Date()) -> Date {
        demoReferenceDate ?? now
    }

    /// Sichtbarer Sitzungsbaum: aktive, wartende und bis zu 10 min alte beendete Sitzungen.
    func visibleNodes(at now: Date = Date()) -> [AgentNode] {
        AgentTree.visibleNodes(from: sessions, now: referenceDate(for: now))
    }

    /// Zähler für das Überblick-Widget und den Abschnittsuntertitel.
    func overview(at now: Date = Date()) -> AgentOverview {
        AgentTree.overview(from: sessions, now: referenceDate(for: now))
    }

    /// Sucht eine Sitzung anhand ihrer ID (für Live-Updates im Detailblatt).
    func session(withID id: String) -> AgentSession? {
        sessions.first { $0.id == id }
    }

    // MARK: - Hintergrund-Scan

    nonisolated static func codexSessions(rollouts: [AgentSession], desktop: [AgentSession]) -> [AgentSession] {
        // Lokale Rollouts enthalten zusätzlich Modell und Werkzeugaufrufe.
        var ids = Set(rollouts.map(\.id))
        return rollouts + desktop.filter { ids.insert($0.id).inserted }
    }

    private nonisolated static func scanAll(now: Date) -> [AgentSession] {
        var combined: [AgentSession] = []
        combined.append(contentsOf: ClaudeSessionReader.scan(now: now))
        combined.append(contentsOf: codexSessions(
            rollouts: CodexSessionReader.scan(now: now), desktop: ChatGPTWorkReader.scan(now: now)
        ))
        combined.append(contentsOf: AntigravitySessionReader.scan(now: now))
        combined.append(contentsOf: CopilotSessionReader.scan(now: now))
        combined.append(contentsOf: LocalSessionReader.scan(now: now))
        return combined
    }
}
