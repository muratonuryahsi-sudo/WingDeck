//
//  Navigation.swift
//  WingDeck
//
//  Blättern per Ziehen und Scroll-Gesten, globale Tastenkürzel.
//

import AppKit
import SwiftUI
import Carbon.HIToolbox

extension DeckPage {
    /// Schlüssel der gespeicherten Auswahl.
    static let storageKey = "selectedPage"

    /// Seite 1…n aus der Leiste, z. B. für ⌃⌥⌘1.
    init?(number: Int) {
        let pages = Self.allCases
        guard number >= 1, number <= pages.count else { return nil }
        self = pages[pages.index(pages.startIndex, offsetBy: number - 1)]
    }

    /// Nachbarseite ohne Umlauf.
    func moved(by step: Int) -> DeckPage {
        let pages = Array(Self.allCases)
        guard let index = pages.firstIndex(of: self) else { return self }
        return pages[min(max(index + step, 0), pages.count - 1)]
    }

    /// Gewählte Seite; läuft über das gemeinsame Pager-Modell, damit jeder Wechsel gleitet.
    static var current: DeckPage {
        get { PagerModel.shared.page }
        set { PagerModel.shared.page = newValue }
    }
}

/// Rechenregeln für das Blättern wie auf dem iPhone-Homescreen.
nonisolated enum PagerMath {
    /// Zielseite nach dem Loslassen: Weiter, wenn ein Viertel der Breite gezogen wurde oder der
    /// Schwung (vorhergesagtes Ende) mehr als eine halbe Breite trägt. Höchstens eine Seite pro Geste.
    static func target(index: Int, count: Int, translation: Double, predicted: Double, width: Double) -> Int {
        guard width > 0, count > 0 else { return index }
        var step = 0
        if translation < -width * 0.25 || predicted < -width * 0.5 { step = 1 }
        if translation > width * 0.25 || predicted > width * 0.5 { step = -1 }
        return min(max(index + step, 0), count - 1)
    }

    /// Richtung einer Geste nach den ersten Millimetern: nil = noch offen, true = waagerecht (blättern),
    /// false = senkrecht (Liste scrollen). Leicht zugunsten von waagerecht, weil Finger selten exakt
    /// waagerecht wischen; klar senkrechte Bewegungen bleiben beim Scrollen.
    static func isHorizontal(dx: Double, dy: Double, minimumDistance: Double = 6) -> Bool? {
        guard (dx * dx + dy * dy).squareRoot() >= minimumDistance else { return nil }
        return abs(dx) >= 0.8 * abs(dy)
    }

    /// Versatz beim Ziehen; über die erste/letzte Seite hinaus nur gedämpft (Gummiband).
    static func dragOffset(_ translation: Double, index: Int, count: Int) -> Double {
        let pastStart = index == 0 && translation > 0
        let pastEnd = index == count - 1 && translation < 0
        return pastStart || pastEnd ? translation * 0.3 : translation
    }
}

/// Gemeinsamer Zustand des Blätterns: gewählte Seite und Versatz während einer Geste.
/// Ziehen mit der Maus/dem Finger (DragGesture) und Scroll-Gesten (Trackpad, Sidecar) laufen beide
/// hierüber, damit sich jede Geste gleich anfühlt.
@Observable
final class PagerModel {
    static let shared = PagerModel()
    static let spring = Animation.spring(response: 0.36, dampingFraction: 0.86)

    var page: DeckPage {
        didSet { UserDefaults.standard.set(page.rawValue, forKey: DeckPage.storageKey) }
    }
    /// Versatz der Seiten, solange eine waagerechte Geste läuft.
    private(set) var offset: CGFloat = 0

    @ObservationIgnored var width: CGFloat = 0
    @ObservationIgnored private var horizontal: Bool?
    @ObservationIgnored private var scrolled = CGSize.zero
    @ObservationIgnored private var lastScrollDX: CGFloat = 0
    @ObservationIgnored private(set) var swallowsMomentum = false

    init() {
        page = UserDefaults.standard.string(forKey: DeckPage.storageKey).flatMap(DeckPage.init(rawValue:)) ?? .system
    }

    // MARK: Geste

    func begin() {
        horizontal = nil
        scrolled = .zero
        lastScrollDX = 0
        swallowsMomentum = false
    }

    /// Zwischenstand der Geste (Gesamtweg seit Beginn). Gibt true zurück, solange die Geste
    /// dem Blättern gehört oder noch unentschieden ist.
    @discardableResult
    func move(translation: CGSize) -> Bool {
        if horizontal == nil {
            horizontal = PagerMath.isHorizontal(dx: translation.width, dy: translation.height)
        }
        guard let horizontal else { return true }
        guard horizontal else { return false }
        let index = DeckPage.allCases.firstIndex(of: page) ?? 0
        offset = PagerMath.dragOffset(translation.width, index: index, count: DeckPage.allCases.count)
        return true
    }

    /// Ende der Geste: zur Zielseite federn oder zurück.
    @discardableResult
    func end(translation: CGFloat, predicted: CGFloat) -> Bool {
        defer { horizontal = nil }
        guard horizontal == true else {
            if offset != 0 { withAnimation(Self.spring) { offset = 0 } }
            return false
        }
        let pages = DeckPage.allCases
        let index = pages.firstIndex(of: page) ?? 0
        let target = PagerMath.target(index: index, count: pages.count,
                                      translation: translation, predicted: predicted, width: width)
        withAnimation(Self.spring) {
            page = pages[target]
            offset = 0
        }
        return true
    }

    // MARK: Ziehen (DragGesture liefert den Gesamtweg)

    @ObservationIgnored private var dragging = false

    func drag(translation: CGSize) {
        if !dragging { begin(); dragging = true }
        move(translation: translation)
    }

    func dragEnded(translation: CGFloat, predicted: CGFloat) {
        dragging = false
        end(translation: translation, predicted: predicted)
    }

    // MARK: Scroll-Gesten (Zwischenschritte statt Gesamtweg)

    func scroll(dx: CGFloat, dy: CGFloat) -> Bool {
        scrolled.width += dx
        scrolled.height += dy
        lastScrollDX = dx
        return move(translation: scrolled)
    }

    func scrollEnded() -> Bool {
        // Schwung aus dem letzten Schritt hochrechnen (ein Schritt ≈ ein Bildschirm-Frame).
        let consumed = end(translation: scrolled.width, predicted: scrolled.width + lastScrollDX * 12)
        swallowsMomentum = consumed
        return consumed
    }
}

/// Lauscht auf Scroll-Gesten im Deck-Fenster. Waagerechte Gesten bewegen die Seiten und werden
/// verschluckt, damit die Listen darunter nicht gleichzeitig nach oben/unten wandern.
final class SwipePager {
    private var monitor: Any?

    func install(on window: NSWindow) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak window] event in
            guard let self, event.window === window else { return event }
            return self.handle(event) ? nil : event
        }
    }

    /// true = Ereignis gehört dem Blättern.
    private func handle(_ event: NSEvent) -> Bool {
        // Nur echte Gesten (Trackpad, Sidecar), keine Mausrad-Klicks.
        guard event.hasPreciseScrollingDeltas else { return false }
        let pager = PagerModel.shared
        if event.momentumPhase != [] { return pager.swallowsMomentum }
        if event.phase.contains(.began) { pager.begin() }
        if event.phase.contains(.began) || event.phase.contains(.changed) {
            var dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            // Fingerrichtung: bei „natürlichem“ Scrollen entsprechen die Deltas schon der Bewegung.
            if !event.isDirectionInvertedFromDevice { dx = -dx; dy = -dy }
            return pager.scroll(dx: dx, dy: dy)
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            return pager.scrollEnded()
        }
        return false
    }
}

/// Globale Tastenkürzel über die Carbon-Hotkey-API (braucht keine Bedienungshilfen-Freigabe).
final class GlobalHotKeys {
    struct Shortcut {
        let keyCode: Int
        let title: String
        let action: () -> Void
    }

    static let modifierSymbols = "⌃⌥⌘"
    private static let modifiers = UInt32(controlKey | optionKey | cmdKey)

    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var actions: [UInt32: () -> Void] = [:]

    func register(_ shortcuts: [Shortcut]) {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let hotKeys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKeys.actions[id.id]?() }
            return noErr
        }, 1, &spec, context, &handler)

        for (index, shortcut) in shortcuts.enumerated() {
            let id = EventHotKeyID(signature: OSType(0x5744_4B59), id: UInt32(index + 1)) // 'WDKY'
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(shortcut.keyCode), Self.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr,
               let ref {
                refs.append(ref)
                actions[id.id] = shortcut.action
            }
        }
    }

    /// Für die Anzeige in den Einstellungen.
    static let descriptions: [(String, String)] = [
        ("\(modifierSymbols)W", "Deck zeigen/verbergen"),
        ("\(modifierSymbols)→", "Auf nächsten Bildschirm"),
        ("\(modifierSymbols)1 … \(DeckPage.allCases.count)", "Seite wählen"),
        ("Zwei Finger wischen", "Vorige/nächste Seite"),
    ]
}
