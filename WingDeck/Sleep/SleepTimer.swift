//
//  SleepTimer.swift
//  WingDeck
//
//  Schlaf-Timer: pausiert nach der gewählten Zeit die Wiedergabe, schaltet die Bildschirme aus
//  und versetzt den Mac in den Ruhezustand.
//

import AppKit
import Foundation
import Observation

/// Laufender Countdown bis zum Ruhezustand.
nonisolated struct SleepCountdown: Equatable, Sendable {
    /// Ab hier warnt das Deck und bietet das Verlängern an.
    static let warningSeconds: TimeInterval = 60
    /// Später wird nicht mehr ausgelöst, damit der Mac morgens nicht nachträglich einschläft.
    static let graceSeconds: TimeInterval = 90

    enum Stage: Equatable, Sendable { case running, warning, due, missed }

    private(set) var total: TimeInterval
    private(set) var endsAt: Date

    init(minutes: Int, minuteLength: TimeInterval = 60, now: Date) {
        total = TimeInterval(minutes) * minuteLength
        endsAt = now.addingTimeInterval(total)
    }

    mutating func extend(minutes: Int) {
        total += TimeInterval(minutes * 60)
        endsAt.addTimeInterval(TimeInterval(minutes * 60))
    }

    func remaining(at now: Date) -> TimeInterval { max(0, endsAt.timeIntervalSince(now)) }

    func fraction(at now: Date) -> Double {
        total > 0 ? min(1, remaining(at: now) / total) : 0
    }

    func stage(at now: Date) -> Stage {
        let left = endsAt.timeIntervalSince(now)
        if left > Self.warningSeconds { return .running }
        if left > 0 { return .warning }
        return left >= -Self.graceSeconds ? .due : .missed
    }

    /// Kurzform für die Leiste: volle Minuten, in der letzten Minute Sekunden.
    static func shortLabel(_ seconds: TimeInterval) -> String {
        let left = max(0, Int(seconds.rounded(.up)))
        return left > 60 ? "\((left + 59) / 60) Min" : "\(left) s"
    }
}

/// Die Systemschritte, für Tests und Demomodus austauschbar.
struct SleepActions {
    var pauseMedia: () async -> Void
    var displaysOff: () async throws -> Void
    var sleepNow: () async throws -> Void
    var wait: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    static let live = SleepActions(
        pauseMedia: { await MediaPause.pauseAll() },
        displaysOff: { try await ActionRunner.runProcess("/usr/bin/pmset", ["displaysleepnow"]) },
        // Greift auch, wenn andere Apps den automatischen Ruhezustand verhindern.
        sleepNow: { try await ActionRunner.runProcess("/usr/bin/pmset", ["sleepnow"]) }
    )

#if DEBUG
    /// Pausiert echte Wiedergabe, lässt Bildschirme und Mac aber an (`-schlafprobe`).
    static let rehearsal = SleepActions(
        pauseMedia: { await MediaPause.pauseAll() },
        displaysOff: { NSLog("Schlaf-Timer (Probe): Bildschirme aus") },
        sleepNow: {
            NSLog("Schlaf-Timer (Probe): Ruhezustand")
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        }
    )
#endif

    static let demo = SleepActions(
        pauseMedia: {},
        displaysOff: {},
        sleepNow: { NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil) }
    )
}

@Observable
final class SleepTimer {
    static let presets = [15, 30, 45, 60, 90, 120]
    static let extensionMinutes = 15
    static let customRange = 1...240

    /// Nächster Wert der eigenen Zeit: bis 10 Minuten einzeln, darüber in Fünferschritten.
    static func customStep(from minutes: Int, up: Bool) -> Int {
        let next = if up {
            minutes < 10 ? minutes + 1 : (minutes / 5 + 1) * 5
        } else {
            minutes <= 10 ? minutes - 1 : (minutes - 1) / 5 * 5
        }
        return min(max(next, customRange.lowerBound), customRange.upperBound)
    }
    private static let attempts = 3

    private(set) var countdown: SleepCountdown?
    /// Letzte Minute läuft.
    private(set) var isWarning = false
    /// Der Ablauf „Pause, Bildschirme aus, Ruhezustand“ läuft gerade.
    private(set) var isFallingAsleep = false
    private(set) var error: String?

    @ObservationIgnored var actions: SleepActions
    /// Sekunden je Minute; nur die Probe verkürzt das.
    @ObservationIgnored var minuteLength: TimeInterval = 60
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?
    @ObservationIgnored private var didSleep = false

    init(actions: SleepActions = .live) {
        self.actions = actions
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemWillSleep() }
        }
    }

    isolated deinit {
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        stop()
    }

    func start(minutes: Int, now: Date = Date()) {
        guard minutes > 0, !isFallingAsleep else { return }
        stop()
        error = nil
        countdown = SleepCountdown(minutes: minutes, minuteLength: minuteLength, now: now)
        // Ohne Aktivität drosselt App Nap den Timer; der Mac darf vorher trotzdem von selbst einschlafen.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Schlaf-Timer")
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                self?.check()
            }
        }
    }

    func extend(now: Date = Date()) {
        guard countdown != nil else { return }
        countdown?.extend(minutes: Self.extensionMinutes)
        isWarning = countdown?.stage(at: now) == .warning
    }

    /// Bricht Countdown und einen bereits begonnenen Ablauf ab.
    func stop() {
        tickTask?.cancel()
        tickTask = nil
        sleepTask?.cancel()
        sleepTask = nil
        countdown = nil
        isWarning = false
        isFallingAsleep = false
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    func check(at now: Date = Date()) {
        guard let countdown else { return }
        switch countdown.stage(at: now) {
        case .running: if isWarning { isWarning = false }
        case .warning: if !isWarning { isWarning = true }
        case .missed: stop()
        case .due:
            self.countdown = nil
            isWarning = false
            tickTask?.cancel()
            tickTask = nil
            didSleep = false
            isFallingAsleep = true
            sleepTask = Task { [weak self] in await self?.fallAsleep() }
        }
    }

    /// Wer den Mac vorher selbst schlafen legt, braucht den Timer nach dem Aufwachen nicht mehr.
    func systemWillSleep() {
        if isFallingAsleep { didSleep = true } else { stop() }
    }

    private func fallAsleep() async {
        var failure: String?
        do {
            try Task.checkCancellation()
            await actions.pauseMedia()
            // Schläft der Mac zwischendurch von selbst ein, nach dem Aufwachen nicht noch einmal auslösen.
            for _ in 0..<Self.attempts where !didSleep {
                try Task.checkCancellation()
                // Schlägt nur das Abschalten fehl, übernimmt das der Ruhezustand selbst.
                try? await actions.displaysOff()
                try await actions.wait(.seconds(2))
                if didSleep { break }
                do {
                    failure = nil
                    try await actions.sleepNow()
                } catch { failure = error.localizedDescription }
                for _ in 0..<30 where !didSleep { try await actions.wait(.seconds(1)) }
            }
        } catch { return }
        guard !Task.isCancelled else { return }
        let slept = didSleep
        stop()
        if !slept { error = failure ?? "Der Mac ist nicht in den Ruhezustand gegangen." }
    }
}
