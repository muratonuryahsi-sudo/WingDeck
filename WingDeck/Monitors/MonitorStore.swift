import Foundation
import Observation

@Observable
final class MonitorStore {
    typealias Snapshot = [String: [String: Int]]
    struct Address: Hashable {
        let id: String
        let key: String
    }
    private(set) var screens: [DisplayLevels] = []
    private(set) var loading = false
    private(set) var saving = false
    private(set) var error: String?
    private(set) var notice = ""
    /// Monitore, deren DDC-Leitung beim letzten Lesen nicht geantwortet hat.
    private(set) var unreachable: Set<String> = []
    /// Ausgeschaltete Monitore: schwarz überdeckt, Helligkeit am Gerät 0.
    /// In `screens` steht für sie weiter die gemerkte Helligkeit.
    private(set) var dark: Set<String> = []
    var linked = false
    private(set) var profiles: [String: Snapshot] = [:]
    @ObservationIgnored private var pending: [Address: Int] = [:]
    private var confirmed: Snapshot = [:]
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var reloadRequested = false
    private let folder: URL
    private let command: ([String]) async throws -> String
    private let places: () -> [String: DisplayPlace]
    /// Pausen vor den weiteren Leseversuchen. Direkt nach dem Anstecken antwortet die Leitung oft noch nicht.
    private let retryDelays: [Duration]
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// Helligkeit, die ein Monitor beim Anschalten zurückbekommt. Liegt auch auf der Platte,
    /// damit nach einem Absturz kein Monitor dunkel bleibt.
    @ObservationIgnored private var levels: [String: Int] = [:]
    @ObservationIgnored private var cover: (Set<String>) -> Void = { _ in }
    private static let luminance = DisplaySetting.luminance.rawValue
    /// Kein DDC-Regler, sondern der Auftrag, die Helligkeit an Aus oder An anzupassen.
    private static let power = "power"

    init(folder: URL = URL.applicationSupportDirectory.appendingPathComponent("WingDeck"),
         command: @escaping ([String]) async throws -> String = MonitorDDC.run,
         cover: ((Set<String>) -> Void)? = nil,
         places: @escaping () -> [String: DisplayPlace] = DisplayPlace.online,
         retryDelays: [Duration] = []) {
        self.folder = folder
        self.command = command
        self.places = places
        self.retryDelays = retryDelays
        levels = (try? load([String: Int].self, at: darkLevels, fallback: [:])) ?? [:]
        if let cover {
            self.cover = cover
        } else {
            let blackout = MonitorBlackout()
            blackout.onClick = { [weak self] id in self?.setDark(id, false) }
            self.cover = { blackout.show($0) }
        }
    }

    private func read(_ id: String, _ key: String, maximum: Bool = false) async throws -> Int {
        let reply = try await command(["display", "uuid=" + id, maximum ? "max" : "get", key])
        guard let value = Int(reply), (0...65535).contains(value) else { throw DDCError.invalid }
        return value
    }

    private var archive: URL { folder.appendingPathComponent("monitor-originals.json") }
    private var presets: URL { folder.appendingPathComponent("monitor-presets.json") }
    private var darkLevels: URL { folder.appendingPathComponent("monitor-dark.json") }
    let charts = ChartWindows()

    private func load<T: Decodable>(_ type: T.Type, at file: URL, fallback: T) throws -> T {
        guard FileManager.default.fileExists(atPath: file.path) else { return fallback }
        return try JSONDecoder().decode(type, from: Data(contentsOf: file))
    }

    private func persist<T: Encodable>(_ value: T, at file: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: file, options: .atomic)
    }

    func refresh() async {
        if saving || loading { reloadRequested = true; return }
        retry?.cancel()
        attempt = 0
        await readAll()
    }

    /// Plant den nächsten Leseversuch. `false`, wenn alle verbraucht sind.
    private func scheduleRetry() -> Bool {
        guard attempt < retryDelays.count else { return false }
        let delay = retryDelays[attempt]
        attempt += 1
        retry = Task { [weak self] in
            try? await Task.sleep(for: delay)
            // Laufendes Schreiben abwarten, damit dieser Versuch zählt und nicht als neues Einlesen gilt.
            while !Task.isCancelled, let self, saving || loading {
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard !Task.isCancelled else { return }
            await self?.readAll()
        }
        return true
    }

    private func readAll() async {
        loading = true
        defer {
            loading = false
            startWriter()
            reloadIfNeeded()
        }
        error = nil
        notice = "Monitore werden erkannt …"
        do {
            let list = try await command(["display", "list"])
            var devices = DisplayLevels.parseList(list)
            guard !devices.isEmpty, Set(devices.map(\.id)).count == devices.count else {
                throw DDCError.invalid
            }
            devices = DisplayLevels.arrange(devices, places: places())
            var originals = try load(Snapshot.self, at: archive, fallback: [:])
            var saved = try load([String: Snapshot].self, at: presets, fallback: [:])
            var silent: Set<String> = []
            var failed = false
            for i in devices.indices {
                let id = devices[i].id
                notice = devices[i].name + " wird gelesen …"
                for setting in DisplaySetting.allCases {
                    try Task.checkCancellation()
                    let key = setting.rawValue
                    if setting == .midtones {
                        if let value = MonitorCurves.shared.value(id) {
                            devices[i].values[key] = value
                            devices[i].limits[key] = 40
                            originals[id, default: [:]][key] = ToneTable.neutral
                        }
                        continue
                    }
                    // Eine hängende Leitung blockiert jede Abfrage bis zur Zeitgrenze, daher nur einmal warten.
                    guard !silent.contains(id) else { continue }
                    let current: Int, limit: Int
                    do {
                        current = try await read(id, key)
                        limit = try await read(id, key, maximum: true)
                    } catch DDCError.timeout {
                        silent.insert(id)
                        failed = true
                        continue
                    } catch {
                        failed = true
                        continue
                    }
                    guard limit > 0, current <= limit else {
                        failed = true
                        continue
                    }
                    devices[i].values[key] = current
                    devices[i].limits[key] = limit
                    if originals[id]?[key] == nil { originals[id, default: [:]][key] = current }
                }
            }
            try Task.checkCancellation()
            for i in devices.indices { restoreLevel(&devices[i]) }
            if !originals.isEmpty { try persist(originals, at: archive) }
            saved["Original"] = originals
            profiles = saved
            screens = devices
            confirmed = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0.values) })
            if failed, scheduleRetry() {
                // Erst nach dem letzten Versuch als stumm melden.
                unreachable.formIntersection(silent)
                notice = "Monitore werden gleich erneut gelesen …"
                return
            }
            unreachable = silent
            let names = devices.filter { silent.contains($0.id) }.map(\.name)
            if !names.isEmpty {
                error = names.joined(separator: ", ") + " antwortet nicht. Kabel neu stecken oder Monitor kurz vom Strom trennen."
            } else if devices.contains(where: { $0.values.count < DisplaySetting.allCases.count }) {
                error = "Einzelne Werte nicht verfügbar. DDC/CI und Bildmodus prüfen."
            }
            notice = devices.isEmpty ? "Kein Monitor erkannt" : "Werte vom Monitor gelesen"
        } catch is CancellationError {
            notice = ""
        } catch {
            screens = []
            unreachable = []
            if case DDCError.unavailable = error {} else if scheduleRetry() {
                notice = "Monitore werden gleich erneut gelesen …"
                return
            }
            self.error = error.localizedDescription
        }
    }

    private func reloadIfNeeded() {
        guard reloadRequested else { return }
        reloadRequested = false
        Task { await refresh() }
    }

    func save(_ name: String) {
        guard !loading, !saving, !screens.isEmpty, name != "Original" else { return }
        var copy = profiles
        copy.removeValue(forKey: "Original")
        for (id, values) in confirmed {
            copy[name, default: [:]][id, default: [:]].merge(values) { _, current in current }
        }
        do {
            try persist(copy, at: presets)
            profiles[name] = copy[name]
            notice = name == "Tag" ? "Arbeitsprofil für den Farbabgleich gespeichert" : "„\(name)“ gespeichert"
        } catch { self.error = error.localizedDescription }
    }

    func apply(_ name: String) {
        guard !loading, !saving, let snapshot = profiles[name] else { return }
        for screen in screens {
            for setting in DisplaySetting.allCases {
                if let value = snapshot[screen.id]?[setting.rawValue] {
                    enqueue(screen.id, setting.rawValue, value)
                }
            }
        }
    }

    func edit(_ id: String, _ key: String, _ value: Int) {
        guard !loading, let source = screens.first(where: { $0.id == id }),
              let old = source.values[key], let target = source.target(value, for: key),
              let limit = source.limits[key] else { return }
        enqueue(id, key, target)
        guard linked else { return }
        for other in screens where other.id != id {
            guard let base = other.values[key], let otherMax = other.limits[key] else { continue }
            let delta = Double(target - old) * Double(otherMax) / Double(limit)
            enqueue(other.id, key, base + Int(delta.rounded()))
        }
    }

    private func enqueue(_ id: String, _ key: String, _ value: Int) {
        guard let i = screens.firstIndex(where: { $0.id == id }),
              let target = screens[i].target(value, for: key), target != screens[i].values[key] else { return }
        screens[i].values[key] = target
        error = nil
        if key == Self.luminance, levels[id] != nil {
            // Dunkler Monitor: nur die Helligkeit fürs Anschalten ändern.
            confirmed[id, default: [:]][key] = target
            remember(target, for: id)
            if !dark.contains(id) { pending[Address(id: id, key: Self.power)] = target }
        } else {
            pending[Address(id: id, key: key)] = target
        }
        startWriter()
    }

    private func startWriter() {
        guard writer == nil, !loading, !pending.isEmpty else { return }
        saving = true
        writer = Task {
            try? await Task.sleep(for: .milliseconds(100))
            await drain()
        }
    }

    private func drain() async {
        defer { writer = nil; saving = false; reloadIfNeeded() }
        while let (address, value) = pending.first {
            pending[address] = nil
            let id = address.id
            let key = address.key
            if key == Self.power { await adjustPower(id); continue }
            guard let i = screens.firstIndex(where: { $0.id == id }) else { continue }
            if confirmed[id]?[key] == value { continue }
            do {
                if key == DisplaySetting.midtones.rawValue {
                    confirmed[id, default: [:]][key] = try MonitorCurves.shared.apply(value, to: id)
                    continue
                }
                _ = try await command(["display", "uuid=" + id, "set", key, String(value)])
                try await Task.sleep(for: .milliseconds(130))
                let result = try await read(id, key)
                confirmed[id, default: [:]][key] = result
                if pending[address] == nil { screens[i].values[key] = result }
                if result != value { self.error = screens[i].name + " · " + DDCError.rejected.localizedDescription }
            } catch {
                // Ein fehlendes Echo bedeutet nicht, dass die Hardware den alten Wert hat.
                confirmed[id]?[key] = nil
                pending[address] = nil
                screens[i].values[key] = nil
                self.error = screens[i].name + " · " + error.localizedDescription
            }
        }
        notice = error == nil ? "Änderungen bestätigt" : "Werte neu lesen"
    }
}

// MARK: - Einzelne Monitore aus- und anschalten

extension MonitorStore {
    /// Das Abdecken wirkt sofort, die Helligkeit folgt über dieselbe Warteschlange wie die Regler.
    func setDark(_ id: String, _ off: Bool) {
        guard dark.contains(id) != off else { return }
        if off {
            guard let screen = screens.first(where: { $0.id == id }) else { return }
            dark.insert(id)
            if levels[id] == nil, let level = screen.values[Self.luminance] {
                pending[Address(id: id, key: Self.luminance)] = nil
                confirmed[id, default: [:]][Self.luminance] = level
                remember(level, for: id)
            }
        } else {
            dark.remove(id)
        }
        cover(dark)
        guard let level = levels[id] else { return }
        error = nil
        pending[Address(id: id, key: Self.power)] = level
        startWriter()
    }

    /// Beim Beenden: blockiert, bis die Monitore ihre Helligkeit zurückhaben.
    func restoreBrightness(_ run: ([String]) throws -> Void = { _ = try MonitorDDC.runNow($0) }) {
        for (id, level) in levels {
            try? run(["display", "uuid=" + id, "set", Self.luminance, String(level)])
        }
    }

    private func remember(_ level: Int?, for id: String) {
        levels[id] = level
        do { try persist(levels, at: darkLevels) } catch { self.error = error.localizedDescription }
    }

    private func adjustPower(_ id: String) async {
        guard let level = levels[id] else { return }
        let off = dark.contains(id)
        let target = off ? 0 : level
        do {
            _ = try await command(["display", "uuid=" + id, "set", Self.luminance, String(target)])
            try await Task.sleep(for: .milliseconds(130))
            guard try await read(id, Self.luminance) == target else { throw DDCError.rejected }
            // Nur vergessen, wenn sich währenddessen nichts geändert hat.
            if !off, !dark.contains(id), levels[id] == level { remember(nil, for: id) }
        } catch {
            let name = screens.first { $0.id == id }?.name ?? "Monitor"
            self.error = name + " · " + error.localizedDescription
        }
    }

    /// Setzt beim Einlesen die gemerkte Helligkeit ein und holt ein ausstehendes Anschalten nach.
    private func restoreLevel(_ device: inout DisplayLevels) {
        guard let level = levels[device.id], let current = device.values[Self.luminance] else { return }
        let address = Address(id: device.id, key: Self.power)
        if !dark.contains(device.id), pending[address] == nil {
            guard current == 0 else {
                // Inzwischen von Hand heller gestellt.
                remember(nil, for: device.id)
                return
            }
            pending[address] = level
        }
        device.values[Self.luminance] = level
    }
}

enum MonitorScene: String, CaseIterable {
    case work = "Arbeit", gaming = "Gaming", film = "Film"

    var brightness: Double {
        switch self { case .work: 0; case .gaming: 0.1; case .film: -0.18 }
    }

    var midtones: Int {
        switch self { case .work: 0; case .gaming: 4; case .film: -4 }
    }
}

extension MonitorStore {
    // „Tag“ bleibt der Dateischlüssel für das bisherige, pro Gerät abgestimmte Profil.
    func targets(_ scene: MonitorScene, for screen: DisplayLevels) -> [String: Int] {
        var result = profiles["Original"]?[screen.id] ?? [:]
        result.merge(profiles["Tag"]?[screen.id] ?? [:]) { _, saved in saved }
        for (key, value) in result {
            let maximum = screen.limits[key] ?? 0
            let offset = switch key {
            case "luminance": Int((Double(maximum) * scene.brightness).rounded())
            case "midtones": scene.midtones
            default: 0
            }
            result[key] = screen.target(min(maximum, max(0, value)) + offset, for: key)
        }
        return result
    }

    func activeScene(for screen: DisplayLevels) -> MonitorScene? {
        guard screen.values["luminance"] != nil, screen.values.count == screen.limits.count,
              confirmed[screen.id] == screen.values else { return nil }
        return MonitorScene.allCases.first { targets($0, for: screen) == screen.values }
    }

    func select(_ scene: MonitorScene, on id: String) {
        guard !loading, let screen = screens.first(where: { $0.id == id }),
              screen.values["luminance"] != nil else { return }
        for (key, value) in targets(scene, for: screen) { enqueue(id, key, value) }
    }

    var canMatch: Bool {
        screens.count >= 2 && screens.allSatisfy { screen in
            guard let saved = profiles["Tag"]?[screen.id], saved["luminance"] != nil else { return false }
            return saved.keys.allSatisfy { screen.values[$0] != nil }
        }
    }

    func matchColors() {
        guard canMatch else { return }
        for screen in screens { select(.work, on: screen.id) }
    }
}
