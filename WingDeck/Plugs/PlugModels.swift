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
    /// Alle gezählten Monate, ältester zuerst. Nil, solange noch ein älterer Helfer schreibt.
    var months: [PlugMonth]? = nil

    var updatedDate: Date { Date(timeIntervalSince1970: updatedAt) }

    static func decode(_ data: Data) throws -> PlugSnapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(PlugSnapshot.self, from: data)
    }
}

/// Verbrauch eines Kalendermonats über alle Steckdosen.
nonisolated struct PlugMonth: Decodable, Identifiable, Sendable, Equatable {
    struct Share: Decodable, Identifiable, Sendable, Equatable {
        let id: String
        let kwh: Double
    }

    /// "2026-12"
    let month: String
    let kwh: Double
    /// Erste gezählte Stunde des Monats ("2026-12-13T15").
    let since: String
    /// Tage und Stunden mit Messwerten.
    let days: Int
    let hours: Int
    /// Stunden, die seit Zählbeginn bzw. Monatsanfang hätten gezählt werden können.
    let possibleHours: Int
    /// Anteil je Steckdose, größter zuerst.
    let plugs: [Share]

    var id: String { month }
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
    /// Selbst vergebener Name; der Helfer kennt nur den Namen aus der Smart-Life-App.
    var customName: String? = nil

    var kind: PlugKind { PlugKind(name: name) }

    /// Geräte an einer Mehrfachsteckdose, in der Smart-Life-App mit „+“ getrennt benannt
    /// („tv+ps5+roborock“). Bei einem einzelnen Namen leer.
    var devices: [String] { PlugKind.devices(in: name) }

    /// Anzeigename: eigener Name, sonst der aus Smart Life (Mehrfachsteckdosen als „tv · ps5 · …“).
    var title: String {
        if let customName { return customName }
        let parts = devices
        return parts.isEmpty ? name.trimmingCharacters(in: .whitespaces) : parts.joined(separator: " · ")
    }
}

/// Selbst vergebene Steckdosennamen (`plug-names.json`): `{ "<Geräte-ID>": "Kühlschrank" }`.
nonisolated enum PlugNames {
    static func load(from url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let names = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return names.compactMapValues(cleaned)
    }

    static func save(_ names: [String: String], to url: URL) throws {
        // Eine unlesbare Datei nicht überschreiben, sondern beiseitelegen: Die alten Namen bleiben so auffindbar.
        if let old = try? Data(contentsOf: url), (try? JSONDecoder().decode([String: String].self, from: old)) == nil {
            try old.write(to: url.appendingPathExtension("bak"), options: .atomic)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(names).write(to: url, options: .atomic)
    }

    /// Leere Eingaben bedeuten: wieder den Namen aus Smart Life zeigen.
    static func cleaned(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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

    private static let monthNames = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli",
                                     "August", "September", "Oktober", "November", "Dezember"]

    /// "2026-12" → "Dezember 2026"
    static func monthLabel(_ month: String) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let number = Int(parts[1]), (1...12).contains(number) else { return month }
        return "\(monthNames[number - 1]) \(parts[0])"
    }

    /// "2026-12-13T15" → "13.12.2026"
    static func sinceDateLabel(_ hour: String) -> String {
        let day = String(hour.prefix(10))
        return dayLabel(day) + day.prefix(4)
    }

    /// Nennt Stunden mit Messwerten statt eines Zeitanteils: eine Stunde zählt schon ab der ersten Messung.
    static func measuredLabel(_ month: PlugMonth) -> String {
        "ab \(dayLabel(String(month.since.prefix(10)))) · Messwerte in \(month.hours) von \(month.possibleHours) Std."
    }

    /// Dieser Monat, letzter Monat und Summe seit Zählbeginn.
    struct MonthCosts: Equatable, Sendable {
        let currentKey: String
        let previousKey: String
        /// Nil, wenn in dem Monat nichts gemessen wurde.
        let current: PlugMonth?
        let previous: PlugMonth?
        let totalKwh: Double
        let since: String?
    }

    static func monthCosts(
        _ months: [PlugMonth],
        now: Date = Date(),
        calendar: Calendar = Self.germanCalendar
    ) -> MonthCosts {
        let parts = calendar.dateComponents([.year, .month], from: now)
        let year = parts.year ?? 0, month = parts.month ?? 1
        let currentKey = String(format: "%04d-%02d", year, month)
        let previousKey = month == 1
            ? String(format: "%04d-12", year - 1)
            : String(format: "%04d-%02d", year, month - 1)
        return MonthCosts(
            currentKey: currentKey,
            previousKey: previousKey,
            current: months.first { $0.month == currentKey },
            previous: months.first { $0.month == previousKey },
            totalKwh: months.reduce(0) { $0 + max(0, $1.kwh) },
            since: months.map(\.since).min()
        )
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
