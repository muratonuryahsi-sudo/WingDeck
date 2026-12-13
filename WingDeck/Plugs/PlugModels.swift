//
//  PlugModels.swift
//  WingDeck
//
//  Strom-Seite: Format von plugs-live.json und Rechenregeln für Verbrauch und Kosten.
//

import Foundation

/// Was der Hintergrund-Helfer (scripts/plugs/wingdeck-plugs.py) alle 10 s schreibt.
nonisolated struct PlugSnapshot: Decodable, Sendable, Equatable {
    /// Unix-Sekunden des letzten Durchlaufs.
    let updatedAt: Double
    let interval: Double
    var plugs: [PlugReading]

    var updatedDate: Date { Date(timeIntervalSince1970: updatedAt) }

    static func decode(_ data: Data) throws -> PlugSnapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(PlugSnapshot.self, from: data)
    }
}

/// Eine Steckdose: aktueller Messwert plus aufsummierter Verbrauch.
nonisolated struct PlugReading: Decodable, Identifiable, Sendable, Equatable {
    struct Day: Decodable, Sendable, Equatable, Identifiable {
        let day: String
        let kwh: Double
        var id: String { day }
    }

    let id: String
    let name: String
    let online: Bool
    var on: Bool?
    let powerW: Double?
    let voltageV: Double?
    let currentA: Double?
    let todayKwh: Double
    let yesterdayKwh: Double
    let monthKwh: Double
    let totalKwh: Double
    /// Erste gezählte Stunde ("2026-12-13T15"), solange noch nichts gezählt wurde nil.
    let since: String?
    let days: [Day]
    let error: String?

    var kind: PlugKind { PlugKind(name: name) }

    /// Geräte an einer Mehrfachsteckdose, in der Smart-Life-App mit „+“ getrennt benannt
    /// („tv+ps5+roborock“). Bei einem einzelnen Namen leer.
    var devices: [String] { PlugKind.devices(in: name) }

    /// Anzeigename: bei Mehrfachsteckdosen „tv · ps5 · …“.
    var title: String {
        let parts = devices
        return parts.isEmpty ? name.trimmingCharacters(in: .whitespaces) : parts.joined(separator: " · ")
    }
}

/// Steckdosen, deren Abschalten mehr als ein Gerät trifft, bekommen eine deutlichere Warnung.
nonisolated enum PlugKind: Equatable, Sendable {
    case system, fridge, strip, normal

    init(name: String) {
        let lower = name.lowercased()
        if lower.contains("sistem") || lower.contains("system") || lower.contains("setup") {
            self = .system
        } else if lower.contains("buzdolab") || lower.contains("kühlschrank") || lower.contains("fridge") {
            self = .fridge
        } else if !Self.devices(in: name).isEmpty {
            self = .strip
        } else {
            self = .normal
        }
    }

    static func devices(in name: String) -> [String] {
        let parts = name.split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.count > 1 ? parts : []
    }

    var symbol: String {
        switch self {
        case .system: "desktopcomputer"
        case .fridge: "refrigerator.fill"
        case .strip: "poweroutlet.strip.fill"
        case .normal: "powerplug.fill"
        }
    }

    /// Text für die Sicherheitsabfrage vor dem Ausschalten.
    var offWarning: String {
        switch self {
        case .system:
            "Mac-Netzteil, Docking-Station und Monitore verlieren sofort Strom. Das Deck verschwindet " +
            "mit den Monitoren; wieder einschalten geht dann über die Smart-Life-App."
        case .fridge:
            "Der Kühlschrank kühlt nicht mehr, bis du ihn wieder einschaltest."
        case .strip:
            "Die ganze Mehrfachsteckdose geht aus. Konsolen und Computer vorher herunterfahren."
        case .normal:
            "Alles, was an dieser Steckdose hängt, geht aus."
        }
    }
}

nonisolated enum PlugMath {
    static func cost(kwh: Double, price: Double) -> Double { max(0, kwh) * max(0, price) }

    /// Kosten für 30 Tage, wenn die aktuelle Leistung durchläuft.
    static func monthlyProjection(watts: Double, price: Double) -> Double {
        cost(kwh: max(0, watts) / 1000 * 24 * 30, price: price)
    }

    /// Daten gelten als veraltet, wenn drei Durchläufe (mindestens 30 s) fehlen.
    static func isStale(updatedAt: Date, now: Date, interval: Double) -> Bool {
        now.timeIntervalSince(updatedAt) > max(30, interval * 3)
    }

    private static let german = Locale(identifier: "de_DE")

    static func euro(_ value: Double) -> String {
        value.formatted(.currency(code: "EUR").locale(german).precision(.fractionLength(2)))
    }

    /// Unter 1 kWh in Wh, sonst kWh mit zwei Nachkommastellen.
    static func energy(_ kwh: Double) -> String {
        if kwh < 1 {
            return "\(Int((kwh * 1000).rounded())) Wh"
        }
        return kwh.formatted(.number.locale(german).precision(.fractionLength(2))) + " kWh"
    }

    static func watts(_ value: Double) -> String {
        value.formatted(.number.locale(german).precision(.fractionLength(1))) + " W"
    }

    /// "2026-12-13" → "13.12."
    static func dayLabel(_ day: String) -> String {
        let parts = day.split(separator: "-")
        guard parts.count == 3 else { return day }
        return "\(parts[2]).\(parts[1])."
    }

    /// "2026-12-13T15" → "13.12., 15 Uhr"
    static func sinceLabel(_ hour: String) -> String {
        let parts = hour.split(separator: "T")
        guard parts.count == 2 else { return hour }
        return "\(dayLabel(String(parts[0]))), \(parts[1]) Uhr"
    }

    /// Gerundeter Euro-Betrag ohne Nachkommastellen für kompakte Prognosen („41 €“).
    static func wholeEuro(_ value: Double) -> String {
        value.formatted(.currency(code: "EUR").locale(german).precision(.fractionLength(0)))
    }

    /// Ein Tag im 7-Tage-Stromdiagramm.
    struct DailyCost: Identifiable, Equatable, Sendable {
        let day: String
        let weekday: String
        let cost: Double
        let isToday: Bool
        var id: String { day }
    }

    /// Summiert die Tageswerte (`days`) aller Steckdosen der letzten 7 Kalendertage und rechnet sie in Euro um.
    static func lastSevenDaysCosts(
        plugs: [PlugReading],
        price: Double,
        now: Date = Date(),
        calendar: Calendar = Self.germanCalendar
    ) -> [DailyCost] {
        var kwhByDay: [String: Double] = [:]
        for plug in plugs {
            for entry in plug.days {
                kwhByDay[entry.day, default: 0] += max(0, entry.kwh)
            }
        }

        let startOfToday = calendar.startOfDay(for: now)
        let weekdays = ["So", "Mo", "Di", "Mi", "Do", "Fr", "Sa"]
        return (-6...0).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: startOfToday) else { return nil }
            let components = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
            guard let year = components.year,
                  let month = components.month,
                  let day = components.day,
                  let weekday = components.weekday else { return nil }
            let key = String(format: "%04d-%02d-%02d", year, month, day)
            let label = weekdays[(weekday - 1) % 7]
            let kwh = kwhByDay[key] ?? 0
            return DailyCost(day: key, weekday: label, cost: cost(kwh: kwh, price: price), isToday: offset == 0)
        }
    }

    /// Durchschnitt der Tageskosten über die Tage mit Messwerten (oder 0, falls alle leer).
    static func averageDailyCost(_ days: [DailyCost]) -> Double {
        let nonZero = days.filter { $0.cost > 0 }
        guard !nonZero.isEmpty else { return 0 }
        return nonZero.reduce(0) { $0 + $1.cost } / Double(nonZero.count)
    }

    private static var germanCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = german
        return cal
    }
}


/// Lastprofil einer Steckdose: ordnet die aktuelle Leistung einer Stufe zu.
/// JSON (`plug-profiles.json`): `{ "Name": [ {"label": "Standby", "max": 15}, {"label": "Desktop", "max": 220}, {"label": "Spielen"} ] }`
/// Stufen aufsteigend; die letzte ohne `max` gilt für alles darüber.
nonisolated struct PlugLoadProfile: Equatable, Sendable, Codable {
    struct Level: Equatable, Sendable, Codable {
        let label: String
        let max: Double?
    }

    let levels: [Level]

    func label(forWatts watts: Double) -> String? {
        levels.first { level in level.max.map { watts <= $0 } ?? true }?.label
    }

    static func parse(_ data: Data) -> [String: PlugLoadProfile] {
        guard let raw = try? JSONDecoder().decode([String: [Level]].self, from: data) else { return [:] }
        return raw.mapValues { PlugLoadProfile(levels: $0) }
    }

    static func load(from url: URL) -> [String: PlugLoadProfile] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return parse(data)
    }
}
