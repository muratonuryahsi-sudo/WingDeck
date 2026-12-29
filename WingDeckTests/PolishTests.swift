//
//  PolishTests.swift
//  WingDeckTests
//
//  Tests für Widget-Raster, Abschnitts-Navigation, Hotkey-Zuordnung und Scrollposition.
//

import CoreGraphics
import Foundation
import Testing
@testable import WingDeck

struct WidgetGridTests {
    @Test func querformatVierSpaltenUndMockupMasse() {
        let grid = WidgetGrid(containerWidth: 1000, orientation: .landscape)
        #expect(grid.columns == 4)
        #expect(grid.margin == 40)
        #expect(grid.spacing == 20)
        #expect(grid.columnWidth == 215)
        #expect(grid.cornerRadius == 24)
        #expect(grid.frame(for: .small) == CGSize(width: 215, height: 215))
        #expect(grid.frame(for: .medium) == CGSize(width: 450, height: 215))
        #expect(grid.frame(for: .large) == CGSize(width: 450, height: 450))
    }

    @Test func hochformatZweiSpaltenUndMediumVolleBreite() {
        let grid = WidgetGrid(containerWidth: 540, orientation: .portrait)
        #expect(grid.columns == 2)
        #expect(grid.margin == 24)
        #expect(grid.spacing == 16)
        // (540 - 48 - 16) / 2 = 238
        #expect(grid.columnWidth == 238)
        #expect(grid.frame(for: .small) == CGSize(width: 238, height: 215))
        #expect(grid.frame(for: .medium) == CGSize(width: grid.contentWidth, height: 215))
        #expect(grid.frame(for: .large) == CGSize(width: grid.contentWidth, height: 446))
    }

    @Test func eckenradiusProportionalZurSpaltenbreite() {
        let sidecar = WidgetGrid(containerWidth: 1324, orientation: .landscape)
        #expect(sidecar.columnWidth == 296)
        #expect(sidecar.cornerRadius == 30)
        // Breite Spalten ergeben flachere Karten statt großer Quadrate.
        #expect(sidecar.rowHeight < sidecar.columnWidth)
        #expect(WidgetGrid(containerWidth: 1080, orientation: .portrait).rowHeight == 232)
    }
}

struct DeckSectionTests {
    @Test func reihenfolgeUndDeutscheTitel() {
        #expect(DeckSection.allCases == [.agents, .pulls, .system, .usage, .actions, .light, .robot, .power,
                                             .studyToday, .studyPlan, .studyProgress, .localSites])
        #expect(DeckSection.allCases.map(\.title) == ["Agenten", "PRs", "System", "KI", "Deck", "Licht", "Roborock", "Strom",
                                                            "Heute", "Plan", "Fortschritt", "Lokal"])
    }

    @Test func hotkeyNummerZuAbschnitt() {
        #expect(DeckSection(number: 1) == .agents)
        #expect(DeckSection(number: 2) == .pulls)
        #expect(DeckSection(number: 3) == .system)
        #expect(DeckSection(number: 4) == .usage)
        #expect(DeckSection(number: 5) == .actions)
        #expect(DeckSection(number: 6) == .light)
        #expect(DeckSection(number: 7) == .robot)
        #expect(DeckSection(number: 8) == .power)
        #expect(DeckSection(number: 0) == nil)
        #expect(DeckSection(number: 13) == nil)
    }

    @Test func alteUndNeueGespeicherteWerteAbbilden() {
        #expect(DeckSection(storedValue: "Agenten") == .agents)
        #expect(DeckSection(storedValue: "PRs") == .pulls)
        #expect(DeckSection(storedValue: "Pull Requests") == .pulls)
        #expect(DeckSection(storedValue: "System") == .system)
        #expect(DeckSection(storedValue: "Strom") == .power)
        #expect(DeckSection(storedValue: "Roborock") == .robot)
        #expect(DeckSection(storedValue: "Licht") == .light)
        #expect(DeckSection(storedValue: "Light") == .light)
        #expect(DeckSection(storedValue: "KI") == .usage)
        #expect(DeckSection(storedValue: "AI") == .usage)
        #expect(DeckSection(storedValue: "Aktionen") == .actions)
        #expect(DeckSection(storedValue: "Actions") == .actions)
        #expect(DeckSection(storedValue: "Unbekannt") == nil)
    }

    @Test func abschnittAusScrollposition() {
        // Ganz oben: nur Agenten liegt oberhalb der Schwelle.
        let top: [DeckSection: CGFloat] = [
            .agents: 76, .system: 350, .power: 630, .robot: 910, .light: 1190, .usage: 1470, .actions: 1750,
        ]
        #expect(DeckSection.activeSection(positions: top, threshold: 200) == .agents)

        // Strom-Titel oben angekommen.
        let atPower: [DeckSection: CGFloat] = [
            .agents: -480, .system: -200, .power: 80, .robot: 360, .light: 640, .usage: 920, .actions: 1200,
        ]
        #expect(DeckSection.activeSection(positions: atPower, threshold: 200) == .power)

        // Zuhause-Seite: mehrere Titel über der Schwelle, letzter in Dokumentreihenfolge gewinnt.
        let home = DeckPage.home.sections
        let atRobot: [DeckSection: CGFloat] = [.light: -300, .robot: 120, .power: 500]
        #expect(DeckSection.activeSection(positions: atRobot, in: home, threshold: 200) == .robot)

        // Ganz unten angekommen, obwohl letzter Abschnitt kurz ist.
        #expect(DeckSection.activeSection(positions: atRobot, in: home, threshold: 200, isAtBottom: true) == .power)

        // Über den Anfang hinaus gezogen: Fallback auf ersten Abschnitt.
        let overscrolled: [DeckSection: CGFloat] = [.agents: 260, .system: 540]
        #expect(DeckSection.activeSection(positions: overscrolled, threshold: 200) == .agents)
    }

    @MainActor
    @Test func navigationMerktAbschnittInUserDefaults() {
        let suite = "WingDeckTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set("AI", forKey: DeckSection.storageKey)

        let nav = DeckNavigation(defaults: defaults)
        #expect(nav.activeSection == .usage)

        nav.select(.robot)
        #expect(nav.activeSection == .robot)
        #expect(nav.scrollRequest?.section == .robot)
        #expect(defaults.string(forKey: DeckSection.storageKey) == "Roborock")

        nav.updateFromScroll(.light)
        #expect(nav.activeSection == .light)
        #expect(defaults.string(forKey: DeckSection.storageKey) == "Licht")
    }
}
