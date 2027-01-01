import Foundation
import Testing
@testable import WingDeck

@MainActor
struct MonitorTests {
    private let first = "00000000-0000-0000-0000-000000000001"
    private let second = "00000000-0000-0000-0000-000000000002"

    @Test func stabileZuordnung() {
        let list = "[7] LG ULTRAGEAR (\(first))\n[1] ZOWIE XL LCD (\(second))\n[2] Keine UUID (abc)"
        let devices = DisplayLevels.parseList(list)
        #expect(devices.map(\.id) == [first, second])
        #expect(devices.map(\.name) == ["LG ULTRAGEAR", "ZOWIE XL LCD"])
    }

    @Test func internerBildschirmBleibtDraussenUndReihenfolgeWieAufDemTisch() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inner = "00000000-0000-0000-0000-000000000003"
        var list = "[1] Unknown Display (\(inner))\n[2] ZOWIE (\(second))\n[3] LG (\(first))"
        var asked: Set<String> = []
        let store = MonitorStore(folder: folder, command: { args in
            if args.count == 2 { return list }
            asked.insert(args[1])
            return "50"
        }, cover: { _ in }, places: {
            [inner: DisplayPlace(isBuiltin: true, x: 0),
             second: DisplayPlace(isBuiltin: false, x: 2118),
             first: DisplayPlace(isBuiltin: false, x: -442)]
        })
        await store.refresh()
        #expect(store.screens.map(\.name) == ["LG", "ZOWIE"])
        #expect(!asked.contains("uuid=" + inner))

        // Nur das MacBook ohne externen Monitor ist kein Fehler.
        list = "[1] Unknown Display (\(inner))"
        await store.refresh()
        #expect(store.screens.isEmpty)
        #expect(store.error == nil)
        #expect(store.notice == "Kein Monitor erkannt")
    }

    @Test func grenzen() {
        let screen = DisplayLevels(id: first, name: "LG", values: ["blue": 25], limits: ["blue": 50])
        #expect(screen.target(300, for: "blue") == 50)
        #expect(screen.target(-12, for: "blue") == 0)
        #expect(screen.target(10, for: "red") == nil)
    }

    @Test func gekoppeltSpeichernUndWiederherstellen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var values = ["uuid=" + first: 51, "uuid=" + second: 85]
        var writes = 0
        let stub: ([String]) async throws -> String = { args in
            if args.count == 2 { return "[1] LG (\(first))\n[2] ZOWIE (\(second))" }
            guard args[3] == "luminance" else { throw DDCError.invalid }
            if args[2] == "max" { return "100" }
            if args[2] == "set" {
                writes += 1
                values[args[1]] = Int(args[4])
            }
            return String(values[args[1]] ?? -1)
        }
        let store = MonitorStore(folder: folder, command: stub)
        await store.refresh()
        #expect(writes == 0)
        store.linked = true
        for n in 52...55 { store.edit(first, "luminance", n) }
        try await waitForWrites(store)
        #expect(writes == 2)
        #expect(values["uuid=" + first] == 55)
        #expect(values["uuid=" + second] == 89)
        store.save("Tag")
        let reopened = MonitorStore(folder: folder, command: stub)
        await reopened.refresh()
        #expect(reopened.profiles["Tag"]?[first]?["luminance"] == 55)
        #expect(reopened.canMatch)
        reopened.linked = true
        reopened.select(.film, on: first)
        reopened.select(.gaming, on: second)
        #expect(reopened.activeScene(for: reopened.screens[0]) == nil)
        try await waitForWrites(reopened)
        #expect(values["uuid=" + first] == 37)
        #expect(values["uuid=" + second] == 99)
        #expect(reopened.activeScene(for: reopened.screens[0]) == .film)
        #expect(reopened.activeScene(for: reopened.screens[1]) == .gaming)
        reopened.matchColors()
        try await waitForWrites(reopened)
        #expect(values["uuid=" + first] == 55)
        #expect(values["uuid=" + second] == 89)
        #expect(reopened.screens.allSatisfy { reopened.activeScene(for: $0) == .work })
        reopened.apply("Original")
        try await waitForWrites(reopened)
        #expect(values["uuid=" + first] == 51)
        #expect(values["uuid=" + second] == 85)
    }

    @Test func schreibfehlerNichtAlsErfolgAnzeigen() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = MonitorStore(folder: folder) { args in
            if args.count == 2 { return "[1] LG (\(first))" }
            if args[2] == "set" { throw DDCError.timeout }
            return args[2] == "max" ? "100" : "50"
        }
        await store.refresh()
        store.save("Tag")
        store.select(.film, on: first)
        store.edit(first, "contrast", 70)
        try await waitForWrites(store)
        #expect(store.error != nil)
        #expect(store.activeScene(for: store.screens[0]) == nil)
        #expect(store.screens.first?.values["contrast"] == nil)
        store.save("Tag")
        #expect(store.profiles["Tag"]?[first]?["contrast"] == 50)
    }

    @Test func haengendeLeitungNurEinmalAbwarten() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var attempts = 0
        var stuck = true
        let store = MonitorStore(folder: folder) { args in
            if args.count == 2 { return "[1] LG (\(first))\n[2] ZOWIE (\(second))" }
            if stuck, args[1] == "uuid=" + second {
                attempts += 1
                throw DDCError.timeout
            }
            return args[2] == "max" ? "100" : "50"
        }
        await store.refresh()
        #expect(attempts == 1)
        #expect(store.unreachable == [second])
        #expect(store.error?.contains("ZOWIE") == true)
        #expect(store.screens.first?.values["luminance"] == 50)
        stuck = false
        await store.refresh()
        #expect(store.unreachable.isEmpty)
        #expect(store.screens.last?.values["luminance"] == 50)
    }

    @Test func fehlgeschlagenesLesenWirdWiederholt() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var rounds = 0
        let store = MonitorStore(folder: folder, command: { args in
            if args.count == 2 { rounds += 1; return "[1] LG (\(first))" }
            if rounds < 3 { throw DDCError.invalid }
            return args[2] == "max" ? "100" : "50"
        }, retryDelays: [.milliseconds(40), .milliseconds(40), .milliseconds(40)])
        await store.refresh()
        #expect(store.error == nil)
        for _ in 0..<100 where store.screens.first?.values["luminance"] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.screens.first?.values["luminance"] == 50)
        // Nach dem Erfolg ist Schluss.
        try await Task.sleep(for: .milliseconds(200))
        #expect(rounds == 3)
    }

    @Test func warnungErstNachDemLetztenVersuch() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var rounds = 0
        let store = MonitorStore(folder: folder, command: { args in
            if args.count == 2 { rounds += 1; return "[1] LG (\(first))" }
            throw DDCError.timeout
        }, retryDelays: [.milliseconds(40), .milliseconds(40)])
        await store.refresh()
        #expect(store.error == nil)
        #expect(store.unreachable.isEmpty)
        for _ in 0..<100 where store.error == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(store.error?.contains("LG") == true)
        #expect(store.unreachable == [first])
        try await Task.sleep(for: .milliseconds(200))
        #expect(rounds == 3)
    }

    @Test func fehlgeschlageneErkennungWirdWiederholt() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var rounds = 0
        let store = MonitorStore(folder: folder, command: { args in
            if args.count == 2 {
                rounds += 1
                if rounds == 1 { throw DDCError.timeout }
                return "[1] LG (\(first))"
            }
            return args[2] == "max" ? "100" : "50"
        }, retryDelays: [.milliseconds(40)])
        await store.refresh()
        #expect(store.error == nil)
        for _ in 0..<100 where store.screens.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(store.screens.first?.values["luminance"] == 50)
    }

    /// Zwei Monitore mit nachgebildeter Helligkeit, ohne echte Hardware.
    private final class Panel {
        var values: [String: Int]
        var failsWriting = false
        private let list: String

        init(_ first: String, _ second: String) {
            values = ["uuid=" + first: 51, "uuid=" + second: 85]
            list = "[1] LG (\(first))\n[2] ZOWIE (\(second))"
        }

        func run(_ args: [String]) throws -> String {
            if args.count == 2 { return list }
            guard args[3] == "luminance" else { throw DDCError.invalid }
            if args[2] == "max" { return "100" }
            if args[2] == "set" {
                if failsWriting { throw DDCError.timeout }
                values[args[1]] = Int(args[4])
            }
            return String(values[args[1]] ?? -1)
        }
    }

    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    @Test func einzelnenMonitorAusUndAnschalten() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let panel = Panel(first, second)
        var covered: Set<String> = []
        let store = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { covered = $0 })
        await store.refresh()

        store.setDark(first, true)
        #expect(covered == [first])
        try await waitForWrites(store)
        #expect(panel.values["uuid=" + first] == 0)
        #expect(panel.values["uuid=" + second] == 85)
        #expect(store.screens[0].values["luminance"] == 51)
        // Auch nach neuem Einlesen zählt die gemerkte Helligkeit, nicht die 0.
        await store.refresh()
        #expect(store.screens[0].values["luminance"] == 51)
        #expect(covered == [first])

        store.setDark(first, false)
        #expect(covered.isEmpty)
        try await waitForWrites(store)
        #expect(panel.values["uuid=" + first] == 51)
        #expect(store.error == nil)
    }

    @Test func profileKennenKeineDunklenMonitore() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let panel = Panel(first, second)
        let store = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { _ in })
        await store.refresh()
        store.save("Tag")
        store.setDark(first, true)
        try await waitForWrites(store)
        store.save("Abend")
        #expect(store.profiles["Abend"]?[first]?["luminance"] == 51)
        // Ein Modus ändert nur den gemerkten Wert, das Panel bleibt dunkel.
        store.select(.film, on: first)
        try await waitForWrites(store)
        #expect(panel.values["uuid=" + first] == 0)
        store.setDark(first, false)
        try await waitForWrites(store)
        #expect(panel.values["uuid=" + first] == 33)
    }

    @Test func helligkeitNachAbsturzWiederherstellen() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let panel = Panel(first, second)
        let store = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { _ in })
        await store.refresh()
        store.setDark(first, true)
        try await waitForWrites(store)

        let reopened = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { _ in })
        await reopened.refresh()
        try await waitForWrites(reopened)
        #expect(reopened.dark.isEmpty)
        #expect(panel.values["uuid=" + first] == 51)
        #expect(reopened.screens[0].values["luminance"] == 51)

        // Danach ist nichts mehr gemerkt: eine von Hand gewählte 0 bleibt.
        panel.values["uuid=" + first] = 0
        let later = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { _ in })
        await later.refresh()
        try await waitForWrites(later)
        #expect(panel.values["uuid=" + first] == 0)
    }

    @Test func fehlgeschlagenesAnschaltenBeimNeulesenNachholen() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let panel = Panel(first, second)
        let store = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { _ in })
        await store.refresh()
        store.setDark(first, true)
        try await waitForWrites(store)
        panel.failsWriting = true
        store.setDark(first, false)
        try await waitForWrites(store)
        #expect(store.error != nil)
        panel.failsWriting = false
        await store.refresh()
        try await waitForWrites(store)
        #expect(panel.values["uuid=" + first] == 51)
    }

    @Test func schnellesHinUndHerEndetHell() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let panel = Panel(first, second)
        let store = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { _ in })
        await store.refresh()
        store.setDark(first, true)
        try await Task.sleep(for: .milliseconds(150))
        store.setDark(first, false)
        try await waitForWrites(store)
        #expect(panel.values["uuid=" + first] == 51)
        #expect(store.screens[0].values["luminance"] == 51)
    }

    @Test func beimBeendenHelligkeitZurueckgeben() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let panel = Panel(first, second)
        let store = MonitorStore(folder: folder, command: { try panel.run($0) }, cover: { _ in })
        await store.refresh()
        store.setDark(second, true)
        try await waitForWrites(store)
        store.restoreBrightness { _ = try panel.run($0) }
        #expect(panel.values["uuid=" + second] == 85)
    }

    private func waitForWrites(_ store: MonitorStore) async throws {
        for _ in 0..<150 where store.saving { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!store.saving)
    }
}

@Test func mitteltonKorrekturErhältEndpunkte() {
    let grey: [Float] = [0, 0.25, 0.5, 0.75, 1]
    let base = ToneTable(red: grey, green: grey, blue: grey)
    let dark = base.adjusted(10)
    #expect(dark.red[0] == 0)
    #expect(dark.green[4] == 1)
    #expect(dark.blue[2] < 0.5)
    #expect(dark.red == dark.blue)
    #expect(base.adjusted(20).close(to: base))
    #expect(!base.adjusted(30).close(to: dark))
}
