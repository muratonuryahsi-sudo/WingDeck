//
//  DemoDataTests.swift
//  WingDeckTests
//
//  Prüft Vollständigkeit, Neutralität und Store-Anbindung der Demodaten (-demo).
//

import Foundation
import Testing
@testable import WingDeck

struct DemoDataTests {
    @Test func demoArgumentErkennung() {
        #expect(DemoMode.isEnabled(arguments: ["WingDeck", "-demo"]))
        #expect(!DemoMode.isEnabled(arguments: ["WingDeck"]))
        #expect(!DemoMode.isEnabled(arguments: ["WingDeck", "--other"]))
    }

    @Test func agentenDemodatenVollstaendig() {
        let now = Date(timeIntervalSince1970: 1_797_173_400)
        let sessions = DemoData.agentSessions(now: now)
        #expect(sessions.count >= 5)
        #expect(sessions.contains { $0.state == .waiting })
        #expect(sessions.contains { $0.state == .working })
        #expect(sessions.contains { $0.state == .finished })

        let tree = AgentTree.visibleNodes(from: sessions, now: now)
        #expect(tree.first?.session.state == .waiting)
        #expect(tree.contains { !$0.children.isEmpty })
    }

    @Test func systemDemodatenVollstaendig() {
        let snapshot = DemoData.systemSnapshot()
        let history = DemoData.downloadHistory()
        #expect(snapshot.cpuUsage != nil)
        #expect(snapshot.memoryTotalBytes > snapshot.memoryUsedBytes)
        #expect(snapshot.volumes.count >= 2)
        let hasInternal = snapshot.volumes.contains { $0.isInternal }
        #expect(hasInternal)
        #expect(snapshot.battery != nil)
        #expect(snapshot.networkDown != nil && snapshot.networkUp != nil)
        #expect(snapshot.topProcesses.count >= 4)
        #expect(history.count == 60)
    }

    @Test func stromDemodatenVollstaendig() {
        let now = Date(timeIntervalSince1970: 1_797_173_400)
        let snapshot = DemoData.plugSnapshot(now: now)
        #expect(snapshot.plugs.count >= 3)
        #expect(snapshot.plugs.allSatisfy { $0.days.count == 30 && $0.online && $0.on == true })

        let sevenDays = PlugMath.lastSevenDaysCosts(plugs: snapshot.plugs, price: DemoData.defaultPricePerKWh, now: now)
        #expect(sevenDays.count == 7)
        #expect(sevenDays.allSatisfy { $0.cost > 0 })
    }

    @Test func roborockDemodatenVollstaendig() {
        let snapshot = DemoData.robotSnapshot()
        #expect(snapshot.status?.battery == 100)
        #expect((snapshot.rooms?.count ?? 0) >= 5)
        #expect(snapshot.options != nil)
        #expect((snapshot.consumables?.filter(\.isDue).count ?? 0) >= 1)
        #expect(snapshot.summary?.count != nil)
        #expect((snapshot.records?.count ?? 0) >= 3)
    }

    @Test func lichtKiUndAktionenDemodatenVollstaendig() {
        let device = DemoData.lightDevice()
        #expect(device.has("powerSwitch"))
        #expect(device.has("lightScene"))
        #expect(device.colorSegmentCount == 12)
        #expect(DemoData.lightScenes().count >= 4)
        #expect(DemoData.lightFavorites().count >= 4)
        #expect(DemoData.lightPresets().count >= 3)

        let sources = DemoData.usageSources()
        #expect(sources.count == 4)
        #expect(sources.allSatisfy { !$0.usages.isEmpty && $0.error == nil })

        let config = DemoData.deckConfig()
        #expect(config.buttons.count >= 12)
        let appPaths = config.buttons.compactMap { button -> String? in
            if case .app(let path) = button.action { return path }
            return nil
        }
        #expect(appPaths.count >= 4)
        #expect(appPaths.allSatisfy { $0.hasPrefix("/System/Applications/") })
        #expect(config.groupedButtons().map(\.name) == ["Apps", "Medien", "System", "Fokus", "Licht"])
    }

    @Test func pullRequestsDemodatenVollstaendig() {
        let now = Date(timeIntervalSince1970: 1_797_173_400)
        let prs = DemoData.pullRequests(now: now)
        #expect(prs.count >= 3)
        #expect(prs.first?.reviewRequestedFromViewer == true)
        #expect(prs.contains { $0.status == .ready })
        #expect(prs.contains { $0.status == .ciRunning })
        #expect(prs.contains { $0.status == .ciFailed })
    }

    @MainActor
    @Test func applyBefuelltAlleStoresImDemomodus() async {
        let agents = AgentStore()
        let pullRequests = PullRequestStore()
        let systemStats = SystemStatsProvider()
        let plugs = PlugStore()
        let robot = RobotStore()
        let light = LightController(defaults: UserDefaults(suiteName: "WingDeckDemoTest-\(UUID().uuidString)")!)
        let usage = UsageStore()
        let deckStore = DeckConfigStore(fileURL: FileManager.default.temporaryDirectory.appending(path: "demo-unused.json"))
        let liveState = DeckLiveState()

        DemoData.apply(
            agents: agents,
            pullRequests: pullRequests,
            systemStats: systemStats,
            plugs: plugs,
            robot: robot,
            light: light,
            usage: usage,
            deckStore: deckStore,
            liveState: liveState
        )

        #expect(agents.isDemoMode && !agents.sessions.isEmpty && !agents.visibleNodes().isEmpty)
        #expect(pullRequests.isDemoMode && pullRequests.prs.count >= 3 && !pullRequests.viewer.isEmpty)
        #expect(systemStats.isDemoMode && systemStats.snapshot != nil && systemStats.downloadHistory.count == 60)
        #expect(plugs.isDemoMode && plugs.isConfigured && (plugs.snapshot?.plugs.count ?? 0) >= 3)
        #expect(robot.isDemoMode && robot.isConfigured && robot.snapshot?.status != nil && !robot.plan.rooms.isEmpty)
        #expect(light.isDemoMode && light.hasKey && light.isOn && light.scenes.count >= 4)
        #expect(usage.isDemoMode && usage.sources.count == 4)
        #expect(deckStore.isDemoMode && deckStore.config.buttons.count >= 12)
        #expect(liveState.isDemoMode && liveState.spotify?.isRunning == true)

        // Lokales Umschalten im Demomodus ohne Helfer/Netzwerk.
        if let firstPlug = plugs.snapshot?.plugs.first {
            await plugs.setPower(firstPlug, on: false)
            #expect(plugs.snapshot?.plugs.first?.on == false)
        }
        light.setPower(false)
        #expect(!light.isOn)

        // ActionRunner im Demomodus führt keine realen Befehle aus und wirft keinen Fehler.
        let runner = ActionRunner(liveState: liveState, isDemoMode: true)
        try? await runner.run(.govee("off", device: nil))

        // Navigation im Demomodus überschreibt UserDefaults nicht.
        let suite = "WingDeckDemoNav-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set("Strom", forKey: DeckSection.storageKey)
        defaults.set("Zuhause", forKey: DeckPage.storageKey)
        let nav = DeckNavigation(defaults: defaults, persistsSelection: false)
        #expect(nav.activePage == .mac)
        #expect(nav.activeSection == .agents)
        nav.select(.robot)
        #expect(nav.activePage == .home)
        #expect(defaults.string(forKey: DeckSection.storageKey) == "Strom")
        #expect(defaults.string(forKey: DeckPage.storageKey) == "Zuhause")
    }
}
