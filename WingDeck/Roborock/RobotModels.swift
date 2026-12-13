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
