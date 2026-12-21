//
//  DeckConfig.swift
//  WingDeck
//
//  Modell der Stream-Deck-Tasten im Abschnitt „Deck“, gespeichert als JSON.
//

import Foundation

/// Systemweite Medientasten (`NX_KEYTYPE_*` über `NSEvent.EventType.systemDefined`, Subtype 8).
nonisolated enum MediaCommand: String, Equatable, Sendable, CaseIterable {
    case playpause
    case next
    case previous
    case volumeup
    case volumedown
    case mute

    /// `NX_KEYTYPE_*`-Konstante aus IOKit/hidsystem/ev_keymap.h.
    var keyType: Int32 {
        switch self {
        case .playpause: 16   // NX_KEYTYPE_PLAY
        case .next: 17        // NX_KEYTYPE_NEXT
        case .previous: 18    // NX_KEYTYPE_PREVIOUS
        case .volumeup: 0     // NX_KEYTYPE_SOUND_UP
        case .volumedown: 1   // NX_KEYTYPE_SOUND_DOWN
        case .mute: 7         // NX_KEYTYPE_MUTE
        }
    }

    init?(parsing text: String) {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        switch normalized {
        case "playpause", "play": self = .playpause
        case "next": self = .next
        case "previous", "prev": self = .previous
        case "volumeup", "volup": self = .volumeup
        case "volumedown", "voldown": self = .volumedown
        case "mute": self = .mute
        default: return nil
        }
    }
}

/// Eingebaute macOS-Systemaktionen für den Deck-Abschnitt.
nonisolated enum SystemCommand: String, Equatable, Sendable, CaseIterable {
    case lock
    case displaysleep
    case darkmode
    case micmute
    case screenshot

    init?(parsing text: String) {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
        self.init(rawValue: normalized)
    }
}

/// Was eine Taste auslöst. JSON-Form: `{ "type": "app", "value": "com.apple.dt.Xcode" }`.
nonisolated enum DeckAction: Equatable, Sendable, Codable {
    /// App öffnen: Bundle-ID, App-Name (in /Applications) oder Pfad zur .app.
    case app(String)
    /// Datei oder Ordner öffnen, `~` wird aufgelöst.
    case open(String)
    case url(String)
    /// Apple-Kurzbefehl über `shortcuts run`.
    case shortcut(String)
    /// Shell-Befehl über `zsh -lc`.
    case script(String)
    /// Tastenkombination wie `cmd+shift+4`, siehe `KeyCombo`.
    case keys(String)
    /// Govee-Leuchte über LAN: `on`, `off`, `toggle`, `brightness:40`. `device` optional (IP, ID oder SKU).
    case govee(String, device: String?)
    /// Medientaste: `playpause`, `next`, `previous`, `volumeup`, `volumedown`, `mute`.
    case media(String)
    /// Systemaktion: `lock`, `displaysleep`, `darkmode`, `micmute`, `screenshot`.
    case system(String)
    /// Countdown-Timer in Minuten (z. B. `"25"`).
    case timer(String)

    private enum CodingKeys: String, CodingKey { case type, value, device }
    private enum Kind: String, Codable { case app, open, url, shortcut, script, keys, govee, media, system, timer }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let value = try container.decode(String.self, forKey: .value)
        switch try container.decode(Kind.self, forKey: .type) {
        case .app: self = .app(value)
        case .open: self = .open(value)
        case .url: self = .url(value)
        case .shortcut: self = .shortcut(value)
        case .script: self = .script(value)
        case .keys: self = .keys(value)
        case .govee: self = .govee(value, device: try container.decodeIfPresent(String.self, forKey: .device))
        case .media: self = .media(value)
        case .system: self = .system(value)
        case .timer: self = .timer(value)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let (kind, value): (Kind, String) = switch self {
        case .app(let v): (.app, v)
        case .open(let v): (.open, v)
        case .url(let v): (.url, v)
        case .shortcut(let v): (.shortcut, v)
        case .script(let v): (.script, v)
        case .keys(let v): (.keys, v)
        case .govee(let v, _): (.govee, v)
        case .media(let v): (.media, v)
        case .system(let v): (.system, v)
        case .timer(let v): (.timer, v)
        }
        try container.encode(kind, forKey: .type)
        try container.encode(value, forKey: .value)
        if case .govee(_, let device?) = self {
            try container.encode(device, forKey: .device)
        }
    }

    /// Standardgruppe, falls eine Taste kein eigenes `group`-Feld setzt.
    var defaultGroup: String {
        switch self {
        case .app: "Apps"
        case .url: "Links"
        case .open: "Ordner"
        case .media: "Medien"
        case .govee: "Licht"
        case .shortcut, .script, .keys, .system, .timer: "System"
        }
    }

    /// Ob die Aktion die macOS-Bedienungshilfen-Freigabe benötigt.
    var needsAccessibility: Bool {
        switch self {
        case .keys, .media:
            return true
        case .system(let value):
            let command = SystemCommand(parsing: value)
            return command == .screenshot || command == .lock
        case .app, .open, .url, .shortcut, .script, .govee, .timer:
            return false
        }
    }
}

nonisolated struct DeckButton: Equatable, Sendable, Codable {
    var title: String
    /// SF-Symbol-Name, optional.
    var symbol: String?
    /// Farbname: blue, green, orange, red, purple, pink, teal, yellow, gray.
    var color: String?
    /// Optionale Gruppenüberschrift (z. B. „Fokus“); sonst aus `action` abgeleitet.
    var group: String?
    /// Optionaler Pfad zu eigener Bilddatei oder App-Name/Bundle-ID für das Tasten-Icon.
    var icon: String?
    var action: DeckAction

    init(
        title: String,
        symbol: String? = nil,
        color: String? = nil,
        group: String? = nil,
        icon: String? = nil,
        action: DeckAction
    ) {
        self.title = title
        self.symbol = symbol
        self.color = color
        self.group = group
        self.icon = icon
        self.action = action
    }

    /// Effektive Gruppe der Taste (explizites `group`-Feld oder Ableitung aus dem Aktionstyp).
    var resolvedGroup: String {
        if let group {
            let trimmed = group.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return action.defaultGroup
    }

    /// Stabile Kennung für Timer-Tasten.
    var timerKey: String {
        if case .timer(let value) = action {
            return "\(title)|\(value)"
        }
        return title
    }
}

/// Eine benannte Gruppe von Tasten für eine Stream-Deck-Gruppenkarte.
nonisolated struct DeckButtonGroup: Identifiable, Equatable, Sendable {
    let name: String
    let buttons: [DeckButton]

    var id: String { name }
}

nonisolated struct DeckConfig: Equatable, Sendable, Codable {
    var version: Int = 1
    var buttons: [DeckButton]

    /// `keys`-, `media`- sowie tastenbasierte `system`-Aktionen brauchen die Bedienungshilfen-Freigabe.
    var needsAccessibility: Bool {
        buttons.contains { $0.action.needsAccessibility }
    }

    /// Gruppiert alle Tasten nach `resolvedGroup` unter Beibehaltung der ersten Vorkommensreihenfolge.
    func groupedButtons() -> [DeckButtonGroup] {
        var order: [String] = []
        var buckets: [String: [DeckButton]] = [:]
        for button in buttons {
            let name = button.resolvedGroup
            if buckets[name] == nil {
                order.append(name)
                buckets[name] = []
            }
            buckets[name, default: []].append(button)
        }
        return order.map { DeckButtonGroup(name: $0, buttons: buckets[$0] ?? []) }
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return encoder
    }

    /// Neutrale Standardbelegung; wird beim ersten Start als deck.json geschrieben.
    static let `default` = DeckConfig(buttons: [
        // Apps
        DeckButton(title: "Xcode", symbol: "hammer.fill", color: "blue", action: .app("com.apple.dt.Xcode")),
        DeckButton(title: "Claude", symbol: "sparkles", color: "orange", action: .app("Claude")),
        DeckButton(title: "Chrome", symbol: "globe", color: "green", action: .app("Google Chrome")),
        DeckButton(title: "Obsidian", symbol: "brain.head.profile", color: "purple", action: .app("Obsidian")),
        DeckButton(title: "Spotify", symbol: "music.note", color: "green", action: .app("Spotify")),
        DeckButton(title: "Figma", symbol: "paintbrush.pointed.fill", color: "pink", action: .app("Figma")),

        // Medien
        DeckButton(title: "Zurück", symbol: "backward.fill", color: "purple", action: .media("previous")),
        DeckButton(title: "Play/Pause", symbol: "playpause.fill", color: "green", action: .media("playpause")),
        DeckButton(title: "Weiter", symbol: "forward.fill", color: "purple", action: .media("next")),
        DeckButton(title: "Leiser", symbol: "speaker.wave.1.fill", color: "blue", action: .media("volumedown")),
        DeckButton(title: "Lauter", symbol: "speaker.wave.3.fill", color: "blue", action: .media("volumeup")),
        DeckButton(title: "Stumm", symbol: "speaker.slash.fill", color: "red", action: .media("mute")),

        // System
        DeckButton(title: "Mikro stumm", symbol: "mic.fill", color: "red", action: .system("micmute")),
        DeckButton(title: "Dunkelmodus", symbol: "circle.lefthalf.filled", color: "purple", action: .system("darkmode")),
        DeckButton(title: "Sperren", symbol: "lock.fill", color: "blue", action: .system("lock")),
        DeckButton(title: "Displays aus", symbol: "display", color: "gray", action: .system("displaysleep")),
        DeckButton(title: "Screenshot", symbol: "camera.viewfinder", color: "pink", action: .system("screenshot")),

        // Fokus
        DeckButton(title: "Pomodoro 25", symbol: "timer", color: "orange", group: "Fokus", action: .timer("25")),
        DeckButton(title: "Pause 5", symbol: "cup.and.saucer.fill", color: "teal", group: "Fokus", action: .timer("5")),

        // Links
        DeckButton(title: "GitHub", symbol: "chevron.left.forwardslash.chevron.right", color: "gray", action: .url("https://github.com")),

        // Ordner
        DeckButton(title: "workspace", symbol: "folder.fill", color: "teal", action: .open("~/workspace")),

        // Licht
        DeckButton(title: "Licht an", symbol: "lightbulb.max.fill", color: "yellow", action: .govee("on", device: nil)),
        DeckButton(title: "Licht aus", symbol: "lightbulb.slash", color: "gray", action: .govee("off", device: nil)),
    ])
}

extension DeckConfig {
    func positions(in group: String) -> [Int] {
        buttons.indices.filter { buttons[$0].resolvedGroup == group }
    }

    /// Die Zielposition ist die endgültige Position innerhalb der Gruppe.
    /// Bei gemischter JSON-Reihenfolge bleiben die Plätze anderer Gruppen unverändert.
    mutating func place(_ source: Int, in group: String, at position: Int) -> Int {
        guard buttons.indices.contains(source), !group.isEmpty else { return source }
        let sameGroup = buttons[source].resolvedGroup == group
        let count = positions(in: group).count
        guard position >= 0, position < count + (sameGroup ? 0 : 1) else { return source }
        let index = sameGroup ? source : assign(source, to: group)
        let slots = positions(in: group)
        guard let start = slots.firstIndex(of: index), start != position else { return index }
        let step = start < position ? 1 : -1
        for offset in stride(from: start, to: position, by: step) {
            buttons.swapAt(slots[offset], slots[offset + step])
        }
        return slots[position]
    }

    mutating func assign(_ index: Int, to group: String) -> Int {
        let name = group.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != buttons[index].resolvedGroup else { return index }
        var item = buttons.remove(at: index)
        item.group = name
        buttons.append(item)
        return buttons.count - 1
    }

    static func webLink(_ input: String) -> DeckButton? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let site = DeckWebsite.named(text)
        let explicit = text.contains("://")
        let address = explicit ? text : "https://" + (site?.host ?? text)
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        guard explicit || host == "localhost" || host.contains(":") ||
                (host.contains(".") && !host.hasPrefix(".") && !host.hasSuffix(".") && !host.contains("..")) else { return nil }
        return DeckButton(title: site?.name ?? DeckWebsite.homepage(text)?.name ?? host, symbol: "globe", color: "blue", action: .url(url.absoluteString))
    }
}
