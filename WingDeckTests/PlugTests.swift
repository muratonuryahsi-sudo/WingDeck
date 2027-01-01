//
//  PlugTests.swift
//  WingDeckTests
//

import Foundation
import Testing
@testable import WingDeck

struct PlugTests {
    static let sample = """
    {"updated_at": 1797173418.0, "interval": 10, "plugs": [
      {"id": "abc", "name": "Onur Bütün Sistem", "online": true, "on": true, "power_w": 57.0,
       "voltage_v": 227.1, "current_a": 0.379, "ip": "10.0.0.5", "today_kwh": 0.25,
       "yesterday_kwh": 1.2, "month_kwh": 3.5, "total_kwh": 3.5, "since": "2026-12-13T15",
       "days": [{"day": "2026-12-13", "kwh": 0.25}], "hours": [{"hour": "2026-12-13T15", "kwh": 0.1}]},
      {"id": "def", "name": "tv", "online": false, "on": null, "power_w": null, "voltage_v": null,
       "current_a": null, "today_kwh": 0, "yesterday_kwh": 0, "month_kwh": 0, "total_kwh": 0,
       "since": null, "days": [], "error": "timeout"}
    ]}
    """

    @Test func dekodiertHelferDatei() throws {
        let snapshot = try PlugSnapshot.decode(Data(Self.sample.utf8))
        #expect(snapshot.interval == 10)
        #expect(snapshot.plugs.count == 2)
        let system = snapshot.plugs[0]
        #expect(system.powerW == 57)
        #expect(system.monthKwh == 3.5)
        #expect(system.kind == .system)
        #expect(snapshot.plugs[1].on == nil)
        #expect(snapshot.plugs[1].error == "timeout")
    }

    @Test func monateFehlenBeiAltemHelfer() throws {
        #expect(try PlugSnapshot.decode(Data(Self.sample.utf8)).months == nil)
    }

    @Test func dekodiertMonate() throws {
        let json = """
        {"updated_at": 1, "interval": 10, "plugs": [], "months": [
          {"month": "2026-12", "kwh": 1.5, "since": "2026-12-13T15", "days": 17, "hours": 234,
           "possible_hours": 441, "plugs": [{"id": "a", "kwh": 1.0}, {"id": "b", "kwh": 0.5}]}]}
        """
        let month = try #require(try PlugSnapshot.decode(Data(json.utf8)).months?.first)
        #expect(month.plugs.map(\.kwh) == [1, 0.5])
        #expect(PlugMath.measuredLabel(month) == "ab 13.12. · Messwerte in 234 von 441 Std.")
    }

    private static func month(_ key: String, _ kwh: Double) -> PlugMonth {
        PlugMonth(month: key, kwh: kwh, since: key + "-01T00", days: 1, hours: 1, possibleHours: 1, plugs: [])
    }

    @Test func kostenUeberJahreswechsel() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2027, month: 1, day: 31, hour: 12))!
        let costs = PlugMath.monthCosts(
            [Self.month("2026-11", 3), Self.month("2026-12", 32), Self.month("2027-01", 2)],
            now: now, calendar: calendar)
        #expect(costs.currentKey == "2027-01")
        #expect(costs.previousKey == "2026-12")
        #expect(costs.current?.kwh == 2)
        #expect(costs.previous?.kwh == 32)
        #expect(costs.totalKwh == 37)
        #expect(costs.since == "2026-11-01T00")
    }

    @Test func fehlenderVormonatWirdNichtDurchAelterenErsetzt() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        // 31. März: der Vormonat ist Februar, nicht der 3. März.
        let now = calendar.date(from: DateComponents(year: 2027, month: 3, day: 31, hour: 12))!
        let costs = PlugMath.monthCosts([Self.month("2027-01", 5)], now: now, calendar: calendar)
        #expect(costs.previousKey == "2027-02")
        #expect(costs.current == nil)
        #expect(costs.previous == nil)
        #expect(costs.totalKwh == 5)
    }

    @Test func monatsnamen() {
        #expect(PlugMath.monthLabel("2026-12") == "Dezember 2026")
        #expect(PlugMath.monthLabel("2027-03") == "März 2027")
        #expect(PlugMath.monthLabel("kaputt") == "kaputt")
        #expect(PlugMath.sinceDateLabel("2026-12-13T15") == "13.12.2026")
    }

    @Test func eigenerNameHatVorrang() throws {
        var plug = try PlugSnapshot.decode(Data(Self.sample.utf8)).plugs[0]
        #expect(plug.title == "Onur Bütün Sistem")
        plug.customName = "Schreibtisch"
        #expect(plug.title == "Schreibtisch")
        // Warnung und Symbol richten sich weiter nach dem Namen aus Smart Life.
        #expect(plug.kind == .system)
    }

    @Test func namenSpeichernUndLaden() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "plug-names-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(PlugNames.load(from: url).isEmpty)
        try PlugNames.save(["a": "Kühlschrank", "b": "  "], to: url)
        #expect(PlugNames.load(from: url) == ["a": "Kühlschrank"])
        let backup = url.appendingPathExtension("bak")
        defer { try? FileManager.default.removeItem(at: backup) }
        try Data("kaputt".utf8).write(to: url)
        try PlugNames.save(["a": "Neu"], to: url)
        #expect(try String(contentsOf: backup, encoding: .utf8) == "kaputt")
        #expect(PlugNames.load(from: url) == ["a": "Neu"])
        #expect(PlugNames.cleaned("  TV & PS5 ") == "TV & PS5")
    }

    @MainActor
    @Test func umbenennenUndZuruecksetzen() throws {
        let store = PlugStore()
        store.applyDemo(snapshot: try PlugSnapshot.decode(Data(Self.sample.utf8)))
        store.rename("def", to: " Fernseher ")
        #expect(store.snapshot?.plugs[1].title == "Fernseher")
        store.rename("def", to: " ")
        #expect(store.snapshot?.plugs[1].title == "tv")
        #expect(store.names.isEmpty)
    }

    @Test func artNachName() {
        #expect(PlugKind(name: "buzdolabı") == .fridge)
        #expect(PlugKind(name: "Kühlschrank") == .fridge)
        #expect(PlugKind(name: "Onur Bütün Sistem") == .system)
        #expect(PlugKind(name: "tv") == .normal)
        #expect(PlugKind(name: "tv+ps5+roborock") == .strip)
    }

    @Test func mehrfachsteckdoseNachPlusGetrennt() throws {
        var snapshot = try PlugSnapshot.decode(Data(Self.sample.utf8))
        #expect(snapshot.plugs[1].devices.isEmpty)
        #expect(snapshot.plugs[1].title == "tv")
        let json = Self.sample.replacingOccurrences(of: #""name": "tv""#, with: #""name": "tv+ps5 + roborock ""#)
        snapshot = try PlugSnapshot.decode(Data(json.utf8))
        #expect(snapshot.plugs[1].devices == ["tv", "ps5", "roborock"])
        #expect(snapshot.plugs[1].title == "tv · ps5 · roborock")
    }

    @Test func kostenUndHochrechnung() {
        #expect(PlugMath.cost(kwh: 2, price: 0.35) == 0.7)
        #expect(PlugMath.cost(kwh: -1, price: 0.35) == 0)
        // 100 W rund um die Uhr: 72 kWh in 30 Tagen.
        #expect(abs(PlugMath.monthlyProjection(watts: 100, price: 0.5) - 36) < 0.0001)
    }

    @Test func veraltetNachDreiDurchlaeufen() {
        let now = Date(timeIntervalSince1970: 1000)
        #expect(!PlugMath.isStale(updatedAt: now.addingTimeInterval(-25), now: now, interval: 10))
        #expect(PlugMath.isStale(updatedAt: now.addingTimeInterval(-31), now: now, interval: 10))
        #expect(!PlugMath.isStale(updatedAt: now.addingTimeInterval(-50), now: now, interval: 20))
    }

    @Test func deutscheFormate() {
        #expect(PlugMath.energy(0.25) == "250 Wh")
        #expect(PlugMath.energy(1.5) == "1,50 kWh")
        #expect(PlugMath.watts(57) == "57,0 W")
        #expect(PlugMath.euro(1.5).contains("1,50"))
        #expect(PlugMath.dayLabel("2026-12-13") == "13.12.")
        #expect(PlugMath.sinceLabel("2026-12-13T15") == "13.12., 15 Uhr")
    }

    @Test func letzteSiebenTageSummiertAlleSteckdosen() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 12))!

        let plugA = PlugReading(
            id: "a", name: "Schreibtisch", online: true, on: true, powerW: 120,
            voltageV: 230, currentA: 0.5, todayKwh: 1.0, yesterdayKwh: 2.0, monthKwh: 10, totalKwh: 20,
            since: nil,
            days: [
                .init(day: "2026-12-11", kwh: 2.0),
                .init(day: "2026-12-12", kwh: 3.0),
                .init(day: "2026-12-13", kwh: 1.0),
            ],
            error: nil
        )
        let plugB = PlugReading(
            id: "b", name: "Kühlschrank", online: true, on: true, powerW: 80,
            voltageV: 230, currentA: 0.3, todayKwh: 1.0, yesterdayKwh: 1.0, monthKwh: 8, totalKwh: 15,
            since: nil,
            days: [
                .init(day: "2026-12-12", kwh: 1.0),
                .init(day: "2026-12-13", kwh: 1.0),
            ],
            error: nil
        )

        let sevenDays = PlugMath.lastSevenDaysCosts(plugs: [plugA, plugB], price: 0.40, now: now, calendar: calendar)
        #expect(sevenDays.count == 7)
        #expect(sevenDays.first?.day == "2026-12-07")
        #expect(sevenDays.last?.day == "2026-12-13")
        #expect(sevenDays.last?.isToday == true)
        #expect(sevenDays.last?.weekday == "So")
        // 2026-12-12: (3 + 1) * 0.40 = 1.60 €
        #expect(abs((sevenDays[5].cost) - 1.60) < 0.0001)
        // 2026-12-13: (1 + 1) * 0.40 = 0.80 €
        #expect(abs((sevenDays[6].cost) - 0.80) < 0.0001)
        // Durchschnitt über die 3 Tage mit Messwerten: (0.80 + 1.60 + 0.80) / 3 = 1.0667
        #expect(abs(PlugMath.averageDailyCost(sevenDays) - (3.20 / 3.0)) < 0.0001)
    }
}
