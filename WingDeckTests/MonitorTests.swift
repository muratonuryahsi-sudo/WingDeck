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
