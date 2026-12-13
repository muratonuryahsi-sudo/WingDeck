//
//  RobotTests.swift
//  WingDeckTests
//

import Foundation
import Testing
@testable import WingDeck

struct RobotTests {
    static let sample = """
    {"updated_at": 1797178987.5, "interval": 15, "name": "Roborock Qrevo Curv", "model": "roborock.vacuum.a135",
     "status": {"state": "charging", "battery": 100, "clean_time": 4115, "clean_area_m2": 64.3, "error": null,
                "in_cleaning": false, "in_returning": false, "dock_state": "full", "wash_status": 0, "dry_status": 1},
     "consumables": [
       {"id": "main_brush_work_time", "title": "Hauptbürste", "used": 1155429, "life": 1080000, "unit": "s"},
       {"id": "side_brush_work_time", "title": "Seitenbürste", "used": 5789, "life": 720000, "unit": "s"},
       {"id": "strainer_work_times", "title": "Sieb der Station", "used": 73, "life": 150, "unit": "x"}],
     "summary": {"count": 476, "hours": 490.7, "area_m2": 20824, "dust_collections": 355},
     "records": [{"begin": 1796991865, "duration": 4115, "area_m2": 64.3, "complete": true, "error": 0, "type": "all_zone"}],
     "error": null}
    """

    @Test func dekodiertHelferDatei() throws {
        let snapshot = try RobotSnapshot.decode(Data(Self.sample.utf8))
        #expect(snapshot.name == "Roborock Qrevo Curv")
        #expect(snapshot.status?.battery == 100)
        #expect(snapshot.status?.isDrying == true)
        #expect(snapshot.status?.isBusy == false)
        #expect(snapshot.summary?.count == 476)
        #expect(snapshot.records?.first?.areaM2 == 64.3)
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
        #expect(parts[2].remainingText == "noch 77 ×")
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
        #expect(RobotText.area(20824) == "20.824 m²")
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
}
