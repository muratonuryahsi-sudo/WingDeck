//
//  LocalModelTests.swift
//  WingDeckTests
//
//  Lokales Modell: Statusdateien lesen, Zuordnung zum startenden Agenten, Bonsai in den KI-Limits.
//

import Foundation
import Network
import Testing
@testable import WingDeck

private let now = Date(timeIntervalSince1970: 1_797_180_000)

private func runJSON(_ changes: [String: Any?] = [:]) throws -> Data {
    var fields: [String: Any] = [
        "version": 1, "id": "abc", "pid": 4711,
        "gestartet": now.timeIntervalSince1970 - 90, "laeuftSeit": now.timeIntervalSince1970 - 60,
        "aktualisiert": now.timeIntervalSince1970 - 1, "status": "laeuft", "modell": "bonsai",
        "cwd": "/tmp/demo/Projekt", "aufgabe": "Log nach Ursachen gruppieren", "teil": 3, "teile": 8,
        "zusammenfuehren": false, "token": 1240, "tokenProSekunde": 45.2,
        "bonsaiHost": "http://modell.test:8081", "starter": "claude", "sitzung": "s-1",
    ]
    for (key, value) in changes { fields[key] = value ?? NSNull() }
    return try JSONSerialization.data(withJSONObject: fields)
}

private func session(_ changes: [String: Any?] = [:], alive: Bool = true) throws -> AgentSession {
    let run = try #require(LocalModelRun.parse(try runJSON(changes)))
    return LocalSessionReader.session(for: run, isAlive: alive)
}

private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "WingDeckLocal-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

struct LocalSessionReaderTests {
    @Test func laufenderAuftragZeigtAufgabeModellTeilUndTempo() throws {
        let session = try session()
        #expect(session.tool == .local)
        #expect(session.title == "Log nach Ursachen gruppieren")
        #expect(session.model == "Bonsai 27B")
        #expect(session.project == "Projekt")
        #expect(session.state == .working)
        #expect(session.activity == "Teil 3/8 · 1.240 Token · 45 Token/s")
        #expect(session.startedAt == now.addingTimeInterval(-60))
        #expect(session.parentID == "claude:s-1")
    }

    @Test func warteschlangeIstNichtWartetAufDich() throws {
        let session = try session(["status": "wartet", "laeuftSeit": nil, "teil": nil, "teile": nil, "token": 0])
        #expect(session.state == .queued)
        #expect(session.state.label == "in Warteschlange")
        #expect(try LocalSessionReader.session(for: #require(LocalModelRun.parse(runJSON(["modell": nil]))), isAlive: true).emblemName == "bonsai")
        #expect(session.activity == "Wartet auf anderen lokalen Auftrag")
        #expect(session.startedAt == now.addingTimeInterval(-90))
        let overview = AgentTree.overview(from: [session], now: now)
        #expect(overview.waitingCount == 0 && overview.workingCount == 0)
        #expect(overview.activeCountByTool.isEmpty)
    }

    @Test func toterProzessGiltAlsFertig() throws {
        #expect(try session(alive: false).state == .finished)
        #expect(try session(["status": "wartet"], alive: false).state == .finished)
    }

    @Test func endzustaende() throws {
        let done = try session(["status": "fertig", "teil": 8, "zusammenfuehren": true, "token": 3900], alive: false)
        #expect(done.state == .finished)
        #expect(done.activity == "8 Teile · 3.900 Token · 45 Token/s")
        let failed = try session(["status": "fehler"], alive: false)
        #expect(failed.state == .finished)
        #expect(failed.activity == "Fehlgeschlagen")
    }

    @Test func zusammenfuehrenUndErsteAntwort() throws {
        #expect(try session(["teil": 8, "zusammenfuehren": true]).activity
            == "Führt Teile zusammen · 1.240 Token · 45 Token/s")
        #expect(try session(["teil": nil, "teile": nil, "token": 0, "tokenProSekunde": nil]).activity
            == "Wartet auf erste Antwort")
    }

    @Test func modellnamenUndLogos() throws {
        #expect(LocalModelName.display("bonsai") == "Bonsai 27B")
        #expect(LocalModelName.display("ornith-1.5:9b") == "Ornith 1.5 9B")
        #expect(try session().emblemName == "bonsai")
        #expect(try session(["modell": "ornith-1.5:9b"]).emblemName == "ornith")
        // Fremde Modelle bekommen kein falsches Logo.
        #expect(try session(["modell": "qwen3:8b"]).emblemName == nil)
    }

    @Test func liestOrdnerOhneServerdateiAlteUndKaputteDateien() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try runJSON().write(to: folder.appending(path: "abc.json"))
        try runJSON(["id": "alt", "aktualisiert": now.timeIntervalSince1970 - 90_000]).write(to: folder.appending(path: "alt.json"))
        try Data("{".utf8).write(to: folder.appending(path: "kaputt.json"))
        try Data(#"{"bonsaiHost":"http://modell.test:8081"}"#.utf8).write(to: folder.appending(path: "sunucu.json"))
        let sessions = LocalSessionReader.scan(directory: folder, now: now) { _, _ in true }
        #expect(sessions.map(\.id) == ["local:abc"])
        #expect(LocalSessionReader.scan(directory: folder.appending(path: "fehlt"), now: now).isEmpty)
    }

    @Test func prozesspruefungErkenntWiederverwendetePid() {
        let own = ProcessInfo.processInfo.processIdentifier
        #expect(LocalSessionReader.isProcessAlive(pid: own, startedBefore: Date()))
        #expect(!LocalSessionReader.isProcessAlive(pid: own, startedBefore: Date(timeIntervalSince1970: 1_000)))
        #expect(!LocalSessionReader.isProcessAlive(pid: 0, startedBefore: Date()))
        #expect(!LocalSessionReader.isProcessAlive(pid: 999_999_999, startedBefore: Date()))
    }
}

struct LocalModelParentTests {
    private func agent(_ id: String, _ tool: AgentTool, path: String = "/tmp/demo/Projekt") -> AgentSession {
        AgentSession(id: id, tool: tool, title: id, project: "Projekt", projectPath: path, state: .working,
                     startedAt: now.addingTimeInterval(-600), updatedAt: now.addingTimeInterval(-5))
    }

    @Test func bekannteSitzungIstElternteilAuchBeiMehrerenImOrdner() throws {
        let roots = AgentTree.build([agent("claude:s-1", .claude), agent("claude:s-2", .claude), try session()])
        #expect(roots.first { $0.id == "claude:s-1" }?.children.map(\.id) == ["local:abc"])
    }

    @Test func ohneSitzungZaehltOrdnerInnerhalbDesselbenWerkzeugs() throws {
        let local = try session(["starter": "agy", "sitzung": "unbekannt"])
        let roots = AgentTree.build([agent("claude:s-1", .claude), agent("agy:1", .antigravity), local])
        #expect(roots.first { $0.id == "agy:1" }?.children.map(\.id) == ["local:abc"])
        // Ohne passenden Agenten bleibt es eine eigene Karte statt unter einem fremden zu landen.
        #expect(AgentTree.build([agent("claude:s-1", .claude), local]).count == 2)
    }

    @Test func haengtAuchUnterDelegiertemAgenten() throws {
        var codex = agent("codex:t", .codex)
        codex.isDelegated = true
        let roots = AgentTree.build([agent("claude:s-1", .claude), codex, try session(["starter": "codex", "sitzung": "t"])])
        #expect(roots.count == 1)
        #expect(roots.first?.children.first?.children.map(\.id) == ["local:abc"])
    }

    @Test func ausDemTerminalEigeneKarte() throws {
        let roots = AgentTree.build([agent("claude:s-1", .claude), try session(["starter": nil, "sitzung": nil])])
        #expect(roots.count == 2)
    }
}

struct LocalModelUsageTests {
    @Test func serverantwortWirdZuZustand() {
        #expect(LocalModelStatus.Availability(httpStatus: 200) == .ready)
        #expect(LocalModelStatus.Availability(httpStatus: 503) == .loading)
        #expect(LocalModelStatus.Availability(httpStatus: 404) == .off)
        #expect(LocalModelStatus.Availability(httpStatus: nil) == .off)
        #expect(LocalModelStatus.Availability.allCases.map(\.label) == ["bereit", "lädt", "aus"])
    }

    @Test func zaehltNurHeutigeBonsaiToken() throws {
        let runs = try [
            runJSON(), runJSON(["token": 60, "status": "fertig"]),
            runJSON(["token": 500, "modell": "ornith-1.5:9b"]),
            runJSON(["token": 700, "aktualisiert": now.timeIntervalSince1970 - 86_400]),
        ].compactMap(LocalModelRun.parse)
        #expect(LocalModelStatus.tokensToday(in: runs, now: now) == 1300)
    }

    @Test func ladenOhneServerdateiLiefertKeinenEintrag() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(await LocalModelStatus.load(directory: folder, now: now) { _ in 200 }.isEmpty)
    }

    @Test func ladenOhneProzentUndOhneFehlerWennAus() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"bonsaiHost":"http://modell.test:8081","tokenProSekunde":45.2,"aktualisiert":1}"#.utf8)
            .write(to: folder.appending(path: "sunucu.json"))
        try runJSON().write(to: folder.appending(path: "abc.json"))
        let usage = try #require(await LocalModelStatus.load(directory: folder, now: now) { url in
            #expect(url.absoluteString == "http://modell.test:8081/health")
            return nil
        }.first)
        #expect(usage.name == "Bonsai" && usage.meters.isEmpty)
        let status = try #require(usage.local)
        #expect(status == LocalModelStatus(availability: .off, tokensPerSecond: 45.2, tokensToday: 1240))
        #expect(status.speedText == "zuletzt 45 Token/s")
        #expect(status.todayText == "Heute 1.240 Token")
        #expect(LocalModelStatus(availability: .ready, tokensPerSecond: 45.2, tokensToday: 0).speedText == "45 Token/s")
    }

    @Test func nichtErreichbarerServerAntwortetSchnellMitNil() async {
        let start = Date()
        // Port 9 auf dem eigenen Rechner: nichts lauscht dort.
        #expect(await LocalModelStatus.probe(URL(string: "http://localhost:9/health")!) == nil)
        #expect(Date().timeIntervalSince(start) < 4)
    }

    @Test func liestStatuscodeVomServer() async throws {
        let listener = try NWListener(using: .tcp)
        defer { listener.cancel() }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                let reply = "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global())
        for _ in 0..<100 where (listener.port?.rawValue ?? 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        let port = try #require(listener.port?.rawValue)
        #expect(await LocalModelStatus.probe(URL(string: "http://localhost:\(port)/health")!) == 503)
    }
}
