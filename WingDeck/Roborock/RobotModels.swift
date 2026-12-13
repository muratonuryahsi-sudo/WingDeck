//
//  RobotModels.swift
//  WingDeck
//
//  Roborock-Seite: Format von roborock-live.json und Anzeigeregeln.
//

import Foundation

/// Was der Helfer (scripts/roborock/wingdeck-roborock.py) regelmäßig schreibt.
nonisolated struct RobotSnapshot: Decodable, Sendable, Equatable {
    let updatedAt: Double
    let interval: Double
    let name: String?
    let model: String?
    let status: RobotStatus?
    let rooms: [RobotRoom]?
    let options: RobotOptions?
    let consumables: [RobotConsumable]?
    let summary: RobotSummary?
    let records: [RobotRecord]?
    let error: String?

    var updatedDate: Date { Date(timeIntervalSince1970: updatedAt) }

    static func decode(_ data: Data) throws -> RobotSnapshot {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(RobotSnapshot.self, from: data)
    }
}

nonisolated struct RobotStatus: Decodable, Sendable, Equatable {
    let state: String?
    let battery: Int?
    /// Sekunden der aktuellen bzw. letzten Reinigung.
    let cleanTime: Int?
    let cleanAreaM2: Double?
    let error: String?
    let inCleaning: Bool
    let inReturning: Bool
    let dockState: String?
    let washStatus: Int?
    let dryStatus: Int?
    /// Aktuelle Einstellungen: vacuum/vac_and_mop/mop, Saugstärke, Wassermenge, Wischroute.
    let mode: String?
    let fan: String?
    let water: String?
    let route: String?

    var isBusy: Bool { inCleaning || inReturning }
    var isDrying: Bool { (dryStatus ?? 0) > 0 }
}

nonisolated struct RobotConsumable: Decodable, Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    let used: Double
    let life: Double
    /// "s" = Betriebssekunden, "x" = Anzahl Durchgänge.
    let unit: String

    /// Verbrauchter Anteil der Lebensdauer (1 = fällig).
    var wear: Double { life > 0 ? used / life : 0 }
    var isDue: Bool { wear >= 1 }

    /// "noch 12 h", "noch 77 ×" oder "seit 21 h überfällig".
    var remainingText: String {
        let rest = life - used
        let isTime = unit == "s"
        let value = isTime ? abs(rest) / 3600 : abs(rest)
        let text = isTime ? "\(Int(value.rounded())) h" : "\(Int(value.rounded())) ×"
        return rest >= 0 ? "noch \(text)" : "seit \(text) überfällig"
    }
}

nonisolated struct RobotRoom: Decodable, Sendable, Equatable, Identifiable {
    let id: Int
    let name: String
}

/// Auswahl, die der Roboter kennt (Sonder- und Eigenmodi filtert der Helfer heraus).
nonisolated struct RobotOptions: Decodable, Sendable, Equatable {
    let modes: [String]
    let fan: [String]
    let water: [String]
    let route: [String]
}

/// Eine Reinigung, wie sie auf der Seite zusammengestellt wird.
nonisolated struct RobotCleanPlan: Sendable, Equatable {
    /// Leer = ganze Wohnung.
    var rooms: Set<Int> = []
    var mode = "vac_and_mop"
    var fan = "balanced"
    var water = "medium"
    var route = "standard"
    var repeats = 1

    var vacuums: Bool { mode != "mop" }
    var mops: Bool { mode != "vacuum" }

    /// Argumente für `wingdeck-roborock.py clean`; nur was zum Modus passt.
    var arguments: [String] {
        var args = ["clean", "--mode", mode]
        if !rooms.isEmpty {
            args += ["--rooms", rooms.sorted().map(String.init).joined(separator: ","), "--repeat", String(repeats)]
        }
        if vacuums { args += ["--fan", fan] }
        if mops { args += ["--water", water, "--route", route] }
        return args
    }

    /// Übernimmt die aktuellen Einstellungen des Roboters, soweit sie auswählbar sind.
    static func from(_ status: RobotStatus?, options: RobotOptions?) -> RobotCleanPlan {
        var plan = RobotCleanPlan()
        guard let options else { return plan }
        func pick(_ value: String?, _ list: [String], _ fallback: String) -> String {
            if let value, list.contains(value) { return value }
            return list.contains(fallback) ? fallback : (list.first ?? fallback)
        }
        plan.mode = pick(status?.mode, options.modes, plan.mode)
        plan.fan = pick(status?.fan, options.fan, plan.fan)
        plan.water = pick(status?.water, options.water, plan.water)
        plan.route = pick(status?.route, options.route, plan.route)
        return plan
    }

    /// Lesbare Zusammenfassung für Bestätigungen, z. B. „Wohnzimmer, Küche · Saugen & Wischen · Ausgewogen“.
    static func describe(_ plan: RobotCleanPlan, rooms: [RobotRoom]) -> String {
        let names = rooms.filter { plan.rooms.contains($0.id) }.map(\.name)
        var parts = [
            names.isEmpty ? "Ganze Wohnung" : names.joined(separator: ", ") + (plan.repeats > 1 ? " (\(plan.repeats)×)" : ""),
            RobotText.option(plan.mode),
        ]
        if plan.vacuums { parts.append("Saugen \(RobotText.option(plan.fan))") }
        if plan.mops { parts.append("Wasser \(RobotText.option(plan.water)), \(RobotText.option(plan.route))") }
        return parts.joined(separator: " · ")
    }
}

nonisolated struct RobotSummary: Decodable, Sendable, Equatable {
    let count: Int?
    let hours: Double?
    let areaM2: Double?
    let dustCollections: Int?
}

nonisolated struct RobotRecord: Decodable, Sendable, Equatable, Identifiable {
    let begin: Double
    let duration: Int
    let areaM2: Double
    let complete: Bool
    let error: Int
    let type: String?

    var id: Double { begin }
    var beginDate: Date { Date(timeIntervalSince1970: begin) }
}

/// Befehle, die der Helfer kennt.
nonisolated enum RobotCommand: String, Sendable {
    case start, pause, dock

    var title: String {
        switch self {
        case .start: "Starten"
        case .pause: "Pause"
        case .dock: "Zur Station"
        }
    }

    var symbol: String {
        switch self {
        case .start: "play.fill"
        case .pause: "pause.fill"
        case .dock: "house.fill"
        }
    }
}

nonisolated enum RobotText {
    /// Deutsche Bezeichnung für die Zustände aus python-roborock (RoborockStateCode).
    static func state(_ state: String?) -> String {
        switch state {
        case "charging": "Lädt"
        case "charging_complete": "Voll geladen"
        case "idle": "Bereit"
        case "cleaning", "robot_status_mopping", "clean_mop_cleaning", "clean_mop_mopping": "Reinigt"
        case "segment_cleaning", "segment_mopping", "segment_clean_mop_cleaning", "segment_clean_mop_mopping": "Reinigt Räume"
        case "zoned_cleaning", "zoned_mopping", "zoned_clean_mop_cleaning", "zoned_clean_mop_mopping": "Reinigt Zone"
        case "spot_cleaning": "Punktreinigung"
        case "returning_home", "docking": "Fährt zur Station"
        case "paused": "Pausiert"
        case "emptying_the_bin": "Station saugt ab"
        case "washing_the_mop", "washing_the_mop_2", "back_to_dock_washing_duster": "Wäscht Mopp"
        case "going_to_wash_the_mop": "Fährt zum Moppwaschen"
        case "air_drying_stopping": "Trocknung endet"
        case "error": "Fehler"
        case "charging_problem": "Ladeproblem"
        case "charger_disconnected": "Nicht in der Station"
        case "updating": "Aktualisiert"
        case "mapping": "Kartiert"
        case "going_to_target": "Fährt zum Ziel"
        case "device_offline": "Offline"
        case nil: "Unbekannt"
        case let other?: other.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Deutsche Bezeichnung für Modus, Saugstärke, Wassermenge und Route.
    static func option(_ option: String) -> String {
        switch option {
        case "vacuum": "Saugen"
        case "vac_and_mop": "Saugen & Wischen"
        case "mop": "Wischen"
        case "quiet": "Leise"
        case "balanced": "Ausgewogen"
        case "turbo": "Turbo"
        case "max": "Max"
        case "max_plus": "Max+"
        case "low": "Wenig"
        case "medium": "Mittel"
        case "high": "Viel"
        case "standard": "Standard"
        case "deep": "Gründlich"
        case "deep_plus": "Gründlich+"
        case "fast": "Schnell"
        default: option.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// 4115 s → "1 h 8 min", 900 s → "15 min".
    static func duration(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    static func area(_ m2: Double) -> String {
        m2.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(0...1))) + " m²"
    }

    /// Daten gelten als veraltet, wenn drei Durchläufe (mindestens 60 s) fehlen.
    static func isStale(updatedAt: Date, now: Date, interval: Double) -> Bool {
        now.timeIntervalSince(updatedAt) > max(60, interval * 3)
    }
}
