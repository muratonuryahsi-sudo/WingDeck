//
//  PagesAndDeckTests.swift
//  WingDeckTests
//
//  Tests für Seiten (Mac/Studium/Zuhause/Deck), Hotkey-Reihenfolge, deck.json-Kompatibilität,
//  neue Aktionstypen, Gruppenableitung, Timer-Format, Favicon-Kandidaten und Mikro-Umschaltung.
//

import CoreGraphics
import Foundation
import Testing
@testable import WingDeck

// MARK: - Seiten & Hotkeys

struct DeckPageAndSectionTests {
    @Test func ordnetAbschnitteDenSeitenZu() {
        #expect(DeckPage.allCases == [.mac, .study, .home, .deck])
        #expect(DeckPage.mac.title == "Mac")
        #expect(DeckPage.mac.symbol == "laptopcomputer")
        #expect(DeckPage.study.title == "Studium")
        #expect(DeckPage.study.sections == [.studyToday, .studyPlan, .studyProgress])
        #expect(DeckPage.home.title == "Zuhause")
        #expect(DeckPage.home.symbol == "house.fill")

        #expect(DeckPage.mac.sections == [.agents, .pulls, .system, .usage, .localSites])
        #expect(DeckPage.deck.sections == [.actions])
        #expect(DeckPage.home.sections == [.light, .robot, .power])

        for page in DeckPage.allCases {
            for section in page.sections {
                #expect(section.page == page)
            }
        }
        #expect(DeckSection.pulls.title == "PRs")
        #expect(DeckSection.pulls.heading == "Pull Requests")
        #expect(DeckSection.actions.title == "Deck")
        #expect(DeckSection.actions.heading == "Deck")
    }

    @Test func hotkeyReihenfolgeMacZuerstDannZuhause() {
        let expected: [DeckSection] = [.agents, .pulls, .system, .usage, .actions, .light, .robot, .power,
                                       .studyToday, .studyPlan, .studyProgress, .localSites]
        #expect(DeckSection.allCases == expected)
        for (index, section) in expected.enumerated() {
            #expect(DeckSection(number: index + 1) == section)
        }
        #expect(DeckSection(number: 0) == nil)
        #expect(DeckSection(number: 9) == .studyToday)
        #expect(DeckSection(number: 13) == nil)
    }

    @Test func liestAlteUndNeueGespeicherteWerte() {
        #expect(DeckSection(storedValue: "Deck") == .actions)
        #expect(DeckSection(storedValue: "Aktionen") == .actions)
        #expect(DeckSection(storedValue: "Actions") == .actions)
        #expect(DeckSection(storedValue: "Light") == .light)
        #expect(DeckSection(storedValue: "AI") == .usage)

        #expect(DeckPage(storedValue: "Mac") == .mac)
        #expect(DeckPage(storedValue: "Zuhause") == .home)
        #expect(DeckPage(storedValue: "home") == .home)
        #expect(DeckPage(storedValue: "unbekannt") == nil)
    }

    @Test func wischErkennungErfordertKlareWaagerechteBewegung() {
        // Klar nach links von Mac → Studium.
        #expect(PageSwipeDetector.targetPage(from: .mac, translation: CGSize(width: -95, height: 10)) == .study)
        // Klar nach rechts von Zuhause → Studium.
        #expect(PageSwipeDetector.targetPage(from: .home, translation: CGSize(width: 90, height: -15)) == .study)
        // Am Rand passiert nichts.
        #expect(PageSwipeDetector.targetPage(from: .mac, translation: CGSize(width: 120, height: 0)) == nil)
        #expect(PageSwipeDetector.targetPage(from: .home, translation: CGSize(width: -120, height: 0)) == .deck)
        #expect(PageSwipeDetector.targetPage(from: .deck, translation: CGSize(width: 120, height: 0)) == .home)
        #expect(PageSwipeDetector.targetPage(from: .deck, translation: CGSize(width: -120, height: 0)) == nil)
        // Zu kurz (< 80 pt).
        #expect(PageSwipeDetector.targetPage(from: .mac, translation: CGSize(width: -60, height: 0)) == nil)
        // Diagonal / eher vertikal darf beim Scrollen nicht umschalten.
        #expect(PageSwipeDetector.targetPage(from: .mac, translation: CGSize(width: -85, height: 70)) == nil)
    }

    @Test func zweiFingerWischenLöstNurEinmalJeGesteAus() {
        var tracker = TrackpadSwipeTracker()
        #expect(tracker.feed(.began, delta: CGSize(width: -30, height: 2)) == nil)
        #expect(tracker.feed(.changed, delta: CGSize(width: -60, height: 3)) == CGSize(width: -90, height: 5))
        // Weiterziehen in derselben Geste springt nicht gleich zwei Seiten.
        #expect(tracker.feed(.changed, delta: CGSize(width: -200, height: 0)) == nil)
        #expect(tracker.feed(.ended, delta: .zero) == nil)
        // Neue Geste zählt wieder, auch in die andere Richtung.
        #expect(tracker.feed(.began, delta: CGSize(width: 100, height: 0)) == CGSize(width: 100, height: 0))
    }

    @Test func zweiFingerWischenIgnoriertScrollenUndKurzeGesten() {
        var tracker = TrackpadSwipeTracker()
        // Erst senkrecht gescrollt, dann seitlich abgedriftet.
        #expect(tracker.feed(.began, delta: CGSize(width: 0, height: -90)) == nil)
        #expect(tracker.feed(.changed, delta: CGSize(width: -300, height: 0)) == nil)
        #expect(tracker.feed(.ended, delta: .zero) == nil)
        // Zwei zu kurze Gesten addieren sich nicht.
        for _ in 0..<2 {
            #expect(tracker.feed(.began, delta: CGSize(width: -60, height: 0)) == nil)
            #expect(tracker.feed(.ended, delta: .zero) == nil)
        }
        #expect(tracker.feed(.changed, delta: CGSize(width: -100, height: 0)) == nil)
    }

    @MainActor
    @Test func deckÜbernimmtFrüherenMacAbschnitt() {
        let defaults = UserDefaults(suiteName: "DeckMigration-\(UUID())")!
        defaults.set("Mac", forKey: DeckPage.storageKey)
        defaults.set("Deck", forKey: DeckSection.storageKey)
        let nav = DeckNavigation(defaults: defaults, persistsSelection: true)
        #expect(nav.activePage == .deck)
        nav.selectPage(.home)
        nav.select(.actions)
        #expect(nav.activePage == .deck)
        #expect(nav.activeSection == .actions)
    }

    @MainActor
    @Test func navigationMerktSeiteUndWechseltBeiHotkeySprung() {
        let defaults = UserDefaults(suiteName: "WingDeckPagesNav-\(UUID().uuidString)")!
        let nav = DeckNavigation(defaults: defaults, persistsSelection: true)
        #expect(nav.activePage == .mac)
        #expect(nav.activeSection == .agents)

        // Sprung auf Abschnitt der Zuhause-Seite wechselt automatisch die Seite.
        nav.select(.robot)
        #expect(nav.activePage == .home)
        #expect(nav.activeSection == .robot)
        #expect(defaults.string(forKey: DeckPage.storageKey) == "Zuhause")
        #expect(defaults.string(forKey: DeckSection.storageKey) == "Roborock")

        // Neustart stellt Seite und Abschnitt wieder her.
        let restored = DeckNavigation(defaults: defaults, persistsSelection: true)
        #expect(restored.activePage == .home)
        #expect(restored.activeSection == .robot)

        // Wechsel zurück per Segmentschalter.
        restored.selectPage(.mac)
        #expect(restored.activePage == .mac)
        #expect(restored.activeSection == .agents)
        #expect(defaults.string(forKey: DeckPage.storageKey) == "Mac")
    }

    @MainActor
    @Test func navigationMigriertAltenSelectedPageOhneSelectedDeckPage() {
        let defaults = UserDefaults(suiteName: "WingDeckLegacyPage-\(UUID().uuidString)")!
        defaults.set("Strom", forKey: DeckSection.storageKey)
        let nav = DeckNavigation(defaults: defaults, persistsSelection: true)
        #expect(nav.activePage == .home)
        #expect(nav.activeSection == .power)
    }
}

// MARK: - deck.json Kompatibilität, neue Typen & Gruppenableitung

struct DeckConfigExtensionTests {
    @Test func alteDeckJsonOhneGroupUndIconLaedtWeiter() throws {
        let legacyJSON = """
        {
          "version": 1,
          "buttons": [
            { "title": "Editor", "symbol": "hammer.fill", "color": "blue",
              "action": { "type": "app", "value": "Xcode" } },
            { "title": "GitHub", "action": { "type": "url", "value": "https://github.com" } },
            { "title": "Projekt", "action": { "type": "open", "value": "~/workspace" } },
            { "title": "Lampe", "action": { "type": "govee", "value": "on" } },
            { "title": "Skript", "action": { "type": "script", "value": "echo ok" } }
          ]
        }
        """
        let config = try JSONDecoder().decode(DeckConfig.self, from: Data(legacyJSON.utf8))
        #expect(config.buttons.count == 5)
        #expect(config.buttons.allSatisfy { $0.group == nil && $0.icon == nil })
        #expect(config.buttons.map(\.resolvedGroup) == ["Apps", "Links", "Ordner", "Licht", "System"])
    }

    @Test func kodiertUndDekodiertNeueTypenUndFelder() throws {
        let config = DeckConfig(buttons: [
            DeckButton(title: "Play", symbol: "playpause.fill", color: "green", action: .media("playpause")),
            DeckButton(title: "Mikro", symbol: "mic.fill", color: "red", action: .system("micmute")),
            DeckButton(title: "Pomodoro", symbol: "timer", color: "orange", group: "Fokus", icon: "Clock", action: .timer("25")),
            DeckButton(title: "Eigenes Icon", group: "Spezial", icon: "~/icons/demo.png", action: .shortcut("Demo")),
        ])

        let encoded = try DeckConfig.encoder.encode(config)
        let decoded = try JSONDecoder().decode(DeckConfig.self, from: encoded)
        #expect(decoded == config)
        #expect(decoded.buttons[0].action == .media("playpause"))
        #expect(decoded.buttons[1].action == .system("micmute"))
        #expect(decoded.buttons[2].action == .timer("25"))
        #expect(decoded.buttons[2].group == "Fokus")
        #expect(decoded.buttons[2].icon == "Clock")
        #expect(decoded.buttons[3].icon == "~/icons/demo.png")
    }

    @Test func leitetStandardgruppenAbUndRespektiertUeberschreibung() {
        #expect(DeckButton(title: "A", action: .app("Safari")).resolvedGroup == "Apps")
        #expect(DeckButton(title: "U", action: .url("https://example.com")).resolvedGroup == "Links")
        #expect(DeckButton(title: "O", action: .open("~/workspace")).resolvedGroup == "Ordner")
        #expect(DeckButton(title: "M", action: .media("next")).resolvedGroup == "Medien")
        #expect(DeckButton(title: "G", action: .govee("on", device: nil)).resolvedGroup == "Licht")
        #expect(DeckButton(title: "S", action: .system("darkmode")).resolvedGroup == "System")
        #expect(DeckButton(title: "T", action: .timer("25")).resolvedGroup == "System")
        #expect(DeckButton(title: "K", action: .keys("cmd+c")).resolvedGroup == "System")
        #expect(DeckButton(title: "SC", action: .shortcut("Test")).resolvedGroup == "System")
        #expect(DeckButton(title: "SH", action: .script("echo 1")).resolvedGroup == "System")

        // Explizite Gruppe überschreibt Standard; leere Gruppe fällt zurück.
        #expect(DeckButton(title: "P", group: "Fokus", action: .timer("25")).resolvedGroup == "Fokus")
        #expect(DeckButton(title: "P2", group: "   ", action: .timer("5")).resolvedGroup == "System")

        let groups = DeckConfig.default.groupedButtons().map(\.name)
        #expect(groups == ["Apps", "Medien", "System", "Fokus", "Links", "Ordner", "Licht"])
    }

    @Test func prueftBedienungshilfenFuerMediaUndSystemTasten() {
        #expect(DeckConfig(buttons: [DeckButton(title: "Play", action: .media("playpause"))]).needsAccessibility)
        #expect(DeckConfig(buttons: [DeckButton(title: "Shot", action: .system("screenshot"))]).needsAccessibility)
        #expect(DeckConfig(buttons: [DeckButton(title: "Lock", action: .system("lock"))]).needsAccessibility)
        #expect(!DeckConfig(buttons: [DeckButton(title: "Dark", action: .system("darkmode"))]).needsAccessibility)
        #expect(!DeckConfig(buttons: [DeckButton(title: "Mic", action: .system("micmute"))]).needsAccessibility)
        #expect(!DeckConfig(buttons: [DeckButton(title: "Timer", action: .timer("25"))]).needsAccessibility)
    }

    @Test func parstMedienUndSystemBefehle() {
        #expect(MediaCommand(parsing: "playpause")?.keyType == 16)
        #expect(MediaCommand(parsing: "NEXT")?.keyType == 17)
        #expect(MediaCommand(parsing: "previous")?.keyType == 18)
        #expect(MediaCommand(parsing: "volumeup")?.keyType == 0)
        #expect(MediaCommand(parsing: "volumedown")?.keyType == 1)
        #expect(MediaCommand(parsing: "mute")?.keyType == 7)
        #expect(MediaCommand(parsing: "unbekannt") == nil)

        #expect(SystemCommand(parsing: "lock") == .lock)
        #expect(SystemCommand(parsing: "displaysleep") == .displaysleep)
        #expect(SystemCommand(parsing: "dark_mode") == .darkmode)
        #expect(SystemCommand(parsing: "mic-mute") == .micmute)
        #expect(SystemCommand(parsing: "screenshot") == .screenshot)
        #expect(SystemCommand(parsing: "reboot") == nil)
    }
}

// MARK: - Timer, Favicon, Mikro-Umschaltung & Tasten-Raster

struct DeckUtilityTests {
    @Test func formatiertUndParstTimerRestzeit() {
        #expect(DeckTimerFormat.parseMinutes("25") == 25)
        #expect(DeckTimerFormat.parseMinutes("0,5") == 0.5)
        #expect(DeckTimerFormat.parseMinutes(" 1.5 ") == 1.5)
        #expect(DeckTimerFormat.parseMinutes("0") == nil)
        #expect(DeckTimerFormat.parseMinutes("-5") == nil)
        #expect(DeckTimerFormat.parseMinutes("abc") == nil)

        #expect(DeckTimerFormat.remaining(0) == "00:00")
        #expect(DeckTimerFormat.remaining(-4) == "00:00")
        #expect(DeckTimerFormat.remaining(0.2) == "00:01")
        #expect(DeckTimerFormat.remaining(59) == "00:59")
        #expect(DeckTimerFormat.remaining(60) == "01:00")
        #expect(DeckTimerFormat.remaining(25 * 60) == "25:00")
        #expect(DeckTimerFormat.remaining(3661) == "1:01:01")
    }

    @MainActor
    @Test func timerStartetUndBrichtBeiErneutemTippenAb() {
        let state = DeckLiveState()
        state.isSuspended = true
        let start = Date(timeIntervalSince1970: 1000)

        state.toggleTimer(id: "Pomodoro|25", title: "Pomodoro", minutes: 25, now: start)
        let running = state.activeTimers["Pomodoro|25"]
        #expect(running != nil)
        #expect(running?.remainingSeconds(at: start.addingTimeInterval(600)) == 900)
        #expect(abs((running?.remainingFraction(at: start.addingTimeInterval(750)) ?? 0) - 0.5) < 0.001)

        // Erneutes Tippen bricht den Timer ab.
        state.toggleTimer(id: "Pomodoro|25", title: "Pomodoro", minutes: 25, now: start.addingTimeInterval(10))
        #expect(state.activeTimers["Pomodoro|25"] == nil)

        // Abgelaufener Timer wird beim Prüfen entfernt.
        state.toggleTimer(id: "Pause|5", title: "Pause", minutes: 5, now: start)
        state.checkExpiredTimers(at: start.addingTimeInterval(301))
        #expect(state.activeTimers["Pause|5"] == nil)
    }

    @Test func faviconKandidatenReihenfolgeOhneGoogle() {
        let urls = DeckIconLookup.faviconCandidates(for: "https://GitHub.com/org/repo?tab=1")
        #expect(urls.map(\.absoluteString) == [
            "https://github.com/apple-touch-icon.png",
            "https://github.com/favicon.ico",
        ])
        #expect(urls.allSatisfy { !($0.host?.contains("google") ?? false) })

        let withPort = DeckIconLookup.faviconCandidates(for: "http://localhost:8080/dashboard")
        #expect(withPort.map(\.absoluteString) == [
            "http://localhost:8080/apple-touch-icon.png",
            "http://localhost:8080/favicon.ico",
        ])

        #expect(DeckIconLookup.faviconCandidates(for: "file:///tmp/test.html").isEmpty)
        #expect(DeckIconLookup.faviconCandidates(for: "keine url").isEmpty)

        #expect(DeckIconLookup.cacheFileName(for: "https://GitHub.com/repo") == "github.com")
        #expect(DeckIconLookup.cacheFileName(for: "mailto:demo@example.com") == nil)
    }

    @MainActor
    @Test func eingangswechselVerwendetNurPassendenRückweg() {
        let saved = MicrophoneSwitch.ReturnRoute(original: "USB", temporary: "intern", wasMuted: false)
        #expect(MicrophoneSwitch.next(uid: "USB", muted: nil, writable: false, saved: nil) == .useSilentInput)
        #expect(MicrophoneSwitch.next(uid: "intern", muted: true, writable: true, saved: saved) == .restore(saved))
        #expect(MicrophoneSwitch.next(uid: "extern", muted: true, writable: true, saved: saved) == .setMute(false))
        #expect(MicrophoneSwitch.next(uid: "intern", muted: false, writable: true, saved: saved) == .setMute(true))
    }

    @MainActor
    @Test func deckZuständeBleibenNachDemTippenErhalten() async throws {
        let state = DeckLiveState()
        state.applyDemo()
        let runner = ActionRunner(liveState: state, isDemoMode: true)
        let light = DeckButton(title: "Licht aus", action: .govee("off", device: nil))
        try await runner.run(.system("micmute"))
        try await runner.run(.media("mute"))
        try await runner.run(.system("darkmode"))
        try await runner.run(light)
        state.refreshAudio()
        #expect(state.isMicMuted)
        #expect(state.isOutputMuted == true)
        #expect(!state.isDarkMode)
        #expect(state.lightPower(for: light) == false)
        try await runner.run(.system("micmute"))
        #expect(!state.isMicMuted)
        #expect(state.isOutputMuted == true)
    }

    @Test func parstSpotifyAppleScriptAusgabe() {
        let playing = SpotifyState.parse(scriptOutput: "1\nplaying\nMidnight City\nSynthwave Collective\nhttps://example.com/cover.jpg\n")
        #expect(playing == SpotifyState(
            isRunning: true,
            isPlaying: true,
            title: "Midnight City",
            artist: "Synthwave Collective",
            artworkURL: URL(string: "https://example.com/cover.jpg")
        ))

        let paused = SpotifyState.parse(scriptOutput: "1\npaused\nTrack\nArtist\n")
        #expect(paused?.isRunning == true)
        #expect(paused?.isPlaying == false)
        #expect(paused?.artworkURL == nil)

        #expect(SpotifyState.parse(scriptOutput: "0\n") == nil)
        #expect(SpotifyState.parse(scriptOutput: "") == nil)
    }

    @Test func deckPasstOhneScrollenInDieVerfügbareHöhe() {
        #expect(SinglePageDeck.scale(content: 0, available: 900) == 1)
        #expect(SinglePageDeck.scale(content: 800, available: 900) == 1)
        #expect(SinglePageDeck.scale(content: 1200, available: 900) == 0.75)
    }

    @Test func nurHoheMonitoreVerteilenAppsAufZweiReihen() {
        let apps = DeckButtonGroup(name: "Apps", buttons: Array(repeating: DeckButton(title: "A", action: .app("A")), count: 8))
        let portrait = WidgetGrid(containerWidth: 1080, orientation: .portrait)
        let sidecar = WidgetGrid(containerWidth: 1324, orientation: .landscape)
        #expect(DeckKeyLayout(grid: portrait, availableHeight: 1828).columnCount(for: apps) == 4)
        #expect(DeckKeyLayout(grid: sidecar, availableHeight: 897).columnCount(for: apps) == 8)
    }

    @Test func deckZeigtNurBelegteBereiche() {
        #expect(DeckArea.visible(in: []) == [.audio])
        let button = DeckButton(title: "Test", action: .app("Test"))
        let custom = DeckButtonGroup(name: "Eigene Gruppe", buttons: [button])
        #expect(DeckArea.visible(in: [custom]) == [.audio, .shortcuts])
        let config = DeckConfig.default.groupedButtons() + [custom]
        #expect(DeckArea.visible(in: config) == [.audio, .apps, .controls, .shortcuts])
    }

    @Test func medienUndSystemTeilenNurImQuerformatEineZeile() {
        let groups = DeckConfig.default.groupedButtons().filter { DeckArea.area(for: $0) == .controls }
        let portrait = DeckKeyLayout(grid: WidgetGrid(containerWidth: 1080, orientation: .portrait))
        let landscape = DeckKeyLayout(grid: WidgetGrid(containerWidth: 1280, orientation: .landscape))
        #expect(portrait.rows(groups).count == 2)
        #expect(landscape.rows(groups).count == 1)
        for group in groups {
            #expect(landscape.groupWidth(group, in: groups) == landscape.grid.frame(for: .medium).width)
        }
    }

    @Test func tastenRasterFülltZeilenOhneVerlust() {
        let groups = DeckConfig.default.groupedButtons()
        for width: CGFloat in [360, 720, 768, 1080, 1366] {
            let layout = DeckKeyLayout(grid: WidgetGrid(containerWidth: width, orientation: .portrait))
            let rows = layout.rows(groups)
            #expect(rows.flatMap { $0 }.map(\.name).sorted() == groups.map(\.name).sorted())
            for row in rows {
                let widths = row.map { layout.groupWidth($0, in: row) }
                let sum = widths.reduce(0, +) + CGFloat(row.count - 1) * layout.grid.spacing
                #expect(abs(sum - layout.width) < 0.01)
                #expect(widths.allSatisfy { $0 >= DeckKeyLayout.minKeySize })
            }
        }
    }
}


struct PlugUsageTests {
    @Test func verbrauchJeSteckdoseSortiertMitAnteilUndKosten() throws {
        let json = """
        {"updated_at": 0, "interval": 10, "plugs": [
          {"id": "a", "name": "Lampe", "online": true, "on": true, "power_w": 5, "today_kwh": 0.1, "month_kwh": 1, "yesterday_kwh": 0, "total_kwh": 1, "days": []},
          {"id": "b", "name": "Rechner", "online": true, "on": false, "power_w": 0, "today_kwh": 0.5, "month_kwh": 3, "yesterday_kwh": 0, "total_kwh": 3, "days": []}
        ]}
        """
        let snapshot = try PlugSnapshot.decode(Data(json.utf8))
        let profiles = PlugLoadProfile.parse(Data("""
        {"Lampe": [{"label": "Standby", "max": 2}, {"label": "Leuchtet"}]}
        """.utf8))
        let rows = PlugUsageRow.rows(for: snapshot.plugs, price: 0.3, profiles: profiles)
        #expect(rows.map(\.id) == ["b", "a"])
        // Anteil nach aktueller Leistung: Rechner ist aus, Lampe zieht alles.
        #expect(rows[0].share == 0)
        #expect(rows[1].share == 1)
        #expect(rows[1].loadLabel == "Leuchtet")
        #expect(rows[0].loadLabel == nil)
        #expect(abs(rows[1].hourlyCost - 0.0015) < 0.000_001)
        #expect(abs(rows[0].monthCost - 0.9) < 0.0001)
        #expect(rows[0].liveText == "Aus")
        #expect(rows[1].liveText == "5 W")
    }
}


struct PlugLoadProfileTests {
    @Test func stufenNachLeistung() {
        let profile = PlugLoadProfile(levels: [.init(label: "Standby", max: 15), .init(label: "Desktop", max: 220), .init(label: "Spielen", max: nil)])
        #expect(profile.label(forWatts: 3) == "Standby")
        #expect(profile.label(forWatts: 134) == "Desktop")
        #expect(profile.label(forWatts: 400) == "Spielen")
        #expect(PlugLoadProfile.parse(Data("kaputt".utf8)).isEmpty)
    }
}


struct AgentAppIconTests {
    @Test func kandidatenJeQuelle() {
        #expect(AgentAppIcon.candidates(sourceID: "Claude", usageName: "Claude") == ["Claude"])
        #expect(AgentAppIcon.candidates(sourceID: "Codex", usageName: "Codex").first == "Codex")
        #expect(AgentAppIcon.candidates(sourceID: "Antigravity", usageName: "Gemini Models").first == "Gemini")
        #expect(AgentAppIcon.candidates(sourceID: "Antigravity", usageName: "Claude and GPT models").first == "Antigravity")
        #expect(AgentAppIcon.emblemName(sourceID: "Antigravity", usageName: "Gemini Models") == "gemini")
        #expect(AgentAppIcon.emblemName(sourceID: "Claude", usageName: "Claude") == "claude")
    }
}


struct UsageFreshnessTests {
    @Test func altNurUeberEinerStunde() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(UsageFreshness.staleAge(updatedAt: now.addingTimeInterval(-600), now: now) == nil)
        #expect(UsageFreshness.staleAge(updatedAt: now.addingTimeInterval(-7200), now: now) == 7200)
        #expect(UsageFreshness.staleAge(updatedAt: nil, now: now) == nil)
    }
}
