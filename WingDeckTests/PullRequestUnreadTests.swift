//
//  PullRequestUnreadTests.swift
//  WingDeckTests
//
//  Tests für den Lesestand der Pull Requests: was als ungelesen gilt und wie der Store
//  ihn speichert. Nur neutrale Beispieldaten.
//

import Foundation
import Testing
@testable import WingDeck

struct PullRequestUnreadTests {
    private func pr(
        _ number: Int = 1,
        commits: Int = 2,
        comments: Int = 1,
        reviews: Int = 0,
        oid: String = "aaa"
    ) -> PullRequest {
        var pr = PullRequest(
            repo: "alice/app-core", number: number, title: "Beispiel-PR",
            url: URL(string: "https://github.com/alice/app-core/pull/\(number)")!,
            isDraft: false, createdAt: .distantPast, updatedAt: .distantPast,
            additions: 1, deletions: 1, changedFiles: 1, author: "alice",
            headRef: "feature/test", baseRef: "main", mergeable: "MERGEABLE",
            mergeStateStatus: "CLEAN", reviewDecision: nil, viewerCanUpdate: true,
            reviewRequestedFromViewer: false, checksState: nil, checks: [], mergeMethods: [.merge]
        )
        pr.commitCount = commits
        pr.commentCount = comments
        pr.reviewCount = reviews
        pr.headOid = oid
        return pr
    }

    private func seen(_ pr: PullRequest) -> PRSeenState { PRSeenState(pr) }

    private func makeDefaults() -> UserDefaults {
        let name = "WingDeckTests.unread.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func unbekannterPRIstNeu() {
        #expect(PRUnread.compute(pr: pr(), seen: nil)?.labels == ["NEU"])
    }

    @Test func unveraendertIstGelesen() {
        #expect(PRUnread.compute(pr: pr(), seen: seen(pr())) == nil)
    }

    @Test func zuwaechseMitEinzahlUndMehrzahl() {
        let unread = PRUnread.compute(pr: pr(commits: 4, comments: 2, reviews: 1, oid: "bbb"), seen: seen(pr()))
        #expect(unread?.labels == ["2 Commits", "1 Kommentar", "1 Review"])
    }

    @Test func forcePushOhneMehrCommits() {
        let unread = PRUnread.compute(pr: pr(oid: "bbb"), seen: seen(pr()))
        #expect(unread?.labels == ["neuer Stand"])
    }

    @Test func gesunkeneAnzahlMarkiertNichts() {
        #expect(PRUnread.compute(pr: pr(comments: 0), seen: seen(pr())) == nil)
    }

    @Test func ersterStartGiltAlsGelesen() {
        let store = PullRequestStore(defaults: makeDefaults())
        store.apply([pr(1), pr(2)])
        #expect(store.unreadCount == 0)
    }

    @Test func neuerPRUndAenderungSindUngelesenBisGelesen() {
        let defaults = makeDefaults()
        let store = PullRequestStore(defaults: defaults)
        store.apply([pr(1)])
        store.apply([pr(1, comments: 3), pr(2)])
        #expect(store.unreadCount == 2)

        store.markRead(pr(1, comments: 3))
        #expect(store.unread(for: pr(1, comments: 3)) == nil)
        #expect(store.unreadCount == 1)

        store.markAllRead()
        #expect(store.unreadCount == 0)
    }

    @Test func lesestandUebersteherNeustart() {
        let defaults = makeDefaults()
        PullRequestStore(defaults: defaults).apply([pr(1)])
        let restarted = PullRequestStore(defaults: defaults)
        restarted.apply([pr(1, commits: 3, oid: "bbb")])
        #expect(restarted.unread(for: pr(1, commits: 3, oid: "bbb"))?.labels == ["1 Commit"])
    }

    @Test func geschlossenePRsWerdenEntfernt() {
        let defaults = makeDefaults()
        let store = PullRequestStore(defaults: defaults)
        store.apply([pr(1), pr(2)])
        store.apply([pr(1)])
        store.apply([pr(1), pr(2)])
        #expect(store.unread(for: pr(2))?.isNew == true)
    }

    @Test func beschaedigterLesestandWieErsterStart() {
        let defaults = makeDefaults()
        defaults.set(Data("kaputt".utf8), forKey: PullRequestStore.seenKey)
        let store = PullRequestStore(defaults: defaults)
        store.apply([pr(1)])
        #expect(store.unreadCount == 0)
    }

    @Test func parserLiestZaehlerUndHeadCommit() throws {
        let json = """
        {"data": {"viewer": {"login": "alice", "repositories": {"nodes": [{
          "nameWithOwner": "alice/app-core",
          "pullRequests": {"nodes": [{
            "number": 5, "title": "Beispiel", "url": "https://github.com/alice/app-core/pull/5",
            "createdAt": "2026-12-10T10:00:00Z", "updatedAt": "2026-12-11T10:00:00Z",
            "headRefOid": "abc123",
            "comments": {"totalCount": 3}, "reviews": {"totalCount": 2},
            "commits": {"totalCount": 7, "nodes": []}
          }]}
        }]}}}}
        """
        let parsed = try #require(try PullRequestParser.parse(Data(json.utf8)).prs.first)
        #expect(PRSeenState(parsed) == PRSeenState(pr(commits: 7, comments: 3, reviews: 2, oid: "abc123")))
    }
}
