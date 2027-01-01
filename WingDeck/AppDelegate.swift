//
//  AppDelegate.swift
//  WingDeck
//

import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Nicht aktivierendes Panel: Ein Tipp aufs Deck holt WingDeck nicht nach vorne, damit
/// Aktionen (vor allem Tastenkombinationen) bei der zuletzt benutzten App ankommen.
final class DeckWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if !styleMask.contains(.titled) { return frameRect }
        return super.constrainFrameRect(frameRect, to: screen)
    }
}

/// Erstellt das Dashboard-Fenster selbst, weil SwiftUI-Szenen sich nicht gezielt auf einem Bildschirm platzieren lassen.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let displayManager: DisplayManager
    let agents = AgentStore()
    let pullRequests = PullRequestStore()
    let systemStats = SystemStatsProvider()
    let deckStore = DeckConfigStore()
    let iconProvider = DeckIconProvider()
    let liveState = DeckLiveState()
    let accessibility = AccessibilityPermission()
    let light = LightController()
    let plugs = PlugStore()
    let robot = RobotStore()
    let usage = UsageStore()
    let study = StudyStore()
    let sleepTimer = SleepTimer()
    let monitors = MonitorStore(retryDelays: [.seconds(2), .seconds(5), .seconds(10)])
    private let actionRunner: ActionRunner
    private var window: DeckWindow?
    private let hotKeys = GlobalHotKeys()

    override init() {
        // Im Demomodus keine Alt-Dateien oder Einstellungen migrieren.
        if !DemoMode.isEnabled() {
            LegacyMigration.run()
        }
        displayManager = DisplayManager()
        actionRunner = ActionRunner(liveState: liveState)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = DeckWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        window.title = "WingDeck"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.backgroundColor = .black
        // Popover, Menüs und Formulare passen damit auch im hellen Systemstil zum Dashboard.
        window.appearance = NSAppearance(named: .darkAqua)

        let hostingView = NSHostingView(rootView: DeckView(runner: actionRunner)
                .environment(displayManager)
                .environment(agents)
                .environment(pullRequests)
                .environment(systemStats)
                .environment(deckStore)
                .environment(iconProvider)
                .environment(liveState)
                .environment(accessibility)
                .environment(light)
                .environment(usage)
                .environment(study)
                .environment(plugs)
                .environment(robot)
                .environment(sleepTimer)
                .environment(monitors)
        )
        // Die Fenstergröße bestimmt der DisplayManager, nicht der SwiftUI-Inhalt.
        hostingView.sizingOptions = []
        window.contentView = hostingView

        self.window = window
        displayManager.attach(window)
        registerHotKeys()

        if DemoMode.isEnabled() {
            actionRunner.isDemoMode = true
            iconProvider.isDemoMode = true
            sleepTimer.actions = .demo
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-schlafprobe") {
                sleepTimer.actions = .rehearsal
                sleepTimer.minuteLength = 4.1
                sleepTimer.start(minutes: 15)
            }
            #endif
            DemoData.apply(
                agents: agents,
                pullRequests: pullRequests,
                systemStats: systemStats,
                plugs: plugs,
                robot: robot,
                light: light,
                usage: usage,
                study: study,
                deckStore: deckStore,
                liveState: liveState
            )
            return
        }

        systemStats.start()
        deckStore.load()
        deckStore.startWatching()
        // Unter Tests keine Abfragen (Schlüsselbund-Dialoge, gh/agy-Prozesse, Agent-Verzeichnisse, osascript).
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            liveState.microphoneMonitor.start()
            agents.start()
            pullRequests.start()
            usage.start()
            study.start()
            plugs.start()
            robot.start()
        } else {
            liveState.isSuspended = true
        }
        accessibility.startMonitoring()
    }

    /// Helfer und Hintergrund-Scans beim Beenden sauber stoppen.
    func applicationWillTerminate(_ notification: Notification) {
        MonitorCurves.shared.restore()
        monitors.restoreBrightness()
        sleepTimer.stop()
        agents.stop()
        pullRequests.stop()
        study.stop()
        plugs.stop()
        robot.stop()
        liveState.microphoneMonitor.stop()
        liveState.stop()
    }

    /// Klick aufs Dock-Symbol holt das Dashboard zurück.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        return true
    }

    // MARK: - Globale Tastenkürzel

    private func registerHotKeys() {
        var shortcuts: [GlobalHotKeys.Shortcut] = [
            .init(keyCode: kVK_ANSI_W, title: "Zeigen/Verbergen") { [weak self] in self?.toggleWindow() },
            .init(keyCode: kVK_RightArrow, title: "Nächster Bildschirm") { [weak self] in
                self?.displayManager.isHidden = false
                self?.displayManager.moveToNextDisplay()
            },
        ]
        let digits = [
            kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
            kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
        ]
        for (index, section) in DeckSection.allCases.enumerated() where index < digits.count {
            shortcuts.append(.init(keyCode: digits[index], title: section.title) { [weak self] in
                DeckNavigation.shared.select(section)
                self?.displayManager.isHidden = false
            })
        }
        hotKeys.register(shortcuts)
    }

    private func toggleWindow() {
        displayManager.isHidden.toggle()
    }
}
