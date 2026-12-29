import Foundation
import Observation

@MainActor @Observable
final class LocalSiteStore {
    struct StopRequest {
        let site: LocalSite
        let listener: SiteListener
        let force: Bool
    }

    private struct Start {
        let id: String
        let process: Process
        let log: URL
        let deadline: Date
    }

    private let system = LocalSiteSystem()
    let demo = DemoMode.isEnabled()
    private(set) var sites: [LocalSite] = []
    private var listeners: [SiteListener] = []
    private var starts: [Int: Start] = [:]
    private var failures: [String: String] = [:]
    private var stops: [SiteListener: Date] = [:]
    private var checked = Date.distantPast
    private var busy = Set<Int>()
    private var currentPath = ""
    private var pollError: String?
    /// Bleibt einige Sekunden stehen, damit die nächste Abfrage die Meldung nicht sofort löscht.
    private var stopError: (text: String, until: Date)?
    var message: String? { stopError?.text ?? pollError }
    private(set) var revision = 0

    func state(_ site: LocalSite) -> LocalSite.State {
        let pending = site.port.flatMap { starts[$0] }
        if pending?.id == site.id { return site.state(listeners, pending: .starting) }
        return site.state(listeners, pending: failures[site.id].map { .error($0) })
    }

    func locked(_ site: LocalSite) -> Bool {
        guard let port = site.port else { return true }
        return busy.contains(port) || starts[port] != nil || demo
    }

    func stopping(_ item: SiteListener) -> Bool { stops[item] != nil }
    func canForce(_ item: SiteListener) -> Bool { stops[item].map { checked >= $0 } ?? false }

    func poll(path: String) async throws {
        if demo {
            (sites, listeners) = DemoData.localSites()
            return
        }
        if currentPath != path {
            sites = []
            currentPath = path
        }
        while !Task.isCancelled {
            let time = Date.now
            do {
                let (entries, live) = try await system.snapshot(path: path, stopping: Set(stops.keys))
                try Task.checkCancellation()
                sites = entries
                listeners = live
                checked = time
                stops = stops.filter { live.contains($0.key) }
                for entry in entries {
                    if case .running = entry.state(live) { failures[entry.id] = nil }
                }
                for (port, start) in starts {
                    if live.contains(where: { $0.port == port }) {
                        starts[port] = nil
                    } else if time >= start.deadline || !start.process.isRunning {
                        let line = (try? await system.lastLine(start.log)) ?? "Log nicht lesbar"
                        try Task.checkCancellation()
                        failures[start.id] = (start.process.isRunning ? "Nach 60 s keine Antwort. " : "Server gleich beendet. ") + line
                        starts[port] = nil
                    }
                }
                pollError = nil
                if let until = stopError?.until, time >= until { stopError = nil }
            } catch {
                try Task.checkCancellation()
                sites = []
                pollError = "Abfrage fehlgeschlagen. \(error.localizedDescription)"
            }
            let deadlines = starts.values.map(\.deadline) + Array(stops.values)
            let next = deadlines.filter { $0 > time }.min() ?? .distantFuture
            try await Task.sleep(for: .seconds(max(0.1, min(time.addingTimeInterval(starts.isEmpty ? 5 : 1), next).timeIntervalSinceNow)))
        }
    }

    func start(_ site: LocalSite) {
        guard let port = site.port, site.command != nil, !locked(site) else { return }
        busy.insert(port)
        failures[site.id] = nil
        Task {
            defer { busy.remove(port); revision += 1 }
            do {
                let (process, log) = try await system.start(site)
                starts[port] = Start(id: site.id, process: process, log: log, deadline: .now.addingTimeInterval(60))
            } catch {
                failures[site.id] = error.localizedDescription
            }
        }
    }

    func stop(_ request: StopRequest) {
        let item = request.listener
        guard !demo, !busy.contains(item.port), !request.force || canForce(item) else { return }
        busy.insert(item.port)
        stopError = nil
        Task {
            defer { busy.remove(item.port) }
            do {
                try await system.stop(item, force: request.force)
                stops[item] = .now.addingTimeInterval(5)
                revision += 1
            } catch {
                stopError = ("Stoppen fehlgeschlagen. \(error.localizedDescription)", .now.addingTimeInterval(10))
            }
        }
    }
}
