//
//  DeckLiveState.swift
//  WingDeck
//
//  Live-Zustände für den Deck-Abschnitt: Dunkelmodus, Mikrofon-Stummschaltung,
//  Spotify Now Playing (alle 2 s solange die Deck-Seite aktiv ist) sowie Countdown-Timer.
//

import AppKit
import CoreFoundation
import Foundation
import Observation
import UserNotifications

/// Aktueller Wiedergabezustand von Spotify.
nonisolated struct SpotifyState: Equatable, Sendable {
    let isRunning: Bool
    let isPlaying: Bool
    let title: String
    let artist: String
    let artworkURL: URL?

    /// Parst die mehrzeilige Ausgabe des Spotify-AppleScripts:
    /// Zeile 0: `"1"` (läuft) oder `"0"`, Zeile 1: Zustand (`playing`/`paused`),
    /// Zeile 2: Titel, Zeile 3: Künstler, Zeile 4: Cover-URL.
    static func parse(scriptOutput: String) -> SpotifyState? {
        let lines = scriptOutput
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }

        guard let runningFlag = lines.first, runningFlag == "1" else {
            return nil
        }

        let stateText = lines.count > 1 ? lines[1].lowercased() : ""
        let title = lines.count > 2 ? lines[2] : ""
        let artist = lines.count > 3 ? lines[3] : ""
        let artworkText = lines.count > 4 ? lines[4] : ""
        let artworkURL = artworkText.isEmpty ? nil : URL(string: artworkText)

        return SpotifyState(
            isRunning: true,
            isPlaying: stateText == "playing",
            title: title.isEmpty ? "Spotify" : title,
            artist: artist,
            artworkURL: artworkURL
        )
    }
}

/// Laufender Countdown-Timer auf einer Deck-Taste.
nonisolated struct ActiveDeckTimer: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let totalSeconds: TimeInterval
    let endsAt: Date

    /// Verbleibende Sekunden ab `now` (mindestens 0).
    func remainingSeconds(at now: Date) -> TimeInterval {
        max(0, endsAt.timeIntervalSince(now))
    }

    /// Verbleibender Anteil 0…1 für den Fortschrittsring.
    func remainingFraction(at now: Date) -> Double {
        guard totalSeconds > 0 else { return 0 }
        return min(max(remainingSeconds(at: now) / totalSeconds, 0), 1)
    }
}

/// Formatierung und Eingabeprüfung für Countdown-Timer auf Stream-Deck-Tasten.
nonisolated enum DeckTimerFormat {
    /// Parst eine Minutenangabe (z. B. `"25"` oder `"0.5"` / `"0,5"`).
    static func parseMinutes(_ text: String) -> Double? {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite, value > 0 else { return nil }
        return value
    }

    /// Formatiert Restsekunden kompakt für eine Taste (`MM:SS` bzw. `H:MM:SS` ab einer Stunde).
    static func remaining(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(ceil(seconds)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

/// Momentaufnahme eines Hintergrund-Abrufs (rein `Sendable`).
private nonisolated struct LivePollSnapshot: Equatable, Sendable {
    let isDarkMode: Bool
    let spotify: SpotifyState?
}

/// Beobachtbarer Live-Zustand für das Deck. Pollt alle 2 s nur solange die Deck-Seite aktiv ist.
@Observable
final class DeckLiveState {
    let microphoneMonitor = MicrophoneMonitor()
    private(set) var isDarkMode: Bool = DeckLiveState.readSystemDarkMode()
    private(set) var isOutputMuted: Bool?
    private var lightStates: [String: Bool] = [:]
    @ObservationIgnored private var lightRequests: [String: UUID] = [:]
    private(set) var inputMute: Bool?
    var isMicMuted: Bool { inputMute == true }
    private(set) var spotify: SpotifyState?
    private(set) var spotifyArtwork: NSImage?
    private(set) var activeTimers: [String: ActiveDeckTimer] = [:]
    private(set) var isDemoMode: Bool = false

    /// Unter Tests aktivieren, damit keine externen Prozesse (`osascript`) gestartet werden.
    @ObservationIgnored var isSuspended: Bool = false

    @ObservationIgnored private var isActive: Bool = false
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var quickRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var artworkTask: Task<Void, Never>?
    @ObservationIgnored private var loadedArtworkURL: URL?

    private static let spotifyBundleID = "com.spotify.client"
    private static let pollInterval: Duration = .seconds(2)

    private nonisolated static let spotifyScript = """
    if application "Spotify" is running then
        tell application "Spotify"
            set st to player state as string
            set tr to ""
            set ar to ""
            set aw to ""
            try
                set tr to name of current track
                set ar to artist of current track
                set aw to artwork url of current track
            end try
            return "1" & linefeed & st & linefeed & tr & linefeed & ar & linefeed & aw
        end tell
    else
        return "0"
    end if
    """

    // MARK: - Aktivierung & Lebenszyklus

    /// Schaltet das 2-Sekunden-Polling ein oder aus (nur aktiv, solange die Deck-Seite sichtbar ist).
    func setActive(_ active: Bool) {
        isActive = active
        guard !isDemoMode, !isSuspended else {
            pollTask?.cancel()
            pollTask = nil
            return
        }
        if active {
            refreshAudio()
            startPollingIfNeeded()
        } else {
            pollTask?.cancel()
            pollTask = nil
            quickRefreshTask?.cancel()
            quickRefreshTask = nil
        }
    }

    /// Beendet alle Hintergrundaufgaben sauber (z. B. beim App-Ende).
    func stop() {
        isActive = false
        pollTask?.cancel()
        pollTask = nil
        quickRefreshTask?.cancel()
        quickRefreshTask = nil
        timerTask?.cancel()
        timerTask = nil
        artworkTask?.cancel()
        artworkTask = nil
    }

    /// Löst nach einer Benutzeraktion (z. B. Play/Pause, Dunkelmodus) kurzfristig eine Aktualisierung aus.
    func scheduleQuickRefresh(delay: Duration = .milliseconds(350)) {
        guard isActive, !isDemoMode, !isSuspended else { return }
        quickRefreshTask?.cancel()
        quickRefreshTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            await self.pollOnce()
        }
    }

    /// Den tatsächlichen Gerätewert lesen, nie den angeforderten Zustand vorwegnehmen.
    func refreshAudio() {
        guard !isDemoMode, !isSuspended else { return }
        inputMute = AudioDevices.muted(.input)
        isOutputMuted = AudioDevices.muted(.output)
    }

    func lightPower(for button: DeckButton) -> Bool? {
        guard case .govee(_, let device) = button.action else { return nil }
        return lightStates[device ?? ""]
    }

    func observeLights(_ buttons: [DeckButton]) async {
        guard !isDemoMode, !isSuspended else { return }
        var selectors = Set<String?>()
        for button in buttons {
            if case .govee(_, let device) = button.action { selectors.insert(device) }
        }
        guard !selectors.isEmpty else { return }
        while !Task.isCancelled {
            for device in selectors {
                guard !Task.isCancelled else { return }
                await refreshLight(device)
            }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    func refreshLight(_ device: String?) async {
        guard !isDemoMode, !isSuspended else { return }
        let key = device ?? ""
        let request = UUID()
        lightRequests[key] = request
        let status = try? await GoveeLAN.shared.status(device: device)
        guard !Task.isCancelled, lightRequests[key] == request else { return }
        lightStates[key] = status?.isOn
    }

    // MARK: - Demomodus

    func applyDemo(
        isDarkMode: Bool = true,
        isMicMuted: Bool = false,
        spotify: SpotifyState? = SpotifyState(
            isRunning: true,
            isPlaying: true,
            title: "Midnight City",
            artist: "Synthwave Collective",
            artworkURL: nil
        )
    ) {
        pollTask?.cancel()
        pollTask = nil
        isDemoMode = true
        self.isDarkMode = isDarkMode
        inputMute = isMicMuted
        isOutputMuted = false
        lightStates = ["": true]
        self.spotify = spotify
        self.spotifyArtwork = nil
        self.loadedArtworkURL = nil
    }

    func toggleDemoDarkMode() {
        guard isDemoMode else { return }
        isDarkMode.toggle()
    }

    func toggleDemoMicMute() {
        guard isDemoMode else { return }
        inputMute = !isMicMuted
    }

    func toggleDemoOutput() {
        guard isDemoMode else { return }
        isOutputMuted = !(isOutputMuted ?? false)
    }

    func setDemoLight(_ on: Bool, device: String?) {
        guard isDemoMode else { return }
        lightStates[device ?? ""] = on
    }

    func toggleDemoSpotifyPlaying() {
        guard isDemoMode, let current = spotify else { return }
        spotify = SpotifyState(
            isRunning: current.isRunning,
            isPlaying: !current.isPlaying,
            title: current.title,
            artist: current.artist,
            artworkURL: current.artworkURL
        )
    }

    // MARK: - Timer

    func timer(for button: DeckButton) -> ActiveDeckTimer? {
        activeTimers[button.timerKey]
    }

    /// Startet den Timer oder bricht ihn bei erneutem Tippen ab.
    func toggleTimer(id: String, title: String, minutes: Double, now: Date = Date()) {
        if activeTimers[id] != nil {
            activeTimers.removeValue(forKey: id)
            if activeTimers.isEmpty {
                timerTask?.cancel()
                timerTask = nil
            }
            return
        }
        let seconds = max(1, minutes * 60)
        activeTimers[id] = ActiveDeckTimer(
            id: id,
            title: title,
            totalSeconds: seconds,
            endsAt: now.addingTimeInterval(seconds)
        )
        startTimerLoopIfNeeded()
    }

    /// Prüft auf abgelaufene Timer und löst Ton + Mitteilung aus.
    func checkExpiredTimers(at now: Date = Date()) {
        let expired = activeTimers.values.filter { $0.endsAt <= now }
        guard !expired.isEmpty else { return }
        for timer in expired {
            activeTimers.removeValue(forKey: timer.id)
            notifyTimerFinished(timer)
        }
        if activeTimers.isEmpty {
            timerTask?.cancel()
            timerTask = nil
        }
    }

    private func startTimerLoopIfNeeded() {
        guard timerTask == nil else { return }
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.checkExpiredTimers(at: Date())
                if self.activeTimers.isEmpty {
                    self.timerTask = nil
                    return
                }
            }
        }
    }

    private func notifyTimerFinished(_ timer: ActiveDeckTimer) {
        guard !isSuspended, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }
        NSSound(named: NSSound.Name("Glass"))?.play()
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        Self.postTimerNotification(title: timer.title)
    }

    nonisolated private static func postTimerNotification(title: String) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "WingDeck"
            content.body = "\(title) abgelaufen"
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: "wingdeck.timer.\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
        }
    }

    // MARK: - Hintergrund-Polling

    private func startPollingIfNeeded() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.pollOnce()
                try? await Task.sleep(for: Self.pollInterval)
            }
        }
    }

    private func pollOnce() async {
        guard !isDemoMode, !isSuspended else { return }
        let spotifyRunning = !NSRunningApplication
            .runningApplications(withBundleIdentifier: Self.spotifyBundleID)
            .isEmpty
        let snapshot = await Self.fetchLiveSnapshot(spotifyRunning: spotifyRunning)
        guard !Task.isCancelled else { return }

        if isDarkMode != snapshot.isDarkMode {
            isDarkMode = snapshot.isDarkMode
        }
        refreshAudio()
        if spotify != snapshot.spotify {
            spotify = snapshot.spotify
        }
        updateArtworkIfNeeded(for: snapshot.spotify?.artworkURL)
    }

    private func updateArtworkIfNeeded(for url: URL?) {
        guard let url else {
            artworkTask?.cancel()
            artworkTask = nil
            loadedArtworkURL = nil
            spotifyArtwork = nil
            return
        }
        guard url != loadedArtworkURL else { return }
        loadedArtworkURL = url
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            let data = await Self.fetchArtworkData(from: url)
            guard !Task.isCancelled, let self, self.loadedArtworkURL == url else { return }
            if let data, let image = NSImage(data: data), image.isValid {
                self.spotifyArtwork = image
            } else {
                self.spotifyArtwork = nil
            }
        }
    }

    nonisolated static func readSystemDarkMode() -> Bool {
        let value = CFPreferencesCopyAppValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication) as? String
        return value?.caseInsensitiveCompare("Dark") == .orderedSame
    }

    nonisolated private static func fetchLiveSnapshot(spotifyRunning: Bool) async -> LivePollSnapshot {
        let darkMode = readSystemDarkMode()

        async let spotifyTask: SpotifyState? = {
            guard spotifyRunning else { return nil }
            guard let output = try? await ActionRunner.runProcessOutput(
                "/usr/bin/osascript",
                ["-e", spotifyScript]
            ) else {
                return nil
            }
            return SpotifyState.parse(scriptOutput: output)
        }()

        return await LivePollSnapshot(
            isDarkMode: darkMode,
            spotify: spotifyTask
        )
    }

    nonisolated private static func fetchArtworkData(from url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 6
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }
}
