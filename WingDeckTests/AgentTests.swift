//
//  AgentTests.swift
//  WingDeckTests
//
//  Tests für Modellnamen, Parser aller vier Agenten-Quellen, Zustände, Baum/Delegation,
//  Sortierung und Abschnitts-Reihenfolge. Nur synthetische Beispieldaten.
//

import CoreGraphics
import Foundation
import SQLite3
import Testing
@testable import WingDeck

// MARK: - Modellnamen

struct ModelNameTests {
    @Test func formatiertClaudeModelle() {
        let opus = ModelName.display("claude-opus-5-5")
        #expect(opus.name == "Opus 5.5")
        #expect(opus.effort == nil)

        let sonnet = ModelName.display("claude-sonnet-4-6")
        #expect(sonnet.name == "Sonnet 4.6")
        #expect(sonnet.effort == nil)

        let haiku = ModelName.display("claude-haiku-4-5-20251001")
        #expect(haiku.name == "Haiku 4.5")
        #expect(haiku.effort == nil)

        let legacy = ModelName.display("claude-3-5-sonnet-20241022")
        #expect(legacy.name == "Sonnet 3.5")
        #expect(legacy.effort == nil)
    }

    @Test func formatiertCodexUndGPTModelle() {
        let luna = ModelName.display("gpt-6-luna")
        #expect(luna.name == "GPT-6 Luna")
        #expect(luna.effort == nil)

        let codex = ModelName.display("gpt-5.3-codex-high")
        #expect(codex.name == "GPT-5.3 Codex")
        #expect(codex.effort == "high")
    }

    @Test func formatiertGeminiModelleMitStufe() {
        let neon = ModelName.display("gemini-4-neon")
        #expect(neon.name == "Gemini 4 Neon")
        #expect(neon.effort == nil)

        let hydrogen = ModelName.display("gemini-4-hydrogen-tiered-xhigh")
        #expect(hydrogen.name == "Gemini 4 Hydrogen")
        #expect(hydrogen.effort == "xhigh")

        let flash = ModelName.display("gemini-2.5-flash-low")
        #expect(flash.name == "Gemini 2.5 Flash")
        #expect(flash.effort == "low")
    }
}

// MARK: - Claude Code Parser

struct ClaudeSessionReaderTests {
    private let baseNow = Date(timeIntervalSince1970: 1_797_180_000)

    @Test func parstAktiveSitzungMitWerkzeugaufrufUndCustomTitle() throws {
        let lines = [
            #"{"type":"user","timestamp":"2026-12-13T17:00:00.000Z","cwd":"/tmp/demo/ProjektAlpha","message":{"role":"user","content":"Bitte Fehler beheben"}}"#,
            #"{"type":"assistant","timestamp":"2026-12-13T17:01:00.000Z","cwd":"/tmp/demo/ProjektAlpha","message":{"role":"assistant","model":"claude-opus-5-5","stop_reason":"tool_use","content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/tmp/demo/ProjektAlpha/Main.swift"}}]}}"#,
        ].joined(separator: "\n")

        let customTitle = ClaudeSessionReader.parseCustomTitle(Data(#"{"customTitle":"Bugfix Hauptansicht"}"#.utf8))
        #expect(customTitle == "Bugfix Hauptansicht")

        let session = try #require(ClaudeSessionReader.parseSession(
            id: "sess-1",
            tailData: Data(lines.utf8),
            headData: Data(lines.utf8),
            customTitle: customTitle,
            fileModifiedAt: baseNow.addingTimeInterval(-8),
            now: baseNow
        ))

        #expect(session.tool == .claude)
        #expect(session.title == "Bugfix Hauptansicht")
        #expect(session.model == "Opus 5.5")
        #expect(session.project == "ProjektAlpha")
        #expect(session.state == .working)
        #expect(session.activity == "Bearbeitet Main.swift")
        #expect(session.activities.count == 1)
    }

    @Test func erkenntWartendeUndBeendeteZustaende() throws {
        let lines = [
            #"{"type":"user","timestamp":"2026-12-13T17:00:00.000Z","cwd":"/tmp/demo/ProjektBeta","message":{"role":"user","content":"Kurze Frage"}}"#,
            #"{"type":"assistant","timestamp":"2026-12-13T17:00:10.000Z","cwd":"/tmp/demo/ProjektBeta","message":{"role":"assistant","model":"claude-sonnet-4-6","stop_reason":"end_turn","content":[{"type":"text","text":"Fertig."}]}}"#,
        ].joined(separator: "\n")
        let data = Data(lines.utf8)
        let lastMessage = try #require(AgentDateParser.parseISO8601("2026-12-13T17:00:10.000Z"))

        // Unter 20 s nach letzter Änderung: noch im Zug (arbeitet).
        let fresh = try #require(ClaudeSessionReader.parseSession(
            id: "sess-wait",
            tailData: data,
            fileModifiedAt: lastMessage,
            now: lastMessage.addingTimeInterval(10)
        ))
        #expect(fresh.state == .working)
        #expect(fresh.title == "Kurze Frage")

        // 45 s unverändert nach Assistant-Antwort ohne offenen tool_use -> wartet auf dich.
        let waiting = try #require(ClaudeSessionReader.parseSession(
            id: "sess-wait",
            tailData: data,
            fileModifiedAt: lastMessage,
            now: lastMessage.addingTimeInterval(45)
        ))
        #expect(waiting.state == .waiting)

        // Älter als 2 min -> fertig.
        let finished = try #require(ClaudeSessionReader.parseSession(
            id: "sess-wait",
            tailData: data,
            fileModifiedAt: lastMessage,
            now: lastMessage.addingTimeInterval(180)
        ))
        #expect(finished.state == .finished)
    }

    /// Beim bloßen Öffnen hängt Claude Code Metazeilen ohne Zeitstempel an; das ist keine Aktivität.
    @Test func geoeffneteSitzungOhneEingabeBleibtBeendet() throws {
        let old = [
            #"{"type":"user","timestamp":"2026-12-13T14:00:00.000Z","message":{"role":"user","content":"Kurze Frage"}}"#,
            #"{"type":"assistant","timestamp":"2026-12-13T14:00:10.000Z","message":{"role":"assistant","stop_reason":"end_turn","content":[{"type":"text","text":"Fertig."}]}}"#,
            #"{"type":"mode","mode":"normal"}"#,
            #"{"type":"api-request-route"}"#,
        ]
        for age in [5.0, 45.0] {
            let session = try #require(ClaudeSessionReader.parseSession(
                id: "sess-open",
                tailData: Data(old.joined(separator: "\n").utf8),
                fileModifiedAt: baseNow.addingTimeInterval(-age),
                now: baseNow
            ))
            #expect(session.state == .finished)
            #expect(session.updatedAt == AgentDateParser.parseISO8601("2026-12-13T14:00:10.000Z"))
        }

        // Erst die abgeschickte Eingabe macht die Sitzung aktiv.
        let stamp = baseNow.addingTimeInterval(-3).ISO8601Format()
        let prompt = #"{"type":"user","timestamp":"\#(stamp)","message":{"role":"user","content":"Weiter"}}"#
        let active = try #require(ClaudeSessionReader.parseSession(
            id: "sess-open",
            tailData: Data((old + [prompt]).joined(separator: "\n").utf8),
            fileModifiedAt: baseNow,
            now: baseNow
        ))
        #expect(active.state == .working)
    }

    @Test func alterSubagentBleibtBeimOeffnenBeendet() throws {
        let sub = try #require(ClaudeSessionReader.parseSubagent(
            id: "agent-alt",
            parentID: "claude:sess-open",
            metaData: Data(#"{"description":"Alt","finished":false}"#.utf8),
            jsonlTailData: Data([
                #"{"type":"assistant","timestamp":"2026-12-13T14:00:10.000Z","message":{"role":"assistant","content":[]}}"#,
                #"{"type":"api-request","timestamp":"2026-12-13T16:39:59.000Z"}"#,
            ].joined(separator: "\n").utf8),
            project: nil,
            projectPath: nil,
            fileModifiedAt: baseNow,
            now: baseNow
        ))
        #expect(sub.state == .finished)
        #expect(sub.updatedAt == AgentDateParser.parseISO8601("2026-12-13T14:00:10.000Z"))
    }

    @Test func neueSitzungOhneEingabeErscheintNicht() {
        let meta = Data(#"{"type":"mode","mode":"normal"}"#.utf8)
        #expect(ClaudeSessionReader.parseSession(
            id: "sess-leer", tailData: meta, headData: meta, fileModifiedAt: baseNow, now: baseNow
        ) == nil)
    }

    @Test func scanLaesstNurGeoeffneteAlteSitzungWeg() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let project = root.appending(path: "projekt")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        for (name, age) in [("alt", 48 * 3600.0), ("neu", 5.0)] {
            let stamp = now.addingTimeInterval(-age).ISO8601Format()
            let line = #"{"type":"user","timestamp":"\#(stamp)","message":{"role":"user","content":"Hallo"}}"#
            try Data((line + "\n" + #"{"type":"mode"}"#).utf8).write(to: project.appending(path: "\(name).jsonl"))
        }
        #expect(ClaudeSessionReader.scan(rootDirectory: root, now: now).map(\.id) == ["claude:neu"])
    }

    @Test func parstSubagentMetaUndVerlauf() throws {
        let meta = #"{"description":"Logik pruefen","agentType":"Explore","model":"claude-haiku-4-5-20251001","pickedEffortModel":"high","finished":false}"#
        let log = #"{"type":"assistant","timestamp":"2026-12-13T17:02:00.000Z","message":{"role":"assistant","content":[{"type":"tool_use","id":"sub1","name":"Bash","input":{"command":"swift test --filter ModelTests"}}]}}"#

        let sub = try #require(ClaudeSessionReader.parseSubagent(
            id: "agent-01",
            parentID: "claude:sess-1",
            metaData: Data(meta.utf8),
            jsonlTailData: Data(log.utf8),
            project: "ProjektAlpha",
            projectPath: "/tmp/demo/ProjektAlpha",
            fileModifiedAt: baseNow.addingTimeInterval(-5),
            now: baseNow
        ))

        #expect(sub.parentID == "claude:sess-1")
        #expect(sub.title == "Logik pruefen")
        #expect(sub.role == "Explore")
        #expect(sub.model == "Haiku 4.5")
        #expect(sub.effort == "high")
        #expect(sub.state == .working)
        #expect(sub.activity == "Führt Tests aus")

        let finishedMeta = meta.replacingOccurrences(of: "\"finished\":false", with: "\"finished\":true")
        let doneSub = try #require(ClaudeSessionReader.parseSubagent(
            id: "agent-01",
            parentID: "claude:sess-1",
            metaData: Data(finishedMeta.utf8),
            jsonlTailData: Data(log.utf8),
            project: "ProjektAlpha",
            projectPath: "/tmp/demo/ProjektAlpha",
            fileModifiedAt: baseNow.addingTimeInterval(-5),
            now: baseNow
        ))
        #expect(doneSub.state == .finished)
    }
}

// MARK: - Codex Parser

struct CodexSessionReaderTests {
    private let baseNow = Date(timeIntervalSince1970: 1_797_180_000)

    @Test func parstDelegierteCodexSitzungMitModellEffortUndBefehl() throws {
        let lines = [
            #"{"timestamp":"2026-12-13T17:00:00.000Z","type":"session_meta","payload":{"id":"codex-42","cwd":"/tmp/demo/App-tests","originator":"codex_exec"}}"#,
            #"{"timestamp":"2026-12-13T17:00:02.000Z","type":"turn_context","payload":{"model":"gpt-6-luna","effort":"high"}}"#,
            #"{"timestamp":"2026-12-13T17:00:03.000Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Du bist ein delegierter Agent.\n\n# G-015: Neues UI im Stil der Apple-Widgets\nDetails hier."}]}}"#,
            #"{"timestamp":"2026-12-13T17:01:00.000Z","type":"response_item","payload":{"type":"function_call","call_id":"call-1","name":"exec_command","arguments":"{\"cmd\":\"git status --short\"}"}}"#,
        ].joined(separator: "\n")
        let data = Data(lines.utf8)

        let session = try #require(CodexSessionReader.parse(
            id: "rollout-demo",
            headData: data,
            tailData: data,
            fileModifiedAt: baseNow.addingTimeInterval(-10),
            now: baseNow
        ))

        #expect(session.id == "codex:codex-42")
        #expect(session.tool == .codex)
        #expect(session.isDelegated)
        #expect(session.title == "Delegiert · G-015 Neues UI im Stil der Apple-Widgets")
        #expect(session.model == "GPT-6 Luna")
        #expect(session.effort == "high")
        #expect(session.project == "App-tests")
        #expect(session.state == .working)
        #expect(session.activity == "Prüft den Stand der Änderungen")
    }

    @Test func erkenntInteraktiveCodexWarteUndFertigZustaende() throws {
        let lines = [
            #"{"timestamp":"2026-12-13T17:00:00.000Z","type":"session_meta","payload":{"id":"codex-cli","cwd":"/tmp/demo/App","originator":"codex_cli_rs"}}"#,
            #"{"timestamp":"2026-12-13T17:00:05.000Z","type":"event_msg","payload":{"type":"user_message","message":"Tests pruefen"}}"#,
            #"{"timestamp":"2026-12-13T17:00:30.000Z","type":"event_msg","payload":{"type":"task_complete"}}"#,
        ].joined(separator: "\n")
        let data = Data(lines.utf8)

        let waiting = try #require(CodexSessionReader.parse(
            id: "rollout-cli",
            headData: data,
            tailData: data,
            fileModifiedAt: baseNow.addingTimeInterval(-40),
            now: baseNow
        ))
        #expect(waiting.state == .waiting)
        #expect(!waiting.isDelegated)

        let finished = try #require(CodexSessionReader.parse(
            id: "rollout-cli",
            headData: data,
            tailData: data,
            fileModifiedAt: baseNow.addingTimeInterval(-200),
            now: baseNow
        ))
        #expect(finished.state == .finished)
    }
}

// MARK: - Antigravity Parser & SQLite-Kopie

struct AntigravitySessionReaderTests {
    private let baseNow = Date(timeIntervalSince1970: 1_797_180_000)

    @Test func extrahiertHaeufigstesModellAusBlobs() throws {
        let blob1 = Data([0x0A, 0x1E]) + Data("gemini-4-hydrogen-tiered-xhigh".utf8) + Data([0x12, 0x04])
        let blob2 = Data("prefix gemini-4-neon suffix gemini-4-hydrogen-tiered-xhigh".utf8)

        let result = try #require(AntigravitySessionReader.parseModel(fromBlobs: [blob1, blob2]))
        #expect(result.name == "Gemini 4 Hydrogen")
        #expect(result.effort == "xhigh")
    }

    @Test func parstSummaryZeilenUndZustaende() {
        let runningRow = AntigravitySessionReader.SummaryRow(
            conversationID: "conv-1",
            title: "Analyse starten",
            status: "CASCADE_RUN_STATUS_RUNNING",
            agentName: "research",
            parentConversationID: nil,
            nestingDepth: 0,
            notFullyIdle: false,
            stepCount: 9,
            lastModifiedTime: baseNow.addingTimeInterval(-15),
            workspaceURIs: #"["file:///tmp/demo/DokuProjekt"]"#
        )
        let running = AntigravitySessionReader.buildSession(
            from: runningRow,
            modelInfo: ("Gemini 4 Neon", nil),
            now: baseNow
        )
        #expect(running.state == .working)
        #expect(running.project == "DokuProjekt")
        #expect(running.role == "research")
        #expect(running.activity == "9 Schritte")

        let idleChildRow = AntigravitySessionReader.SummaryRow(
            conversationID: "conv-2",
            title: "Unteraufgabe",
            status: "CASCADE_RUN_STATUS_IDLE",
            agentName: "self",
            parentConversationID: "conv-1",
            nestingDepth: 1,
            notFullyIdle: false,
            stepCount: 3,
            lastModifiedTime: baseNow.addingTimeInterval(-45),
            workspaceURIs: nil
        )
        let child = AntigravitySessionReader.buildSession(from: idleChildRow, modelInfo: nil, now: baseNow)
        #expect(child.parentID == "antigravity:conv-1")
        #expect(child.state == .finished)

        let idleRootRow = AntigravitySessionReader.SummaryRow(
            conversationID: "conv-3",
            title: "Wartet auf Feedback",
            status: "CASCADE_RUN_STATUS_IDLE",
            agentName: nil,
            parentConversationID: nil,
            nestingDepth: 0,
            notFullyIdle: false,
            stepCount: 5,
            lastModifiedTime: baseNow.addingTimeInterval(-40),
            workspaceURIs: nil
        )
        let waiting = AntigravitySessionReader.buildSession(from: idleRootRow, modelInfo: nil, now: baseNow)
        #expect(waiting.state == .waiting)
    }

    @Test func liestSQLiteUeberKopieUndIgnoriertDaemonOrdner() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("WingDeckAgyTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root.appendingPathComponent("conversations", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: root.appendingPathComponent("daemon", isDirectory: true), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        // daemon/*.json darf niemals eingelesen werden (synthetischer Platzhalter).
        try Data(#"{"token":"secret-do-not-read"}"#.utf8).write(
            to: root.appendingPathComponent("daemon/server.json")
        )

        let recentEpoch = Int64(baseNow.addingTimeInterval(-10).timeIntervalSince1970)
        let oldEpoch = Int64(baseNow.addingTimeInterval(-30 * 3600).timeIntervalSince1970)

        let summariesDB = root.appendingPathComponent("conversation_summaries.db")
        try executeSQL(at: summariesDB, sql: """
        CREATE TABLE conversation_summaries (
            conversation_id TEXT,
            title TEXT,
            status TEXT,
            agent_name TEXT,
            parent_conversation_id TEXT,
            nesting_depth INTEGER,
            not_fully_idle INTEGER,
            step_count INTEGER,
            last_modified_time INTEGER,
            workspace_uris TEXT
        );
        INSERT INTO conversation_summaries VALUES
            ('c-active', 'Synthetische Aufgabe', 'CASCADE_RUN_STATUS_RUNNING', 'research', '', 0, 0, 7, \(recentEpoch), '["file:///tmp/demo/RepoA"]'),
            ('c-old', 'Veraltete Aufgabe', 'CASCADE_RUN_STATUS_IDLE', '', '', 0, 0, 2, \(oldEpoch), '["file:///tmp/demo/RepoOld"]');
        """)

        let convDB = root.appendingPathComponent("conversations/c-active.db")
        // Hex für "gemini-4-neon"
        let hexModel = Data("gemini-4-neon".utf8).map { String(format: "%02X", $0) }.joined()
        try executeSQL(at: convDB, sql: """
        CREATE TABLE gen_metadata (id INTEGER, payload BLOB);
        INSERT INTO gen_metadata VALUES (1, X'\(hexModel)');
        """)

        let scanned = AntigravitySessionReader.scan(rootDirectories: [root], now: baseNow)
        #expect(scanned.count == 1)
        let first = try #require(scanned.first)
        #expect(first.id == "antigravity:c-active")
        #expect(first.model == "Gemini 4 Neon")
        #expect(first.project == "RepoA")
        #expect(first.state == .working)
    }

    private func executeSQL(at url: URL, sql: String) throws {
        var db: OpaquePointer?
        let openResult = sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        #expect(openResult == SQLITE_OK)
        defer { if let db { sqlite3_close(db) } }
        let execResult = sqlite3_exec(db, sql, nil, nil, nil)
        #expect(execResult == SQLITE_OK)
    }
}

// MARK: - Copilot Parser

struct CopilotSessionReaderTests {
    private let baseNow = Date(timeIntervalSince1970: 1_797_180_000)

    @Test func parstWorkspaceYamlUndEvents() throws {
        let yaml = """
        cwd: /tmp/demo/ServiceHub
        name: "Unit-Tests stabilisieren"
        client_name: copilot-cli
        created_at: 2026-12-13T17:00:00Z
        """
        let events = [
            #"{"type":"session.start","timestamp":"2026-12-13T17:00:00Z","data":{"selectedModel":"gpt-5.3-codex","reasoningEffort":"medium"}}"#,
            #"{"type":"tool.execution_start","timestamp":"2026-12-13T17:01:00Z","data":{"toolCallId":"tc-1","toolName":"Edit","arguments":{"file_path":"/tmp/demo/ServiceHub/Worker.swift"}}}"#,
        ].joined(separator: "\n")

        let session = try #require(CopilotSessionReader.parse(
            id: "cp-1",
            workspaceYAML: yaml,
            eventsHeadData: Data(events.utf8),
            eventsTailData: Data(events.utf8),
            fileModifiedAt: baseNow.addingTimeInterval(-12),
            now: baseNow
        ))

        #expect(session.id == "copilot:cp-1")
        #expect(session.tool == .copilot)
        #expect(session.title == "Unit-Tests stabilisieren")
        #expect(session.model == "GPT-5.3 Codex")
        #expect(session.effort == "medium")
        #expect(session.project == "ServiceHub")
        #expect(session.state == .working)
        #expect(session.activity == "Bearbeitet Worker.swift")
    }

    @Test func erkenntDelegationUndIdleWartezustand() throws {
        let yaml = """
        cwd: /tmp/demo/ServiceHub-review
        name: |
          Du bist ein delegierter Agent.
          # G-021: Schnittstelle pruefen
        """
        let events = [
            #"{"type":"session.start","timestamp":"2026-12-13T17:00:00Z","data":{"selectedModel":"claude-sonnet-4-6"}}"#,
            #"{"type":"session.idle","timestamp":"2026-12-13T17:02:00Z","data":{}}"#,
        ].joined(separator: "\n")

        let session = try #require(CopilotSessionReader.parse(
            id: "cp-2",
            workspaceYAML: yaml,
            eventsTailData: Data(events.utf8),
            fileModifiedAt: baseNow.addingTimeInterval(-45),
            now: baseNow
        ))

        #expect(session.isDelegated)
        #expect(session.title == "Delegiert · G-021 Schnittstelle pruefen")
        #expect(session.state == .waiting)
    }
}

// MARK: - Baumaufbau, Delegation, Sortierung & Aufbewahrung

struct AgentTreeTests {
    private let baseNow = Date(timeIntervalSince1970: 1_797_180_000)

    private func makeSession(
        id: String,
        tool: AgentTool = .claude,
        parentID: String? = nil,
        project: String? = "Projekt",
        projectPath: String? = "/tmp/demo/Projekt",
        isDelegated: Bool = false,
        state: AgentState = .working,
        startedOffset: TimeInterval = -300,
        updatedOffset: TimeInterval = -10
    ) -> AgentSession {
        AgentSession(
            id: id,
            tool: tool,
            parentID: parentID,
            title: "Sitzung \(id)",
            project: project,
            projectPath: projectPath,
            isDelegated: isDelegated,
            state: state,
            startedAt: baseNow.addingTimeInterval(startedOffset),
            updatedAt: baseNow.addingTimeInterval(updatedOffset)
        )
    }

    @Test func sortiertWartetVorArbeitetVorFertigUndNachUpdatedAt() {
        let finishedNew = makeSession(id: "f-new", state: .finished, updatedOffset: -5)
        let workingOld = makeSession(id: "w-old", state: .working, updatedOffset: -30)
        let workingNew = makeSession(id: "w-new", state: .working, updatedOffset: -5)
        let waitingOld = makeSession(id: "wait-old", state: .waiting, updatedOffset: -60)
        let waitingNew = makeSession(id: "wait-new", state: .waiting, updatedOffset: -25)

        let roots = AgentTree.build([finishedNew, workingOld, workingNew, waitingOld, waitingNew])
        #expect(roots.map(\.id) == ["wait-new", "wait-old", "w-new", "w-old", "f-new"])
    }

    @Test func haengtSubagentenUndDelegationenPerWorktreeGeschwisterEin() throws {
        let claudeRoot = makeSession(
            id: "claude:root",
            tool: .claude,
            project: "WingDeck",
            projectPath: "/tmp/demo/WingDeck",
            state: .working,
            startedOffset: -600,
            updatedOffset: -5
        )
        let claudeSub = makeSession(
            id: "claude-sub:1",
            tool: .claude,
            parentID: "claude:root",
            project: "WingDeck",
            projectPath: "/tmp/demo/WingDeck",
            state: .working,
            startedOffset: -200,
            updatedOffset: -8
        )
        let delegatedCodex = makeSession(
            id: "codex:del-1",
            tool: .codex,
            project: "WingDeck-agents",
            projectPath: "/tmp/demo/WingDeck-agents",
            isDelegated: true,
            state: .working,
            startedOffset: -180,
            updatedOffset: -3
        )
        let unmatchedDelegated = makeSession(
            id: "copilot:del-2",
            tool: .copilot,
            project: "AnderesProjekt",
            projectPath: "/tmp/demo/AnderesProjekt",
            isDelegated: true,
            state: .working,
            startedOffset: -100,
            updatedOffset: -2
        )

        let roots = AgentTree.build([claudeRoot, claudeSub, delegatedCodex, unmatchedDelegated])
        #expect(roots.count == 2)
        let rootClaudeNode = try #require(roots.first { $0.id == "claude:root" })
        #expect(rootClaudeNode.children.map(\.id) == ["codex:del-1", "claude-sub:1"])
        #expect(roots.contains { $0.id == "copilot:del-2" })
    }

    @Test func blendetAlteBeendeteNachZehnMinutenAusUndZaehltLetzteStunde() {
        let working = makeSession(id: "w1", state: .working, updatedOffset: -5)
        let waiting = makeSession(id: "wait1", state: .waiting, updatedOffset: -30)
        let finishedRecent = makeSession(id: "f-5m", state: .finished, updatedOffset: -300)
        let finishedHalfHour = makeSession(id: "f-30m", state: .finished, updatedOffset: -1800)
        let finishedOld = makeSession(id: "f-2h", state: .finished, updatedOffset: -7200)

        let all = [working, waiting, finishedRecent, finishedHalfHour, finishedOld]
        let visible = AgentTree.visibleNodes(from: all, now: baseNow)
        #expect(visible.map(\.id) == ["wait1", "w1", "f-5m"])

        let overview = AgentTree.overview(from: all, now: baseNow)
        #expect(overview.workingCount == 1)
        #expect(overview.waitingCount == 1)
        #expect(overview.finishedLastHourCount == 2)
        #expect(overview.subtitle == "1 aktiv · 1 wartet")
    }
}

// MARK: - Abschnitt-Reihenfolge

struct AgentDeckSectionTests {
    @Test func agentenIstErsterAbschnittMitHotkeyEins() {
        #expect(DeckSection.allCases.first == .agents)
        #expect(DeckSection.agents.title == "Agenten")
        #expect(DeckSection(number: 1) == .agents)
        #expect(DeckSection(number: 2) == .pulls)
        #expect(DeckSection(number: 3) == .system)
        #expect(DeckSection(number: 4) == .usage)
        #expect(DeckSection(number: 5) == .actions)
        #expect(DeckSection(number: 6) == .light)
        #expect(DeckSection(number: 7) == .robot)
        #expect(DeckSection(number: 8) == .power)
        #expect(DeckSection(number: 9) == .studyToday)
        #expect(DeckSection(storedValue: "Agenten") == .agents)
        #expect(DeckSection(storedValue: "System") == .system)
        #expect(DeckSection(storedValue: "Aktionen") == .actions)
        #expect(DeckSection(storedValue: "Deck") == .actions)
    }
}


struct AgentPrivacyTests {
    @Test func befehleNurMitProgrammUndErstemArgument() {
        #expect(AgentText.commandHead("curl -H 'Authorization: x' https://a.b") == "curl")
        #expect(AgentText.commandHead("/usr/bin/git status --short") == "git status")
        #expect(AgentText.commandHead("export TOKEN=abc") == "export")
        #expect(AgentText.shortParameter(fromJSONString: "const r = await x()", toolName: "exec") == nil)
        #expect(AgentActivity(tool: "mcp__ccd_turn__update_plan", summary: "").tool == "update_plan")
    }
}


struct AntigravityCLITests {
    @Test func frischerIdleLaufGiltAlsArbeitendMitOrdnerTitel() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let row = AntigravitySessionReader.SummaryRow(
            conversationID: "cli-1", title: "", status: "CASCADE_RUN_STATUS_IDLE", agentName: nil,
            parentConversationID: nil, nestingDepth: 0, notFullyIdle: false, stepCount: 11,
            lastModifiedTime: now.addingTimeInterval(-5), workspaceURIs: "[\"file:///tmp/BeispielApp\"]"
        )
        let session = AntigravitySessionReader.buildSession(from: row, modelInfo: nil, now: now)
        #expect(session.state == .working)
        #expect(session.title == "BeispielApp · CLI")
    }
}


struct AgentFixTests {
    @Test func sqliteDatumMitLeerzeichen() {
        let date = AgentDateParser.parseISO8601("2026-12-13 19:38:06.90895+00:00")
        #expect(date == AgentDateParser.parseISO8601("2026-12-13T19:38:06.908+00:00"))
        #expect(date != nil)
    }

    @Test func eingefuegterKontextIstKeinTitel() {
        #expect(AgentText.isInjectedContext("# AGENTS.md instructions for /x\n<INSTRUCTIONS>…"))
        #expect(AgentText.isInjectedContext("<environment_context>cwd</environment_context>"))
        #expect(!AgentText.isInjectedContext("Fix den Login-Bug"))
    }
}


struct AgyProcessModelTests {
    @Test func argumenteAuswerten() {
        let run = AgyProcessModels.parse(
            arguments: ["--mode", "accept-edits", "--model", "gemini-4-neon", "--effort", "high", "-p", "x"],
            workingDirectory: "/tmp/projekt"
        )
        #expect(run == .init(workingDirectory: "/tmp/projekt", model: "gemini-4-neon", effort: "high"))
        #expect(AgyProcessModels.parse(arguments: ["--hub", "--hub-port=1"], workingDirectory: nil) == nil)
        #expect(AgyProcessModels.parse(arguments: ["-p", "x"], workingDirectory: nil) == nil)
        #expect(AgyProcessModels.displayName("gemini-4-neon") == "Gemini 4 Neon")
    }

    @Test func passendenLaufWaehlen() {
        let a = AgyProcessModels.Run(workingDirectory: "/tmp/a", model: "m1", effort: nil)
        let b = AgyProcessModels.Run(workingDirectory: "/tmp/b", model: "m2", effort: nil)
        #expect(AgyProcessModels.match(projectPath: "/tmp/b", in: [a, b]) == b)
        #expect(AgyProcessModels.match(projectPath: "/tmp/c", in: [a, b]) == nil)
        #expect(AgyProcessModels.match(projectPath: nil, in: [a]) == nil)
        let unknown = AgyProcessModels.Run(workingDirectory: nil, model: "m3", effort: nil)
        #expect(AgyProcessModels.match(projectPath: "/tmp/x", in: [unknown]) == unknown)
    }
}

struct ChatGPTWorkReaderTests {
    @Test func zeigtAuftragVorKatalogeintragUndDanachNurDenTitel() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let day = root.appending(path: "2026/12/14")
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        let file = day.appending(path: "codex-desktop-test.log")
        let start = "2026-12-14T22:11:46.680Z info [browser-session-registry] IAB_LIFECYCLE prepared local Work session route conversationId=local-chatgpt:test windowId=1"
        try start.write(to: file, atomically: true, encoding: .utf8)
        let now = try #require(AgentDateParser.parseISO8601("2026-12-14T22:11:52.000Z"))
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        let url = root.appending(path: "codex.db")
        let live = ChatGPTWorkReader.scan(database: url, logs: root, now: now)
        #expect(live.count == 1)
        #expect(live.first?.state == .working)

        let end = start.replacingOccurrences(of: "prepared", with: "canceled")
            .replacingOccurrences(of: "46.680", with: "58.220")
        try (start + "\n" + end).write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        var db: OpaquePointer?
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let t = now.timeIntervalSince1970
        let sql = """
            CREATE TABLE active_chat_turns(thread_id, observed_at_ms);
            CREATE TABLE local_thread_catalog(thread_id, display_title, cwd, source_created_at,
                source_updated_at, missing_candidate, conversation_origin, source_kind);
            INSERT INTO local_thread_catalog VALUES
                ('work','Tests prüfen',NULL,\(t),\(t),0,'tpp','chatgpt'),
                ('chat','Privat',NULL,\(t),\(t),0,NULL,'chatgpt'),
                ('old','Entfernt',NULL,\(t),\(t),1,'tpp','chatgpt'),
                ('cli','CLI',NULL,\(t),\(t),0,NULL,'vscode');
            """
        try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        let result = ChatGPTWorkReader.scan(database: url, logs: root, now: now.addingTimeInterval(10))
        #expect(result.map(\.title) == ["Tests prüfen"])
        #expect(result.first?.state == .waiting)
        let meta = #"{"type":"session_meta","payload":{"id":"work","cwd":"/tmp/Projekt"}}"#
        let rollout = try #require(CodexSessionReader.parse(
            id: "rollout-test", tailData: Data(meta.utf8), fileModifiedAt: now, now: now
        ))
        #expect(AgentStore.codexSessions(rollouts: [rollout], desktop: result) == [rollout])
        // Auch ohne Abschlusszeile darf die temporäre Route keine zweite Karte erzeugen.
        let uuid = "00000000-0000-4000-8000-000000000001"
        let sync = "2026-12-14T22:11:50.000Z info IAB_LIFECYCLE received browser sidebar owner sync conversationId=client-new-thread:1 ownerRoutePath=/c/"
        try [start, sync + "local-chatgpt%3Atest", sync + uuid].joined(separator: "\n")
            .write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        let update = "UPDATE local_thread_catalog SET thread_id = '\(uuid)' WHERE thread_id = 'work'"
        try #require(sqlite3_exec(db, update, nil, nil, nil) == SQLITE_OK)
        let merged = ChatGPTWorkReader.scan(database: url, logs: root, now: now)
        #expect(merged.map(\.id) == ["codex:" + uuid])
        let later = ChatGPTWorkReader.scan(database: url, logs: root, now: now.addingTimeInterval(130))
        #expect(later.first?.state == .finished)
    }
}


struct AntigravityTranscriptTests {
    private let now = Date(timeIntervalSince1970: 1_797_180_000)
    private let id = "00000000-0000-4000-8000-000000000001"
    private let childID = "00000000-0000-4000-8000-000000000002"

    private let prompt = #"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","created_at":"2026-12-13T17:00:00Z","content":"<USER_REQUEST>\nLogin reparieren\n</USER_REQUEST>\n<USER_SETTINGS_CHANGE>\nThe user changed setting `Model Selection` from None to Gemini 3.5 Flash (High). Mehr Text.\n</USER_SETTINGS_CHANGE>"}"#
    private let command = #"{"step_index":2,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-13T17:00:05Z","thinking":"geheim","tool_calls":[{"name":"run_command","args":{"CommandLine":"\"cd app && swift test\"","Cwd":"\"/tmp/demo/Login\"","toolSummary":"\"Login-Tests\""}}]}"#
    private let answer = #"{"step_index":3,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-13T17:01:00Z","content":"Fertig."}"#

    private func transcript(_ lines: String..., age: TimeInterval) throws -> AntigravityTranscript {
        let data = Data(lines.joined(separator: "\n").utf8)
        return try #require(AntigravityTranscript.parse(headData: data, tailData: data, modifiedAt: now.addingTimeInterval(-age)))
    }

    private func write(_ lines: [String], id: String, root: URL, age: TimeInterval) throws {
        let logs = root.appendingPathComponent("brain/\(id)/.system_generated/logs", isDirectory: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        let file = logs.appendingPathComponent("transcript.jsonl")
        try lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: file.path)
    }

    @Test func liestAuftragModellUndTaetigkeit() throws {
        let result = try transcript(prompt, command, age: 5)
        #expect(result.title == "Login reparieren")
        #expect(result.model == "Gemini 3.5 Flash")
        #expect(result.effort == "high")
        #expect(result.workingDirectory == "/tmp/demo/Login")
        #expect(result.activities.map(\.displayLine) == ["Führt Tests aus – Login-Tests"])
        #expect(!result.turnEnded)
    }

    @Test func findetSitzungenAllerOrdnerAuchOhneZusammenfassung() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let app = base.appendingPathComponent("antigravity")
        let cli = base.appendingPathComponent("antigravity-cli")
        let spawn = #"{"step_index":3,"source":"MODEL","type":"INVOKE_SUBAGENT","status":"DONE","content":"Created the following subagents:\n{\"conversationId\":\"\#(childID)\"}"}"#
        try write([prompt, command, spawn], id: id, root: cli, age: 200)
        try write([prompt, command], id: childID, root: cli, age: 5)
        // Alte Kopie derselben Unterhaltung in einem zweiten Ordner.
        try write([prompt, answer], id: id, root: app, age: 4000)

        let sessions = AntigravitySessionReader.scan(rootDirectories: [app, cli], now: now)
        #expect(sessions.count == 2)
        let root = try #require(sessions.first { $0.id == "antigravity:\(id)" })
        // 200 s ohne neue Zeile, aber der Befehl läuft noch.
        #expect(root.state == .working)
        #expect(root.title == "Login reparieren")
        #expect(root.project == "Login")
        #expect(sessions.first { $0.id == "antigravity:\(childID)" }?.parentID == root.id)
    }

    @Test func zustandFolgtDemProtokoll() throws {
        func state(_ transcript: AntigravityTranscript, status: String, rowAge: TimeInterval) -> AgentState {
            let row = AntigravitySessionReader.SummaryRow(
                conversationID: id, title: "", status: status, agentName: nil, parentConversationID: nil,
                nestingDepth: 0, notFullyIdle: false, stepCount: 0,
                lastModifiedTime: now.addingTimeInterval(-rowAge), workspaceURIs: nil
            )
            return AntigravitySessionReader.state(for: row, transcript: transcript, isRoot: true, now: now)
        }
        let idle = "CASCADE_RUN_STATUS_IDLE"
        #expect(state(try transcript(prompt, command, age: 300), status: idle, rowAge: 400) == .working)
        #expect(state(try transcript(prompt, command, age: 700), status: idle, rowAge: 700) == .finished)
        #expect(state(try transcript(prompt, command, answer, age: 60), status: idle, rowAge: 60) == .waiting)
        #expect(state(try transcript(prompt, command, answer, age: 300), status: idle, rowAge: 300) == .finished)
        // Veraltetes RUNNING in der Zusammenfassung hält eine fertige Sitzung nicht am Leben.
        #expect(state(try transcript(prompt, answer, age: 300), status: "CASCADE_RUN_STATUS_RUNNING", rowAge: 900) == .finished)
        let question = #"{"step_index":4,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","tool_calls":[{"name":"ask_question","args":{}}]}"#
        #expect(state(try transcript(prompt, question, age: 60), status: idle, rowAge: 60) == .waiting)
    }

    @Test func liestZusammenfassungMitFehlendenSpalten() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: url) }
        var db: OpaquePointer?
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
            CREATE TABLE conversation_summaries (conversation_id TEXT, title TEXT, last_modified_time INTEGER);
            INSERT INTO conversation_summaries VALUES ('a', 'Titel', 1797180000);
            """
        try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        let rows = try #require(AntigravitySessionReader.readSummaryRows(fromDatabaseAt: url))
        #expect(rows.map(\.title) == ["Titel"])
        #expect(rows.first?.workspaceURIs == nil)
    }

    /// `agy` räumt beim Beenden die `-wal`-Datei weg; die Datenbank bleibt aber im WAL-Modus.
    @Test func liestZusammenfassungImWALModusOhneBegleitdateien() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).db")
        defer {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }
        var db: OpaquePointer?
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        let sql = """
            PRAGMA journal_mode=WAL;
            CREATE TABLE conversation_summaries (conversation_id TEXT, title TEXT, last_modified_time INTEGER);
            INSERT INTO conversation_summaries VALUES ('a', 'Titel', 1797180000);
            """
        try #require(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        try #require(sqlite3_close(db) == SQLITE_OK)
        try? FileManager.default.removeItem(atPath: url.path + "-wal")
        try? FileManager.default.removeItem(atPath: url.path + "-shm")

        let rows = SQLiteCopy.withCopiedDatabase(at: url) { AntigravitySessionReader.readSummaryRows(fromDatabaseAt: $0) }
        #expect(rows?.map(\.title) == ["Titel"])
    }

    @Test func abgebrochenerSchrittBeendetDieArbeit() throws {
        let canceled = #"{"step_index":4,"source":"MODEL","type":"GENERIC","status":"CANCELED","content":"Abgebrochen"}"#
        #expect(try transcript(prompt, command, canceled, age: 60).turnEnded)
        #expect(try !transcript(prompt, command, canceled, command, age: 60).turnEnded)
    }

    @Test func titelOhnePlanBefehl() throws {
        let plan = #"{"step_index":0,"source":"USER_EXPLICIT","type":"USER_INPUT","status":"DONE","content":"<USER_REQUEST>\n/plan Login reparieren\n</USER_REQUEST>"}"#
        #expect(try transcript(plan, age: 5).title == "Login reparieren")
    }
}

struct AgentActivityPhraseTests {
    @Test(arguments: [
        ("cd /tmp/app && FOO=1 swift test 2>&1 | tail -5", "Führt Tests aus"),
        ("bash -lc 'cd app; git -C x push'", "Lädt Commits hoch"),
        ("bash -lc cd app && rg foo", "Durchsucht Dateien"),
        ("# don't\nnpm run build", "Baut das Projekt"),
        ("npx vitest run", "Führt Tests aus"),
        ("cat > a.txt <<'EOF'\nx\nEOF", "Schreibt eine Datei"),
        ("xcodebuild -scheme App test", "Führt Tests aus"),
        ("meintool --token abc", "Führt einen Befehl aus"),
    ])
    func befehle(befehl: String, erwartet: String) {
        #expect(AgentActivityPhrase.command(befehl).headline == erwartet)
    }

    @Test func werkzeugeAllerAgenten() {
        func line(_ tool: String, _ input: [String: Any] = [:]) -> String { AgentActivity(tool: tool, input: input).displayLine }
        #expect(line("Read", ["file_path": "/a/README.md"]) == "Liest README.md")
        #expect(line("view_file", ["AbsolutePath": "/a/README.md"]) == "Liest README.md")
        #expect(line("replace_file_content", ["TargetFile": "/a/B.swift"]) == "Bearbeitet B.swift")
        #expect(line("Bash", ["command": "foo", "description": "Server prüfen"]) == "Führt einen Befehl aus – Server prüfen")
        #expect(line("mcp__claude_ai_Figma__get_screenshot") == "Nutzt Figma: get screenshot")
        #expect(line("read_file", ["Path": "/a/README.md"]) == "Liest README.md")
        #expect(line("update_steps") == "Aktualisiert die Aufgabenliste")
        #expect(line("update_focus") == "Beginnt den nächsten Schritt")
        #expect(line("neues_werkzeug") == "Nutzt das Werkzeug „neues werkzeug“")
    }

    @Test func zeigtKeineGeheimnisse() {
        #expect(AgentText.commandHead("echo 'a; geheim'") == "echo")
        #expect(AgentText.commandHead("cd x && curl -H 'k; geheim' https://a.b") == "curl")
        let search = AgentActivity(tool: "grep_search", input: ["Query": "geheim", "toolSummary": "geheim"])
        #expect(!search.displayLine.contains("geheim"))
    }

    @Test func beendeteSitzungNenntLetzteTaetigkeit() {
        let activity = AgentActivity(tool: "Edit", input: ["file_path": "A.swift"])
        var session = AgentSession(
            id: "x", tool: .claude, title: "T", state: .working, activity: activity.displayLine,
            activities: [activity], startedAt: .now, updatedAt: .now
        )
        #expect(session.statusLine == "Bearbeitet A.swift")
        session.state = .finished
        #expect(session.statusLine == "Zuletzt: Bearbeitet A.swift")
    }
}
