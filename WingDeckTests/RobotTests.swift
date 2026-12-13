//
//  RobotTests.swift
//  WingDeckTests
//

import Foundation
import Testing
@testable import WingDeck

struct RobotTests {
    static let sample = """
    {"updated_at": 1700000000, "interval": 15, "name": "Testroboter", "model": "roborock.vacuum.test",
     "status": {"state": "charging", "battery": 100, "clean_time": 3600, "clean_area_m2": 50.5, "error": null,
                "in_cleaning": false, "in_returning": false, "dock_state": "full", "wash_status": 0, "dry_status": 1},
     "consumables": [
       {"id": "main_brush_work_time", "title": "Hauptbürste", "used": 1155600, "life": 1080000, "unit": "s"},
       {"id": "side_brush_work_time", "title": "Seitenbürste", "used": 7200, "life": 720000, "unit": "s"},
       {"id": "strainer_work_times", "title": "Sieb der Station", "used": 70, "life": 150, "unit": "x"}],
     "summary": {"count": 100, "hours": 50, "area_m2": 1000, "dust_collections": 80},
     "records": [{"begin": 1700000000, "duration": 3600, "area_m2": 50.5, "complete": true, "error": 0, "type": "all_zone"}],
     "error": null}
    """

    @Test func dekodiertHelferDatei() throws {
        let snapshot = try RobotSnapshot.decode(Data(Self.sample.utf8))
        #expect(snapshot.name == "Testroboter")
        #expect(snapshot.status?.battery == 100)
        #expect(snapshot.status?.isDrying == true)
        #expect(snapshot.status?.isBusy == false)
        #expect(snapshot.summary?.count == 100)
        #expect(snapshot.records?.first?.areaM2 == 50.5)
    }

    @Test func dekodiertVerbindungsfehlerOhneStatus() throws {
        let json = #"{"updated_at": 1, "interval": 30, "status": null, "error": "TimeoutError: x"}"#
        let snapshot = try RobotSnapshot.decode(Data(json.utf8))
        #expect(snapshot.status == nil)
        #expect(snapshot.consumables == nil)
        #expect(snapshot.error == "TimeoutError: x")
    }

    @Test func verbrauchsteileFaelligUndRest() throws {
        let parts = try #require(try RobotSnapshot.decode(Data(Self.sample.utf8)).consumables)
        #expect(parts[0].isDue)
        #expect(parts[0].remainingText == "seit 21 h überfällig")
        #expect(!parts[1].isDue)
        #expect(parts[1].remainingText == "noch 198 h")
        #expect(parts[2].remainingText == "noch 80 ×")
    }

    @Test func zustaendeAufDeutsch() {
        #expect(RobotText.state("charging") == "Lädt")
        #expect(RobotText.state("segment_cleaning") == "Reinigt Räume")
        #expect(RobotText.state(nil) == "Unbekannt")
        #expect(RobotText.state("egg_attack") == "Egg Attack")
    }

    @Test func dauerUndFlaeche() {
        #expect(RobotText.duration(4115) == "1 h 8 min")
        #expect(RobotText.duration(900) == "15 min")
        #expect(RobotText.area(64.3) == "64,3 m²")
        #expect(RobotText.area(12345) == "12.345 m²")
    }
}

struct RobotPlanTests {
    let options = RobotOptions(modes: ["vacuum", "vac_and_mop", "mop"], fan: ["quiet", "balanced", "max"],
                               water: ["low", "medium"], route: ["standard", "deep"])

    @Test func alleRaeumeSaugenUndWischen() {
        let plan = RobotCleanPlan()
        #expect(plan.arguments == ["clean", "--mode", "vac_and_mop", "--fan", "balanced", "--water", "medium", "--route", "standard"])
    }

    @Test func nurSaugenInRaeumen() {
        var plan = RobotCleanPlan()
        plan.mode = "vacuum"
        plan.rooms = [5, 2]
        plan.repeats = 2
        #expect(plan.arguments == ["clean", "--mode", "vacuum", "--rooms", "2,5", "--repeat", "2", "--fan", "balanced"])
    }

    @Test func nurWischenOhneSaugstaerke() {
        var plan = RobotCleanPlan()
        plan.mode = "mop"
        #expect(!plan.arguments.contains("--fan"))
        #expect(plan.arguments.contains("--water"))
    }

    @Test func uebernimmtRoboterEinstellungen() throws {
        let snapshot = try RobotSnapshot.decode(Data("""
        {"updated_at": 1, "interval": 15, "status": {"state": "idle", "in_cleaning": false, "in_returning": false,
         "mode": "mop", "fan": "max_plus", "water": "low", "route": "deep"}}
        """.utf8))
        let plan = RobotCleanPlan.from(snapshot.status, options: options)
        #expect(plan.mode == "mop")
        #expect(plan.fan == "balanced")   // max_plus nicht in der Auswahl → Standard
        #expect(plan.water == "low")
        #expect(plan.route == "deep")
    }

    @Test func optionenAufDeutsch() {
        #expect(RobotText.option("vac_and_mop") == "Saugen & Wischen")
        #expect(RobotText.option("max_plus") == "Max+")
        #expect(RobotText.option("deep") == "Gründlich")
    }

    @MainActor
    @Test func storeTeiltPlanZwischenWidgetUndDetail() {
        let store = RobotStore()
        store.toggleRoom(16)
        store.toggleRoom(17)
        #expect(store.plan.rooms == [16, 17])
        store.toggleRoom(16)
        #expect(store.plan.rooms == [17])

        let summary = RobotCleanPlan.describe(store.plan, rooms: [
            RobotRoom(id: 16, name: "Flur"),
            RobotRoom(id: 17, name: "Küche"),
        ])
        #expect(summary.contains("Küche"))
        #expect(!summary.contains("Flur"))
    }
}
