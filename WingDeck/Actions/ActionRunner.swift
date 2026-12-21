//
//  ActionRunner.swift
//  WingDeck
//
//  Führt Deck-Aktionen aus (Apps, Ordner, URLs, Kurzbefehle, Skripte, Tasten,
//  Govee, Medientasten, Systemaktionen und Timer).
//

import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

nonisolated struct ActionError: LocalizedError, Sendable {
    let message: String
    var errorDescription: String? { message }
}

/// Führt Button-Aktionen aus. Fehler werden zurückgegeben, damit die UI sie an der Taste anzeigen kann.
final class ActionRunner {
    /// Im Demomodus werden keine echten Apps, Skripte oder Netzwerk-Befehle ausgelöst.
    var isDemoMode: Bool
    /// Live-Zustand für Timer sowie sofortige Rückmeldung nach System-/Medienaktionen.
    weak var liveState: DeckLiveState?
    private let microphone = MicrophoneSwitch()
    private var switchingInput = false

    init(liveState: DeckLiveState? = nil, isDemoMode: Bool = false) {
        self.liveState = liveState
        self.isDemoMode = isDemoMode
    }

    func run(_ button: DeckButton) async throws {
        try await run(button.action, title: button.title, timerKey: button.timerKey)
    }

    func run(_ action: DeckAction) async throws {
        try await run(action, title: nil, timerKey: nil)
    }

    private func run(_ action: DeckAction, title: String?, timerKey: String?) async throws {
        if isDemoMode {
            try await runDemo(action, title: title, timerKey: timerKey)
            return
        }
        switch action {
        case .app(let value):
            try await openApp(value)
        case .open(let path):
            let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ActionError(message: "Nicht gefunden: \(path)")
            }
            guard NSWorkspace.shared.open(url) else {
                throw ActionError(message: "Konnte nicht geöffnet werden: \(path)")
            }
        case .url(let text):
            guard let url = URL(string: text), url.scheme != nil else {
                throw ActionError(message: "Ungültige URL: \(text)")
            }
            guard NSWorkspace.shared.open(url) else {
                throw ActionError(message: "Keine App für diese URL: \(text)")
            }
        case .shortcut(let name):
            try await Self.runProcess("/usr/bin/shortcuts", ["run", name])
        case .script(let command):
            try await Self.runProcess("/bin/zsh", ["-lc", command])
        case .keys(let text):
            try sendKeys(text)
        case .govee(let text, let device):
            guard let command = GoveeCommand(parsing: text) else {
                throw ActionError(message: "Ungültiger Govee-Befehl: \(text) (on, off, toggle, brightness:40)")
            }
            try await GoveeLAN.shared.run(command, device: device)
            await liveState?.refreshLight(device)
        case .media(let text):
            try runMedia(text)
        case .system(let text):
            try await runSystem(text)
        case .timer(let text):
            try runTimer(text, title: title, timerKey: timerKey)
        }
    }

    private func runDemo(_ action: DeckAction, title: String?, timerKey: String?) async throws {
        switch action {
        case .timer(let text):
            try runTimer(text, title: title, timerKey: timerKey)
        case .system(let text):
            if let command = SystemCommand(parsing: text) {
                switch command {
                case .darkmode: liveState?.toggleDemoDarkMode()
                case .micmute: liveState?.toggleDemoMicMute()
                case .lock, .displaysleep, .screenshot: break
                }
            }
            try? await Task.sleep(for: .milliseconds(120))
        case .media(let text):
            switch MediaCommand(parsing: text) {
            case .playpause: liveState?.toggleDemoSpotifyPlaying()
            case .mute: liveState?.toggleDemoOutput()
            default: break
            }
            try? await Task.sleep(for: .milliseconds(120))
        case .govee(let text, let device):
            if case .turn(let on) = GoveeCommand(parsing: text) {
                liveState?.setDemoLight(on, device: device)
            }
        default:
            try? await Task.sleep(for: .milliseconds(160))
        }
    }

    // MARK: - Apps

    private func openApp(_ value: String) async throws {
        guard let url = Self.resolveAppURL(value) else {
            throw ActionError(message: "App nicht gefunden: \(value)")
        }
        _ = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Löst einen App-Pfad, eine Bundle-ID oder einen App-Namen zur `.app`-URL auf.
    static func resolveAppURL(_ value: String) -> URL? {
        let workspace = NSWorkspace.shared
        if value.contains("/") {
            let expanded = (value as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        if value.contains("."), let byBundle = workspace.urlForApplication(withBundleIdentifier: value) {
            return byBundle
        }
        let name = value.hasSuffix(".app") ? value : "\(value).app"
        let homeApps = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications", isDirectory: true).path
        let searchDirectories = [
            "/Applications",
            homeApps,
            "/System/Applications",
            "/System/Applications/Utilities",
        ]
        return searchDirectories
            .map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: - Medientasten

    /// Sendet systemweite Medientasten-Ereignisse (Subtype 8, NX_KEYTYPE_*). Braucht Bedienungshilfen.
    private func runMedia(_ text: String) throws {
        guard let command = MediaCommand(parsing: text) else {
            throw ActionError(message: "Unbekannte Medienaktion: \(text)")
        }
        guard AXIsProcessTrusted() else {
            throw ActionError(message: "Bedienungshilfen-Freigabe fehlt, siehe Hinweis oben")
        }
        for keyDown in [true, false] {
            let keyFlags: Int = keyDown ? 0x0A00 : 0x0B00
            let data1 = (Int(command.keyType) << 16) | keyFlags
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(keyFlags)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )
            guard let cgEvent = event?.cgEvent else {
                throw ActionError(message: "Medientaste konnte nicht erzeugt werden")
            }
            cgEvent.post(tap: .cghidEventTap)
        }
        if command == .playpause || command == .next || command == .previous || command == .mute {
            liveState?.scheduleQuickRefresh()
        }
    }

    // MARK: - Systemaktionen

    private func runSystem(_ text: String) async throws {
        guard let command = SystemCommand(parsing: text) else {
            throw ActionError(message: "Unbekannte Systemaktion: \(text)")
        }
        switch command {
        case .lock:
            try sendKeys("ctrl+cmd+q")
        case .displaysleep:
            try await Self.runProcess("/usr/bin/pmset", ["displaysleepnow"])
        case .darkmode:
            try await Self.runProcess(
                "/usr/bin/osascript",
                ["-e", #"tell application "System Events" to tell appearance preferences to set dark mode to not dark mode"#]
            )
            liveState?.scheduleQuickRefresh(delay: .milliseconds(250))
        case .micmute:
            guard !switchingInput else { throw ActionError(message: "Eingangswechsel läuft.") }
            switchingInput = true
            liveState?.microphoneMonitor.reconnect.cancel()
            liveState?.microphoneMonitor.switching = true
            defer {
                switchingInput = false
                liveState?.microphoneMonitor.switching = false
                liveState?.microphoneMonitor.refresh()
                liveState?.refreshAudio()
            }
            // Ein Seitenwechsel darf den bereits gestarteten Gerätewechsel nicht abbrechen.
            try await Task { try await microphone.toggle() }.value
        case .screenshot:
            try sendKeys("cmd+shift+5")
        }
    }

    // MARK: - Timer

    private func runTimer(_ text: String, title: String?, timerKey: String?) throws {
        guard let minutes = DeckTimerFormat.parseMinutes(text) else {
            throw ActionError(message: "Ungültige Timer-Dauer: \(text)")
        }
        liveState?.toggleTimer(
            id: timerKey ?? text,
            title: title ?? "\(text) min",
            minutes: minutes
        )
    }

    // MARK: - Prozesse

    /// Startet einen Prozess und wartet auf sein Ende; Exit-Code ≠ 0 wird mit stderr als Fehler gemeldet.
    nonisolated static func runProcess(_ executable: String, _ arguments: [String]) async throws {
        _ = try await runProcessOutput(executable, arguments)
    }

    /// Startet einen Prozess und gibt stdout zurück; Exit-Code ≠ 0 wird mit stderr als Fehler gemeldet.
    nonisolated static func runProcessOutput(_ executable: String, _ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            let outPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errorPipe
            process.terminationHandler = { finished in
                let stdout = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let stderr = String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if finished.terminationStatus == 0 {
                    continuation.resume(returning: stdout)
                } else {
                    let detail = stderr.isEmpty ? "Exit-Code \(finished.terminationStatus)" : stderr
                    continuation.resume(throwing: ActionError(message: detail))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - Tastenkombinationen

    /// Sendet die Kombination an die App im Vordergrund. Das Deck-Fenster ist ein nicht aktivierendes
    /// Panel, daher bleibt die zuletzt benutzte App vorne. Braucht die Bedienungshilfen-Freigabe.
    private func sendKeys(_ text: String) throws {
        guard let combo = KeyCombo(parsing: text) else {
            throw ActionError(message: "Ungültige Tastenkombination: \(text)")
        }
        // Kein System-Dialog hier: Der Deck-Abschnitt zeigt eine Anleitung mit Direktlink (AccessibilityPermission).
        guard AXIsProcessTrusted() else {
            throw ActionError(message: "Bedienungshilfen-Freigabe fehlt, siehe Hinweis oben")
        }
        let source = CGEventSource(stateID: .hidSystemState)
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: combo.keyCode, keyDown: keyDown) else {
                throw ActionError(message: "Tastendruck konnte nicht erzeugt werden")
            }
            event.flags = combo.flags
            event.post(tap: .cghidEventTap)
        }
    }
}
