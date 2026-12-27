//
//  StudyModels.swift
//  WingDeck
//
//  Lernfortschritt der eigenen Lernseite: Fächer, Tagesplan, einzelne Versuche und die Regeln dazu.
//  Der Wiederholungsplan muss mit der Lernseite übereinstimmen, sonst zeigen beide andere Termine.
//

import Foundation

/// Ein Fach mit Klausurtermin (`themen.json`).
nonisolated struct StudyCourse: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let kurz: String
    let titel: String
    /// Ortszeit ohne Zeitzone, z. B. `2027-02-03T09:00`.
    let klausur: String
    let hinweis: String?
    let themen: [StudyTopic]
}

nonisolated struct StudyTopic: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let titel: String
    /// Ungefähre Punkte in der Klausur, Grundlage der Gewichtung.
    let punkte: Double?
    let fertig: Bool
    let hinweis: String?
    /// Schlüssel der Fragetypen, z. B. `anleihen/kurs`.
    let typen: [String]
}

/// Ein Tag im Lernplan (`plan.json`).
nonisolated struct StudyDay: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case work = "arbeit", block, free = "frei", project = "planspiel", exam = "klausur", other

        init(from decoder: Decoder) throws {
            self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
        }

        var title: String {
            switch self {
            case .work: "Arbeit"
            case .block: "Lernblock"
            case .free: "Frei"
            case .project: "Planspiel"
            case .exam: "Klausur / Probe"
            case .other: "Sonstiges"
            }
        }
    }

    /// `JJJJ-MM-TT`
    let tag: String
    let art: Kind
    let text: String
}

/// Ein Versuch oder eine Markierung. Schlüssel `a`: Fragetyp, `probe/…`, `punkte` oder `tag/<Datum>`.
nonisolated struct StudyEntry: Codable, Equatable, Sendable {
    let t: Int64
    let a: String
    let r: Int
    var k: String?
    var p: Double?
    var m: Double?
    var g: String?

    var key: String { "\(t)|\(a)" }
    var date: Date { Date(timeIntervalSince1970: Double(t) / 1000) }
    /// Beantwortete Aufgabe (keine Markierung, keine ganze Probe).
    var isExercise: Bool { a.contains("/") && !a.hasPrefix("tag/") && !a.hasPrefix("probe/") }
}

nonisolated enum StudyMath {
    enum TypeState: Equatable {
        case new
        case wrong(due: Date)
        case learning(days: Int, due: Date?)
        /// An mindestens drei getrennten Tagen ohne Hilfe richtig.
        case solid(due: Date?)

        var due: Date? {
            switch self {
            case .new: nil
            case .wrong(let due): due
            case .learning(_, let due), .solid(let due): due
            }
        }
    }

    struct Progress: Equatable {
        var solid = 0, learning = 0, wrong = 0, new = 0
        var total: Int { solid + learning + wrong + new }
        /// Sitzt zählt ganz, in Arbeit halb.
        var score: Double { total == 0 ? 0 : (Double(solid) + 0.5 * Double(learning)) / Double(total) }
    }

    enum Pace: Equatable {
        case notStarted, onTrack, behind(open: Int)
    }

    struct Slot: Equatable, Identifiable {
        let tag: String
        let date: Date
        let day: StudyDay?
        var id: String { tag }
    }

    // MARK: - Datum

    static func date(_ text: String, calendar: Calendar = .current) -> Date? {
        let numbers = text.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
        guard numbers.count >= 3 else { return nil }
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2],
                                                  hour: numbers.count > 3 ? numbers[3] : 0,
                                                  minute: numbers.count > 4 ? numbers[4] : 0))
    }

    static func tag(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func daysUntil(_ exam: String, now: Date, calendar: Calendar = .current) -> Int? {
        guard let exam = date(exam, calendar: calendar) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: exam)).day
    }

    private static func day(_ date: Date, plus days: Int, _ calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date)) ?? date
    }

    // MARK: - Wiederholungsplan

    /// Abstände nach 1, 2 und 3 richtigen Tagen.
    private static let gaps = [2, 7, 14]

    static func state(of type: String, in entries: [StudyEntry], exam: Date, now: Date,
                      calendar: Calendar = .current) -> TypeState {
        state(tries: entries.filter { $0.a == type }, exam: exam, calendar: calendar)
    }

    private static func state(tries: [StudyEntry], exam: Date, calendar: Calendar) -> TypeState {
        let tries = tries.sorted { $0.t < $1.t }
        guard let last = tries.last else { return .new }
        var days = 0
        var lastDay = Date.distantPast
        for attempt in tries {
            let day = calendar.startOfDay(for: attempt.date)
            if attempt.r != 1 {
                days = 0
            } else if days == 0 || day > lastDay {
                days += 1
                lastDay = day
            }
        }
        guard last.r == 1 else { return .wrong(due: day(last.date, plus: 1, calendar)) }
        // Schlussrunde: In der letzten Woche kommt jeder Typ noch einmal dran.
        let final = day(exam, plus: -7, calendar)
        let due: Date?
        if calendar.startOfDay(for: last.date) >= final {
            due = nil
        } else if days > gaps.count {
            due = final
        } else {
            due = min(day(lastDay, plus: gaps[days - 1], calendar), max(final, day(lastDay, plus: 1, calendar)))
        }
        return days >= 3 ? .solid(due: due) : .learning(days: days, due: due)
    }

    private static func states(_ types: [String], of course: StudyCourse, entries: [StudyEntry],
                               calendar: Calendar) -> [TypeState] {
        guard let exam = date(course.klausur, calendar: calendar) else { return [] }
        let byType = Dictionary(grouping: entries, by: \.a)
        return types.map { state(tries: byType[$0] ?? [], exam: exam, calendar: calendar) }
    }

    static func dueCount(_ course: StudyCourse, entries: [StudyEntry], now: Date, calendar: Calendar = .current) -> Int {
        // Nach der Klausur ist nichts mehr zu wiederholen.
        guard let left = daysUntil(course.klausur, now: now, calendar: calendar), left >= 0 else { return 0 }
        return states(course.themen.flatMap(\.typen), of: course, entries: entries, calendar: calendar)
            .count { ($0.due ?? .distantFuture) <= now }
    }

    // MARK: - Stand

    static func progress(_ topic: StudyTopic, of course: StudyCourse, entries: [StudyEntry], now: Date,
                         calendar: Calendar = .current) -> Progress {
        states(topic.typen, of: course, entries: entries, calendar: calendar).reduce(into: Progress()) { result, state in
            switch state {
            case .new: result.new += 1
            case .wrong: result.wrong += 1
            case .learning: result.learning += 1
            case .solid: result.solid += 1
            }
        }
    }

    /// Anteil der Klausurpunkte, die sitzen. Noch nicht vorbereitete Themen zählen als null.
    static func readiness(_ course: StudyCourse, entries: [StudyEntry], now: Date, calendar: Calendar = .current) -> Double? {
        let weights = course.themen.map { $0.punkte ?? 1 }
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        return zip(course.themen, weights).reduce(0) { sum, item in
            sum + progress(item.0, of: course, entries: entries, now: now, calendar: calendar).score * item.1
        } / total
    }

    static func accuracy(_ entries: [StudyEntry], days: Int = 7, now: Date,
                         calendar: Calendar = .current) -> (right: Int, total: Int) {
        let start = day(now, plus: 1 - days, calendar)
        let recent = entries.filter { $0.isExercise && $0.date >= start && $0.date <= now }
        return (recent.count { $0.r == 1 }, recent.count)
    }

    /// Aufgaben je Tag, ältester zuerst, heute zuletzt.
    static func activity(_ entries: [StudyEntry], days: Int, now: Date, calendar: Calendar = .current) -> [Int] {
        let counts = Dictionary(grouping: entries.filter(\.isExercise), by: { calendar.startOfDay(for: $0.date) }).mapValues(\.count)
        return (0..<days).map { counts[day(now, plus: $0 - days + 1, calendar)] ?? 0 }
    }

    static func causes(_ entries: [StudyEntry]) -> [(title: String, count: Int)] {
        let titles = ["y": "Methode unbekannt", "f": "Formel oder Tage", "h": "Rechnen", "o": "Frage falsch gelesen"]
        return Dictionary(grouping: entries.compactMap(\.g), by: { $0 })
            .compactMap { key, all in titles[key].map { ($0, all.count) } }
            .sorted { ($0.1, $1.0) > ($1.1, $0.0) }
    }

    /// Klausurproben, neueste zuerst.
    static func mocks(_ entries: [StudyEntry]) -> [(date: Date, points: Double, of: Double)] {
        entries.filter { $0.a.hasPrefix("probe/") }.sorted { $0.t > $1.t }.compactMap { entry in
            guard let points = entry.p, let maximum = entry.m, maximum > 0 else { return nil }
            return (entry.date, points, maximum)
        }
    }

    // MARK: - Tagesplan

    static func isDone(_ tag: String, in entries: [StudyEntry]) -> Bool {
        entries.filter { $0.a == "tag/\(tag)" }.max { $0.t < $1.t }?.r == 1
    }

    /// Offene Lerntage vor heute. Arbeitstage zählen nicht, dort steht nur kurze Wiederholung an.
    static func pace(_ plan: [StudyDay], entries: [StudyEntry], now: Date, calendar: Calendar = .current) -> Pace {
        let today = tag(now, calendar: calendar)
        let past = plan.filter { $0.tag < today && !$0.text.isEmpty && [.block, .project, .exam].contains($0.art) }
        guard !past.isEmpty else { return .notStarted }
        let open = past.count { !isDone($0.tag, in: entries) }
        return open == 0 ? .onTrack : .behind(open: open)
    }

    /// Montag bis Sonntag, auch wenn der Plan dort Lücken hat.
    static func week(containing date: Date, plan: [StudyDay], calendar: Calendar = .current) -> [Slot] {
        let weekday = calendar.component(.weekday, from: date)
        let days = Dictionary(plan.map { ($0.tag, $0) }, uniquingKeysWith: { first, _ in first })
        return (0..<7).map { index in
            let date = day(date, plus: index - (weekday + 5) % 7, calendar)
            let tag = tag(date, calendar: calendar)
            return Slot(tag: tag, date: date, day: days[tag])
        }
    }

    // MARK: - Abgleich

    /// Vereinigung beider Stände; ein nachgetragener Fehlergrund ergänzt den vorhandenen Eintrag.
    static func merge(_ first: [StudyEntry], _ second: [StudyEntry]) -> [StudyEntry] {
        var result = Dictionary(first.map { ($0.key, $0) }, uniquingKeysWith: { old, _ in old })
        for entry in second {
            if let known = result[entry.key] {
                if known.g == nil { result[entry.key]?.g = entry.g }
            } else {
                result[entry.key] = entry
            }
        }
        return result.values.sorted { ($0.t, $0.a) < ($1.t, $1.a) }
    }

    /// Einträge, die dem Server fehlen oder dort noch keinen Fehlergrund haben.
    static func missing(from server: [StudyEntry], in local: [StudyEntry]) -> [StudyEntry] {
        let known = Dictionary(merge([], server).map { ($0.key, $0) }, uniquingKeysWith: { old, _ in old })
        return local.filter { entry in
            guard let there = known[entry.key] else { return true }
            return there.g == nil && entry.g != nil
        }
    }
}
