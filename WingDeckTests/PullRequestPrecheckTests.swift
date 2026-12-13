//
//  PullRequestPrecheckTests.swift
//  WingDeckTests
//
//  Tests für die günstige Vorabprüfung: Signatur aus der GraphQL-Antwort und die
//  Entscheidung, wann die teure Vollabfrage nötig ist. Nur neutrale Beispieldaten.
//

import Foundation
import Testing
@testable import WingDeck

struct PullRequestPrecheckTests {
    private let now = Date(timeIntervalSince1970: 1_797_180_000)

    private func repo(_ name: String, count: Int, updated: String?) -> String {
        let nodes = updated.map { "{\"updatedAt\": \"\($0)\"}" } ?? ""
        return """
        {"nameWithOwner": "\(name)", "pullRequests": {"totalCount": \(count)}, "latest": {"nodes": [\(nodes)]}}
        """
    }

    private func response(_ repos: [String]) -> Data {
        Data("""
        {"data": {"viewer": {"repositories": {"nodes": [\(repos.joined(separator: ","))]}}}}
        """.utf8)
    }

    private func signature(count: Int = 1, updatedOffset: TimeInterval = -600) -> PullRequestSignature {
        PullRequestSignature(entries: [
            .init(repo: "alice/app-core", openCount: count, latestUpdatedAt: now.addingTimeInterval(updatedOffset))
        ])
    }

    private func needs(
        previous: PullRequestSignature?,
        current: PullRequestSignature,
        age: TimeInterval?,
        pending: Bool = false
    ) -> Bool {
        PullRequestPrecheck.needsFullRefresh(
            previous: previous,
            current: current,
            lastFullRefreshAt: age.map { now.addingTimeInterval(-$0) },
            hasPendingChecks: pending,
            now: now
        )
    }

    @Test func parstSignaturOhneLeereReposUndNullEintraege() throws {
        let data = response([
            repo("bob/web", count: 2, updated: "2026-12-12T10:00:00Z"),
            "null",
            repo("alice/leer", count: 0, updated: nil),
            repo("alice/app-core", count: 1, updated: "2026-12-11T09:00:00Z"),
        ])
        let parsed = try PullRequestPrecheck.parse(data)
        #expect(parsed.entries.map(\.repo) == ["alice/app-core", "bob/web"])
        #expect(parsed.entries.map(\.openCount) == [1, 2])
        #expect(parsed.entries[0].latestUpdatedAt == PullRequestParser.parseISO8601("2026-12-11T09:00:00Z"))
    }

    @Test func reihenfolgeDerReposSpieltKeineRolle() throws {
        let a = repo("alice/app-core", count: 1, updated: "2026-12-11T09:00:00Z")
        let b = repo("bob/web", count: 2, updated: "2026-12-12T10:00:00Z")
        #expect(try PullRequestPrecheck.parse(response([a, b])) == PullRequestPrecheck.parse(response([b, a])))
    }

    @Test func leereRepoListeErgibtLeereSignatur() throws {
        #expect(try PullRequestPrecheck.parse(response([])).entries.isEmpty)
    }

    @Test func fehlerAntwortUndFehlenderViewerWerfen() {
        #expect(throws: (any Error).self) {
            try PullRequestPrecheck.parse(Data(#"{"errors": [{"message": "rate limited"}]}"#.utf8))
        }
        #expect(throws: (any Error).self) {
            try PullRequestPrecheck.parse(Data(#"{"data": {}}"#.utf8))
        }
    }

    @Test func ohneBekannteSignaturIstVollabfrageNoetig() {
        #expect(needs(previous: nil, current: signature(), age: nil))
    }

    @Test func geaenderteSignaturLoestVollabfrageAus() {
        #expect(needs(previous: signature(), current: signature(count: 2), age: 1))
        #expect(needs(previous: signature(), current: signature(updatedOffset: -1), age: 1))
    }

    @Test func gleicheSignaturErstNachFuenfMinutenNeuLaden() {
        #expect(!needs(previous: signature(), current: signature(), age: 299))
        #expect(needs(previous: signature(), current: signature(), age: 300))
    }

    @Test func ausstehendeChecksLadenNachSechzigSekunden() {
        #expect(!needs(previous: signature(), current: signature(), age: 59, pending: true))
        #expect(needs(previous: signature(), current: signature(), age: 60, pending: true))
    }

    @Test func intervallIstDreissigSekunden() {
        #expect(PullRequestPrecheck.interval == .seconds(30))
    }
}
