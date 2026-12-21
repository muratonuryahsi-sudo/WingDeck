import AppKit
import os

/// Der Regler ist um 20 verschoben. Nullkorrektur entspricht der vorhandenen macOS-Kurve.
struct ToneTable {
    var red: [Float]
    var green: [Float]
    var blue: [Float]

    static let neutral = 20

    func adjusted(_ value: Int) -> ToneTable {
        guard value != Self.neutral else { return self }
        let exponent = pow(Float(1.01), Float(Self.neutral - min(40, max(0, value))))
        func channel(_ values: [Float]) -> [Float] {
            values.map { pow(min(1, max(0, $0)), exponent) }
        }
        return Self(red: channel(red), green: channel(green), blue: channel(blue))
    }

    func close(to other: Self) -> Bool {
        func equal(_ a: [Float], _ b: [Float]) -> Bool {
            a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < 0.002 }
        }
        return equal(red, other.red) && equal(green, other.green) && equal(blue, other.blue)
    }

    static func read(_ id: CGDirectDisplayID) -> Self? {
        let size = CGDisplayGammaTableCapacity(id)
        guard size > 1, size <= 65536 else { return nil }
        var r = [Float](repeating: 0, count: Int(size)), g = r, b = r, count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, size, &r, &g, &b, &count) == .success,
              count == size else { return nil }
        return Self(red: r, green: g, blue: b)
    }

    func write(_ id: CGDirectDisplayID) -> Bool {
        CGSetDisplayTransferByTable(id, UInt32(red.count), red, green, blue) == .success
    }
}

final class MonitorCurves {
    static let shared = MonitorCurves()
    private struct Entry {
        let original: ToneTable
        let applied: ToneTable
        let value: Int
    }
    private var entries: [String: Entry] = [:]

    private func display(_ uuid: String) -> CGDirectDisplayID? {
        guard let screen = NSScreen.screens.first(where: { $0.monitorUUID == uuid }),
              screen.maximumExtendedDynamicRangeColorComponentValue <= 1 else { return nil }
        return screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
    }

    func value(_ uuid: String) -> Int? {
        guard let id = display(uuid), let table = ToneTable.read(id) else { return nil }
        if let entry = entries[uuid], table.close(to: entry.applied) { return entry.value }
        entries[uuid] = nil
        return ToneTable.neutral
    }

    private func restoreTable(_ table: ToneTable, on id: CGDirectDisplayID) -> Bool {
        for _ in 0..<2 {
            if table.write(id), let actual = ToneTable.read(id), actual.close(to: table) { return true }
        }
        Logger(subsystem: "de.muratonuryahsi.WingDeck", category: "Monitor")
            .error("Die bisherige Farbkurve konnte nicht wiederhergestellt werden.")
        return false
    }

    func apply(_ value: Int, to uuid: String) throws -> Int {
        guard let id = display(uuid), let current = ToneTable.read(id) else { throw DDCError.invalid }
        let previous = entries[uuid]
        let baseline = previous?.applied.close(to: current) == true ? previous?.original ?? current : current
        let target = baseline.adjusted(value)
        guard target.write(id) else { throw DDCError.rejected }
        guard let actual = ToneTable.read(id), actual.close(to: target) else {
            if !restoreTable(current, on: id) {
                if let partial = ToneTable.read(id) {
                    entries[uuid] = Entry(original: baseline, applied: partial, value: value)
                }
                throw DDCError.restore
            }
            throw DDCError.rejected
        }
        entries[uuid] = value == ToneTable.neutral ? nil : Entry(original: baseline, applied: actual, value: value)
        return value
    }

    func restore() {
        for (uuid, entry) in entries {
            guard let id = display(uuid), let current = ToneTable.read(id) else { continue }
            if !entry.applied.close(to: current) || restoreTable(entry.original, on: id) {
                entries[uuid] = nil
            }
        }
    }
}

extension NSScreen {
    var monitorUUID: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
