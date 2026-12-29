import Foundation
import Testing
@testable import WingDeck

struct LocalSiteTests {
    private let project = "/Demo/atelier"

    private func parse(_ json: String) -> [LocalSite] {
        LocalSite.parse(Data(json.utf8), project: project, folder: "atelier")
    }

    private func listener(_ path: String, birth: UInt64 = 10, allowed: Bool = true) -> SiteListener {
        SiteListener(pid: 25, name: "node", port: 52341, uid: 501, birth: birth, directory: path, allowed: allowed)
    }

    @Test func startkonfiguration() throws {
        let sites = parse(#"""
        {"configurations":[{"name":"Vorschau","runtimeExecutable":"npm","runtimeArgs":["run","a b",";"],
        "cwd":"web","url":"/start","env":{"MODE":"test"},"port":52341}]}
        """#)
        let site = try #require(sites.first)
        #expect(site.command?.directory == "/Demo/atelier/web")
        #expect(site.command?.arguments == ["run", "a b", ";"])
        #expect(site.command?.environment["MODE"] == "test")
        #expect(site.url?.absoluteString == "http://localhost:52341/start")
        #expect(site.state([]) == .stopped)
        let ipv6 = parse(#"{"configurations":[{"runtimeExecutable":"npm","port":52341,"url":"http://[::1]:52341/a"}]}"#)
        #expect(ipv6.first?.url?.path == "/a")
    }

    @Test func defekteUndUnvollständigeEinträge() {
        #expect(parse("{").isEmpty)
        let sites = parse(#"""
        {"configurations":[null,{"port":"falsch"},{"name":"A","port":52341},{"runtimeExecutable":"npm"},
        {"runtimeExecutable":"npm","port":65536},{"runtimeExecutable":"npm","port":52342,"cwd":"../fremd"}]}
        """#)
        #expect(sites.count == 4)
        #expect(sites.allSatisfy { $0.command == nil })
        #expect(Set(sites.map(\.id)).count == 4)
    }

    @Test func ipv4UndIpv6() {
        let output = "p25\ncnode\nu501\nf3\nn*:52341\nf4\nn[::1]:52341\np26\ncweb\nu502\nn127.0.0.1:52342\nnkaputt"
        let sockets = SiteListener.sockets(output)
        #expect(sockets.count == 2)
        #expect(sockets.contains(.init(pid: 25, name: "node", uid: 501, port: 52341)))
        #expect(sockets.contains(.init(pid: 26, name: "web", uid: 502, port: 52342)))
    }

    @Test func nurEigenesProjektUndAktuellerProzess() {
        let site = LocalSite(id: "a", name: "Atelier", project: project, folder: "atelier", port: 52341)
        let own = listener(project + "/web")
        let foreign = listener(project + "-zweig")
        #expect(site.state([], pending: .starting) == .starting)
        #expect(site.state([own], pending: .starting) == .running(own))
        #expect(site.state([own], pending: .error("Zeitüberschreitung")) == .running(own))
        #expect(site.state([foreign]) == .occupied("node"))
        #expect(site.state([own, foreign]) == .occupied("node"))
        #expect(site.state([listener(project, allowed: false)]) == .occupied("node"))
        #expect(own != listener(own.directory, birth: 11))
    }

    @Test func prozesswechselUndSuchgrenzen() {
        let item = listener(project)
        let site = LocalSite(id: "a", name: "Atelier", project: project, folder: "atelier", port: item.port)
        #expect(item.maySignal([item], user: 501))
        #expect(!item.maySignal([item], user: 502))
        #expect(!item.maySignal([listener(project, birth: 11)], user: 501))
        #expect(!item.maySignal([listener(project + "/web")], user: 501))
        #expect(!item.maySignal([], user: 501))
        #expect(SiteListener.candidates([item], root: "/Demo", sites: []) == [item])
        #expect(SiteListener.candidates([item], root: "/Demo", sites: [site]).isEmpty)
        #expect(SiteListener.candidates([item], root: "/Dem", sites: []).isEmpty)
        #expect(SiteListener.candidates([listener(project, allowed: false)], root: "/Demo", sites: []).isEmpty)
    }

    @Test func ausgeschlosseneProzesse() {
        #expect(!SiteListener.eligible(path: "/Demo/Editor.app/Contents/MacOS/node", name: "node"))
        #expect(!SiteListener.eligible(path: "/usr/libexec/dienst", name: "dienst"))
        #expect(!SiteListener.eligible(path: "/bin/claude", name: "claude"))
        #expect(!SiteListener.eligible(path: "/bin/codex", name: "codex"))
        #expect(SiteListener.eligible(path: "/opt/bin/node", name: "node"))
        #expect(SiteListener.eligible(path: "/opt/Python.framework/Versions/3/Resources/Python.app/Contents/MacOS/Python", name: "Python"))
    }

    /// Startet einen eigenen kleinen Server in einem Testordner und beendet nur diesen.
    @Test func startenFindenUndStoppen() async throws {
        let root = URL.cachesDirectory.appending(path: "lokal-\(UUID().uuidString)")
        let folder = root.appending(path: "probe")
        try FileManager.default.createDirectory(at: folder.appending(path: ".claude"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let port = Int.random(in: 52000...58000)
        try Data("<!doctype html><p>Probe</p>".utf8).write(to: folder.appending(path: "index.html"))
        try Data(#"{"configurations":[{"name":"Probe","runtimeExecutable":"python3","runtimeArgs":["-m","http.server","\#(port)","--bind","127.0.0.1"],"port":\#(port)}]}"#.utf8)
            .write(to: folder.appending(path: ".claude/launch.json"))

        let system = LocalSiteSystem()
        let site = try #require(try await system.snapshot(path: root.path).0.first)
        #expect(site.name == "Probe")
        let (process, log) = try await system.start(site)
        defer { if process.isRunning { process.terminate() }; try? FileManager.default.removeItem(at: log) }

        var running: SiteListener?
        for _ in 0..<50 where running == nil {
            if case .running(let item) = site.state(try await system.snapshot(path: root.path).1) { running = item }
            else { try await Task.sleep(for: .milliseconds(200)) }
        }
        let item = try #require(running)
        #expect(item.pid == process.processIdentifier)
        await #expect(throws: (any Error).self) { _ = try await system.start(site) }

        // Ohne Konfiguration erscheint derselbe Server als laufende HTML-Seite.
        try FileManager.default.removeItem(at: folder.appending(path: ".claude"))
        let found = try await LocalSiteSystem().snapshot(path: root.path).0
        #expect(found.map(\.port) == [port] && found.first?.command == nil)

        try await system.stop(item, force: false)
        for _ in 0..<50 where process.isRunning { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!process.isRunning)
        let error = await #expect(throws: HelperProcess.CommandError.self) { try await system.stop(item, force: false) }
        #expect(error?.message.hasPrefix("Prozess hat sich geändert") == true)
    }
}
