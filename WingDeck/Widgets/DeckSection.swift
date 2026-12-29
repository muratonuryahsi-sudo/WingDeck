//
//  DeckSection.swift
//  WingDeck
//
//  Seiten (Mac · Studium · Zuhause · Deck), Abschnitte des scrollenden Widget-Feeds,
//  Persistenz und Ermittlung aus der Scrollposition.
//

import CoreGraphics
import Foundation
import Observation

/// Die Hauptseiten: Computer-Infos („Mac“), Lernplan („Studium“), Smart Home („Zuhause“) und Schnellzugriff („Deck“).
nonisolated enum DeckPage: String, CaseIterable, Identifiable, Sendable, Hashable {
    case mac = "Mac"
    case study = "Studium"
    case home = "Zuhause"
    case deck = "Deck"

    /// UserDefaults-Schlüssel für die zuletzt gewählte Seite.
    static let storageKey = "selectedDeckPage"

    var id: Self { self }

    /// Kurztitel im Segmentschalter der schwebenden Leiste.
    var title: String { rawValue }

    /// SF-Symbol im Segmentschalter.
    var symbol: String {
        switch self {
        case .mac: "laptopcomputer"
        case .study: "graduationcap.fill"
        case .home: "house.fill"
        case .deck: "square.grid.2x2.fill"
        }
    }

    /// Die Abschnitte dieser Seite in fester Reihenfolge von oben nach unten.
    var sections: [DeckSection] {
        switch self {
        case .mac: [.agents, .pulls, .system, .usage, .localSites]
        case .study: [.studyToday, .studyPlan, .studyProgress]
        case .deck: [.actions]
        case .home: [.light, .robot, .power]
        }
    }

    /// Lädt gespeicherte Werte inkl. englischer oder kleingeschriebener Varianten.
    init?(storedValue: String) {
        if let direct = Self(rawValue: storedValue) {
            self = direct
            return
        }
        switch storedValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "mac": self = .mac
        case "studium": self = .study
        case "deck": self = .deck
        case "home", "zuhause": self = .home
        default: return nil
        }
    }
}

/// Die Abschnitte des Dashboards in fester Hotkey-Reihenfolge (Mac 1–4, Deck 5, Zuhause 6–8, Studium 9).
/// Neue Abschnitte kommen ans Ende, damit bestehende Kürzel gleich bleiben.
nonisolated enum DeckSection: String, CaseIterable, Identifiable, Sendable, Hashable {
    case agents = "Agenten"
    case pulls = "PRs"
    case system = "System"
    case usage = "KI"
    case actions = "Deck"
    case light = "Licht"
    case robot = "Roborock"
    case power = "Strom"
    case studyToday = "Heute"
    case studyPlan = "Plan"
    case studyProgress = "Fortschritt"
    case localSites = "Lokal"

    /// Bisheriger UserDefaults-Schlüssel, damit gemerkte Abschnittswahl erhalten bleibt.
    static let storageKey = "selectedPage"

    var id: Self { self }

    /// Zugehörige Hauptseite.
    var page: DeckPage {
        switch self {
        case .agents, .pulls, .system, .usage, .localSites: .mac
        case .actions: .deck
        case .light, .robot, .power: .home
        case .studyToday, .studyPlan, .studyProgress: .study
        }
    }

    /// Kurztitel in der schwebenden Leiste oben.
    var title: String { rawValue }

    /// Überschrift des Abschnitts im Feed.
    var heading: String {
        switch self {
        case .localSites: "Lokale Seiten"
        case .pulls: "Pull Requests"
        case .usage: "KI-Limits"
        default: rawValue
        }
    }

    var symbol: String {
        switch self {
        case .localSites: "globe"
        case .agents: "person.3.sequence.fill"
        case .pulls: "arrow.triangle.pull"
        case .system: "gauge.with.dots.needle.67percent"
        case .usage: "sparkles"
        case .actions: "square.grid.2x2.fill"
        case .light: "lightbulb.fill"
        case .robot: "robotic.vacuum.fill"
        case .power: "bolt.fill"
        case .studyToday: "checklist"
        case .studyPlan: "calendar"
        case .studyProgress: "chart.bar.fill"
        }
    }

    /// Abschnitt zur Nummer; ⌃⌥⌘1–9 decken die ersten neun ab (Mac, Deck, Zuhause, Studium).
    init?(number: Int) {
        let sections = Self.allCases
        guard number >= 1, number <= sections.count else { return nil }
        self = sections[number - 1]
    }

    /// Bildet aktuelle deutsche sowie frühere Rohwerte (Aktionen/Actions/Light/AI) ab.
    init?(storedValue: String) {
        if let direct = Self(rawValue: storedValue) {
            self = direct
            return
        }
        switch storedValue {
        case "Pull Requests", "Pulls": self = .pulls
        case "Aktionen", "Actions": self = .actions
        case "Light": self = .light
        case "AI": self = .usage
        default: return nil
        }
    }

    /// Bestimmt den aktiven Abschnitt anhand der aktuellen Y-Positionen der Abschnittsköpfe im ScrollView.
    /// Gewählt wird der letzte Abschnitt in Dokumentreihenfolge, dessen Kopf die Schwelle nach oben
    /// erreicht oder passiert hat (`minY <= threshold`). Ist der Feed ganz am Ende, gewinnt der letzte
    /// sichtbare Abschnitt.
    static func activeSection(
        positions: [DeckSection: CGFloat],
        in sections: [DeckSection] = Self.allCases,
        threshold: CGFloat = 200,
        isAtBottom: Bool = false
    ) -> DeckSection {
        let ordered = sections.isEmpty ? Self.allCases : sections
        if isAtBottom, let last = ordered.last(where: { positions[$0] != nil }) {
            return last
        }
        var current = ordered.first ?? .agents
        for section in ordered {
            if let y = positions[section], y <= threshold {
                current = section
            }
        }
        return current
    }
}

/// Reine Entscheidung für waagerechtes Seiten-Wischen (Trackpad/Touch über Sidecar).
nonisolated enum PageSwipeDetector {
    /// Mindeststrecke waagerecht in Punkten.
    static let horizontalThreshold: CGFloat = 80
    /// Waagerechte Bewegung muss klar dominieren (`|dx| > |dy| * dominanceFactor`).
    static let dominanceFactor: CGFloat = 1.6

    static func isHorizontalSwipe(_ translation: CGSize) -> Bool {
        abs(translation.width) >= horizontalThreshold
            && abs(translation.width) > abs(translation.height) * dominanceFactor
    }

    /// Gibt die Zielseite zurück, wenn die Geste klar waagerecht über der Schwelle liegt.
    static func targetPage(from current: DeckPage, translation: CGSize) -> DeckPage? {
        guard isHorizontalSwipe(translation) else { return nil }
        let pages = DeckPage.allCases
        guard let index = pages.firstIndex(of: current) else { return nil }
        if translation.width < 0 {
            let next = index + 1
            return next < pages.count ? pages[next] : nil
        } else {
            let previous = index - 1
            return previous >= 0 ? pages[previous] : nil
        }
    }
}

/// Gemeinsamer Navigationszustand für Seitenwechsel, schwebende Leiste und globale Hotkeys ⌃⌥⌘1–9.
@Observable
final class DeckNavigation {
    static let shared = DeckNavigation()

    /// Eine gezielte Sprung-Anforderung (Leisten-Tipp oder Hotkey), eindeutig identifiziert per Token.
    struct ScrollRequest: Equatable {
        let section: DeckSection
        let token: UUID
    }

    private(set) var activePage: DeckPage {
        didSet {
            if persistsSelection, activePage != oldValue {
                defaults.set(activePage.rawValue, forKey: DeckPage.storageKey)
            }
        }
    }

    private(set) var activeSection: DeckSection {
        didSet {
            if persistsSelection, activeSection != oldValue {
                defaults.set(activeSection.rawValue, forKey: DeckSection.storageKey)
            }
        }
    }

    /// Wird gesetzt, wenn der Feed animiert zu einem Abschnitt scrollen soll.
    private(set) var scrollRequest: ScrollRequest?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let persistsSelection: Bool
    @ObservationIgnored private var lastSectionByPage: [DeckPage: DeckSection] = [:]

    init(defaults: UserDefaults = .standard, persistsSelection: Bool = !DemoMode.isEnabled()) {
        self.defaults = defaults
        self.persistsSelection = persistsSelection

        if persistsSelection {
            let storedPage = defaults.string(forKey: DeckPage.storageKey)
                .flatMap(DeckPage.init(storedValue:))
            let storedSection = defaults.string(forKey: DeckSection.storageKey)
                .flatMap(DeckSection.init(storedValue:))

            if storedPage == .mac, storedSection == .actions {
                self.activePage = .deck
                self.activeSection = .actions
            } else if let storedPage {
                self.activePage = storedPage
                if let storedSection, storedSection.page == storedPage {
                    self.activeSection = storedSection
                } else {
                    self.activeSection = storedPage.sections.first ?? .agents
                }
            } else if let storedSection {
                // Bestehende Auswahl vor der Seiten-Aufteilung sauber übernehmen.
                self.activePage = storedSection.page
                self.activeSection = storedSection
            } else {
                self.activePage = .mac
                self.activeSection = .agents
            }
        } else {
            self.activePage = .mac
            self.activeSection = .agents
        }

        lastSectionByPage[activePage] = activeSection
    }

    /// Wechselt die aktive Seite (z. B. über Segmentschalter oder waagerechtes Wischen).
    func selectPage(_ page: DeckPage) {
        guard page != activePage else { return }
        activePage = page
        let target = lastSectionByPage[page] ?? page.sections.first ?? .agents
        activeSection = target
        lastSectionByPage[page] = target
    }

    /// Springt per Leiste oder Hotkey zum gewünschten Abschnitt und wechselt bei Bedarf die Seite.
    func select(_ section: DeckSection) {
        if activePage != section.page {
            activePage = section.page
        }
        activeSection = section
        lastSectionByPage[section.page] = section
        scrollRequest = ScrollRequest(section: section, token: UUID())
    }

    /// Übernimmt den beim Scrollen ermittelten Abschnitt der aktuellen Seite ohne erneutes Scrollen auszulösen.
    func updateFromScroll(_ section: DeckSection) {
        guard section.page == activePage else { return }
        lastSectionByPage[section.page] = section
        if activeSection != section {
            activeSection = section
        }
    }
}
