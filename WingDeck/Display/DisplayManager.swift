//
//  DisplayManager.swift
//  WingDeck
//

import AppKit
import Observation
import os

/// Verwaltet die angeschlossenen Bildschirme und platziert das Dashboard-Fenster.
@Observable
final class DisplayManager {
    private enum Keys {
        static let preferredName = "preferredDisplayName"
        static let fillScreen = "fillScreen"
        static let alwaysOnTop = "alwaysOnTop"
    }

    private(set) var displays: [DisplayInfo] = []
    private(set) var current: DisplayInfo?
    /// Per Tastenkürzel verborgen: Neu-Platzieren (Bildschirmwechsel, Einstellungen) holt das Deck
    /// dann nicht ungefragt wieder nach vorne.
    var isHidden = false {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden { window?.orderOut(nil) } else { placeWindow() }
        }
    }

    /// Gewünschter Bildschirm, gemerkt über den Anzeigenamen.
    var preferredName: String? {
        didSet {
            defaults.set(preferredName, forKey: Keys.preferredName)
            placeWindow()
        }
    }

    /// Randloses Fenster, das den ganzen Bildschirm ausfüllt.
    var fillScreen: Bool {
        didSet {
            defaults.set(fillScreen, forKey: Keys.fillScreen)
            placeWindow()
        }
    }

    /// Fenster bleibt über anderen Fenstern.
    var alwaysOnTop: Bool {
        didSet {
            defaults.set(alwaysOnTop, forKey: Keys.alwaysOnTop)
            placeWindow()
        }
    }

    /// Freizuhaltende Höhe oben im Fenster (Kerbe), sonst 0.
    var contentTopInset: CGFloat {
        current?.contentTopInset(fillScreen: fillScreen, alwaysOnTop: alwaysOnTop) ?? 0
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private let log = Logger(subsystem: "de.muratonuryahsi.WingDeck", category: "Display")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        preferredName = defaults.string(forKey: Keys.preferredName)
        fillScreen = defaults.object(forKey: Keys.fillScreen) as? Bool ?? true
        alwaysOnTop = defaults.bool(forKey: Keys.alwaysOnTop)
    }

    /// Übernimmt das Fenster und reagiert ab jetzt auf Bildschirmänderungen (z. B. iPad getrennt).
    func attach(_ window: NSWindow) {
        self.window = window
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    /// Liest die Bildschirme neu ein und platziert das Fenster.
    func refresh() {
        displays = DisplaySelection.sorted(NSScreen.screens.compactMap { Self.info(for: $0) })
        log.info("Bildschirme: \(self.displays.map { "\($0.name) \($0.resolutionText)" }.joined(separator: ", "), privacy: .public)")
        placeWindow()
    }

    func moveToNextDisplay() {
        guard let next = DisplaySelection.next(after: current, in: displays) else { return }
        preferredName = next.name
    }

    // MARK: - Platzierung

    private func placeWindow() {
        guard let window else { return }
        guard let target = DisplaySelection.choose(preferredName: preferredName, from: displays),
              NSScreen.screens.contains(where: { Self.displayID(of: $0) == target.id })
        else {
            // Kein Bildschirm verfügbar: ausblenden statt irgendwo hinzulegen.
            current = nil
            window.orderOut(nil)
            log.error("Kein Bildschirm für das Dashboard gefunden")
            return
        }

        current = target
        // Nur das fest angeheftete Dashboard auf einem Nebenbildschirm oder dem
        // MacBook-Bildschirm überdeckt Dock und Menüleiste. Globale macOS-Einstellungen bleiben unverändert.
        let coversBars = target.coversSystemBars(fillScreen: fillScreen, alwaysOnTop: alwaysOnTop)
        window.level = coversBars ? NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
                                  : (alwaysOnTop ? .floating : .normal)

        let panelMask = window.styleMask.intersection(.nonactivatingPanel)
        let style: NSWindow.StyleMask = fillScreen ? .borderless : [.titled, .closable, .miniaturizable, .resizable]
        let mask = panelMask.union(style)
        if window.styleMask != mask { window.styleMask = mask }
        let frame = target.dashboardFrame(fillScreen: fillScreen, alwaysOnTop: alwaysOnTop)
        if window.frame != frame { window.setFrame(frame, display: true) }
        if !isHidden { window.makeKeyAndOrderFront(nil) }
        log.info("Dashboard auf \(target.name, privacy: .public) \(NSStringFromRect(frame), privacy: .public)")
    }

    // MARK: - AppKit-Umrechnung

    private static func displayID(of screen: NSScreen) -> UInt32? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private static func info(for screen: NSScreen) -> DisplayInfo? {
        guard let id = displayID(of: screen) else { return nil }
        return DisplayInfo(
            id: id,
            name: screen.localizedName,
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            // Der primäre Bildschirm liegt im Ursprung des globalen Koordinatensystems.
            isMain: screen.frame.origin == .zero,
            notchHeight: screen.safeAreaInsets.top
        )
    }
}
