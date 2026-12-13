//
//  DeckSection.swift
//  WingDeck
//
//  Abschnitte des scrollenden Widget-Feeds, Persistenz und Ermittlung aus der Scrollposition.
//

import CoreGraphics
import Foundation
import Observation

/// Die sieben Abschnitte des Dashboards in ihrer festen Reihenfolge von oben nach unten.
nonisolated enum DeckSection: String, CaseIterable, Identifiable, Sendable, Hashable {
    case agents = "Agenten"
    case system = "System"
    case power = "Strom"
    case robot = "Roborock"
    case light = "Licht"
    case usage = "KI"
    case actions = "Aktionen"

    /// Bisheriger UserDefaults-Schlüssel, damit gemerkte Auswahl erhalten bleibt.
    static let storageKey = "selectedPage"

    var id: Self { self }

    /// Kurztitel in der schwebenden Leiste oben.
    var title: String { rawValue }

    /// Überschrift des Abschnitts im Feed.
    var heading: String {
        switch self {
        case .usage: "KI-Limits"
        default: rawValue
        }
    }

    var symbol: String {
        switch self {
        case .agents: "person.3.sequence.fill"
        case .system: "gauge.with.dots.needle.67percent"
        case .power: "bolt.fill"
        case .robot: "robotic.vacuum.fill"
        case .light: "lightbulb.fill"
        case .usage: "sparkles"
        case .actions: "square.grid.2x2.fill"
        }
    }

    /// Abschnitt 1…7 für die globalen Hotkeys ⌃⌥⌘1–7.
    init?(number: Int) {
        let sections = Self.allCases
        guard number >= 1, number <= sections.count else { return nil }
        self = sections[number - 1]
    }

    /// Bildet sowohl aktuelle deutsche als auch frühere englische Rohwerte (Actions/Light/AI) ab.
    init?(storedValue: String) {
        if let direct = Self(rawValue: storedValue) {
            self = direct
            return
        }
        switch storedValue {
        case "Actions": self = .actions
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
        threshold: CGFloat = 200,
        isAtBottom: Bool = false
    ) -> DeckSection {
        let ordered = Self.allCases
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

/// Gemeinsamer Navigationszustand für die schwebende Leiste und globale Hotkeys ⌃⌥⌘1–7.
@Observable
final class DeckNavigation {
    static let shared = DeckNavigation()

    /// Eine gezielte Sprung-Anforderung (Leisten-Tipp oder Hotkey), eindeutig identifiziert per Token.
    struct ScrollRequest: Equatable {
        let section: DeckSection
        let token: UUID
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

    init(defaults: UserDefaults = .standard, persistsSelection: Bool = !DemoMode.isEnabled()) {
        self.defaults = defaults
        self.persistsSelection = persistsSelection
        if persistsSelection {
            let stored = defaults.string(forKey: DeckSection.storageKey)
            self.activeSection = stored.flatMap(DeckSection.init(storedValue:)) ?? .agents
        } else {
            self.activeSection = .agents
        }
    }

    /// Springt per Leiste oder Hotkey zum gewünschten Abschnitt.
    func select(_ section: DeckSection) {
        activeSection = section
        scrollRequest = ScrollRequest(section: section, token: UUID())
    }

    /// Übernimmt den beim Scrollen ermittelten Abschnitt ohne erneutes Scrollen auszulösen.
    func updateFromScroll(_ section: DeckSection) {
        if activeSection != section {
            activeSection = section
        }
    }
}
