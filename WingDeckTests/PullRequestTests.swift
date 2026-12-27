//
//  PullRequestTests.swift
//  WingDeckTests
//
//  Tests für GraphQL-Parser, PR-Status-Priorität, Merge-Sperrgründe, Sortierung,
//  Repo-Anzeige, bevorzugte Merge-Methode und Fehlerabbildung. Nur neutrale Beispieldaten.
//

import Foundation
import Testing
@testable import WingDeck

struct PullRequestTests {
    private let baseNow = Date(timeIntervalSince1970: 1_797_180_000)

    private func makePR(
        repo: String = "alice/app-core",
        number: Int = 1,
        title: String = "Beispiel-PR",
        isDraft: Bool = false,
        createdOffset: TimeInterval = -3600,
        updatedOffset: TimeInterval = -600,
        author: String = "alice",
        mergeable: String = "MERGEABLE",
        mergeStateStatus: String = "CLEAN",
        reviewDecision: String? = "APPROVED",
        viewerCanUpdate: Bool = true,
        reviewRequestedFromViewer: Bool = false,
        checksState: String? = "SUCCESS",
        checks: [PullRequest.Check] = [],
        mergeMethods: [MergeMethod] = [.merge, .squash, .rebase]
    ) -> PullRequest {
        PullRequest(
            repo: repo,
            number: number,
            title: title,
            url: URL(string: "https://github.com/\(repo)/pull/\(number)")!,
            isDraft: isDraft,
            createdAt: baseNow.addingTimeInterval(createdOffset),
            updatedAt: baseNow.addingTimeInterval(updatedOffset),
            additions: 42,
            deletions: 7,
            changedFiles: 3,
            author: author,
            headRef: "feature/test",
            baseRef: "main",
            mergeable: mergeable,
            mergeStateStatus: mergeStateStatus,
            reviewDecision: reviewDecision,
            viewerCanUpdate: viewerCanUpdate,
            reviewRequestedFromViewer: reviewRequestedFromViewer,
            checksState: checksState,
            checks: checks,
            mergeMethods: mergeMethods
        )
    }

    @Test func parstGraphQLFixtureMitFeldernChecksUndMethoden() throws {
        let json = """
        {
          "data": {
            "viewer": {
              "login": "alice",
              "repositories": {
                "nodes": [
                  {
                    "nameWithOwner": "alice/app-core",
                    "mergeCommitAllowed": false,
                    "squashMergeAllowed": true,
                    "rebaseMergeAllowed": true,
                    "pullRequests": {
                      "nodes": [
                        {
                          "number": 12,
                          "title": "Caching im Client ergänzen",
                          "url": "https://github.com/alice/app-core/pull/12",
                          "isDraft": false,
                          "createdAt": "2026-12-13T10:00:00Z",
                          "updatedAt": "2026-12-13T12:30:00Z",
                          "additions": 120,
                          "deletions": 30,
                          "changedFiles": 5,
                          "author": { "login": "alice" },
                          "headRefName": "feat/cache",
                          "baseRefName": "main",
                          "mergeable": "MERGEABLE",
                          "mergeStateStatus": "CLEAN",
                          "reviewDecision": "APPROVED",
                          "viewerCanUpdate": true,
                          "reviewRequests": { "nodes": [] },
                          "commits": {
                            "nodes": [
                              {
                                "commit": {
                                  "statusCheckRollup": {
                                    "state": "SUCCESS",
                                    "contexts": {
                                      "nodes": [
                                        { "name": "Build", "conclusion": "SUCCESS", "status": "COMPLETED" },
                                        { "name": "Lint", "conclusion": "SKIPPED", "status": "COMPLETED" },
                                        { "context": "deploy/preview", "state": "SUCCESS" }
                                      ]
                                    }
                                  }
                                }
                              }
                            ]
                          }
                        }
                      ]
                    }
                  },
                  {
                    "nameWithOwner": "acme-org/web-portal",
                    "mergeCommitAllowed": true,
                    "squashMergeAllowed": true,
                    "rebaseMergeAllowed": false,
                    "pullRequests": {
                      "nodes": [
                        {
                          "number": 7,
                          "title": "Navigation barrierefrei umbauen",
                          "url": "https://github.com/acme-org/web-portal/pull/7",
                          "isDraft": false,
                          "createdAt": "2026-12-12T08:00:00Z",
                          "updatedAt": "2026-12-13T11:00:00Z",
                          "additions": 85,
                          "deletions": 14,
                          "changedFiles": 3,
                          "author": { "login": "bob" },
                          "headRefName": "feat/a11y-nav",
                          "baseRefName": "main",
                          "mergeable": "MERGEABLE",
                          "mergeStateStatus": "BLOCKED",
                          "reviewDecision": "REVIEW_REQUIRED",
                          "viewerCanUpdate": true,
                          "reviewRequests": {
                            "nodes": [
                              { "requestedReviewer": {} },
                              { "requestedReviewer": { "login": "Alice" } }
                            ]
                          },
                          "commits": {
                            "nodes": [
                              {
                                "commit": {
                                  "statusCheckRollup": {
                                    "state": "PENDING",
                                    "contexts": {
                                      "nodes": [
                                        { "name": "Tests", "conclusion": null, "status": "IN_PROGRESS" },
                                        { "context": "security/scan", "state": "FAILURE" }
                                      ]
                                    }
                                  }
                                }
                              }
                            ]
                          }
                        }
                      ]
                    }
                  }
                ]
              }
            }
          }
        }
        """

        let parsed = try PullRequestParser.parse(Data(json.utf8))
        #expect(parsed.viewer == "alice")
        #expect(parsed.prs.count == 2)

        // Review vom Viewer angefragt kommt zuerst, auch wenn älter als der fertige PR.
        let first = parsed.prs[0]
        #expect(first.id == "acme-org/web-portal#7")
        #expect(first.author == "bob")
        #expect(first.reviewRequestedFromViewer)
        #expect(first.checksState == "PENDING")
        #expect(first.checks == [
            PullRequest.Check(name: "Tests", state: .pending),
            PullRequest.Check(name: "security/scan", state: .failure),
        ])
        #expect(first.mergeMethods == [.merge, .squash])
        #expect(first.preferredMergeMethod == .merge)
        #expect(first.status == .ciRunning)
        #expect(first.mergeBlockReason == "durch Regeln blockiert")

        let second = parsed.prs[1]
        #expect(second.id == "alice/app-core#12")
        #expect(second.title == "Caching im Client ergänzen")
        #expect(second.additions == 120)
        #expect(second.deletions == 30)
        #expect(second.changedFiles == 5)
        #expect(second.headRef == "feat/cache")
        #expect(second.baseRef == "main")
        #expect(!second.reviewRequestedFromViewer)
        #expect(second.checks == [
            PullRequest.Check(name: "Build", state: .success),
            PullRequest.Check(name: "Lint", state: .neutral),
            PullRequest.Check(name: "deploy/preview", state: .success),
        ])
        #expect(second.mergeMethods == [.squash, .rebase])
        #expect(second.preferredMergeMethod == .squash)
        #expect(second.status == .ready)
        #expect(second.mergeBlockReason == nil)
    }

    @Test func statusPrioritaetNachSpezifikation() {
        // Entwurf schlägt alles andere.
        let draft = makePR(
            isDraft: true,
            mergeable: "CONFLICTING",
            reviewDecision: "CHANGES_REQUESTED",
            checksState: "PENDING"
        )
        #expect(draft.status == .draft)
        #expect(draft.status.title == "Entwurf")

        // Konflikt schlägt CI läuft / CI rot / Review.
        let conflict = makePR(
            mergeable: "CONFLICTING",
            reviewDecision: "CHANGES_REQUESTED",
            checksState: "PENDING"
        )
        #expect(conflict.status == .conflict)
        #expect(conflict.status.title == "Konflikt")

        let dirty = makePR(mergeStateStatus: "DIRTY", checksState: "FAILURE")
        #expect(dirty.status == .conflict)

        // CI läuft schlägt CI rot und Review.
        let ciRunning = makePR(
            reviewDecision: "CHANGES_REQUESTED",
            checksState: "PENDING",
            checks: [PullRequest.Check(name: "Lint", state: .failure)]
        )
        #expect(ciRunning.status == .ciRunning)
        #expect(ciRunning.status.title == "CI läuft")

        // CI rot schlägt Änderungen erbeten und Review nötig.
        let ciFailed = makePR(reviewDecision: "CHANGES_REQUESTED", checksState: "FAILURE")
        #expect(ciFailed.status == .ciFailed)
        #expect(ciFailed.status.title == "CI rot")

        // Änderungen erbeten schlägt Review nötig.
        let changes = makePR(reviewDecision: "CHANGES_REQUESTED", checksState: "SUCCESS")
        #expect(changes.status == .changesRequested)
        #expect(changes.status.title == "Änderungen erbeten")

        // Review nötig vor bereit.
        let reviewNeeded = makePR(reviewDecision: "REVIEW_REQUIRED", checksState: "SUCCESS")
        #expect(reviewNeeded.status == .reviewRequired)
        #expect(reviewNeeded.status.title == "Review nötig")

        // Bereit (freigegeben oder ohne Review-Pflicht).
        let ready = makePR(reviewDecision: nil, checksState: "SUCCESS")
        #expect(ready.status == .ready)
        #expect(ready.status.title == "bereit")
    }

    @Test func mergeBlockReasonFuerAlleSperrgruende() {
        #expect(makePR(isDraft: true).mergeBlockReason == "Entwurf")
        #expect(makePR(mergeable: "CONFLICTING").mergeBlockReason == "Konflikt")
        #expect(makePR(mergeStateStatus: "DIRTY").mergeBlockReason == "Konflikt")
        #expect(makePR(viewerCanUpdate: false).mergeBlockReason == "keine Rechte")
        #expect(makePR(mergeStateStatus: "BLOCKED").mergeBlockReason == "durch Regeln blockiert")
        #expect(makePR(checksState: "FAILURE").mergeBlockReason == "CI fehlgeschlagen")
        #expect(
            makePR(checksState: "SUCCESS", checks: [PullRequest.Check(name: "Test", state: .failure)]).mergeBlockReason
                == "CI fehlgeschlagen"
        )
        #expect(makePR(mergeMethods: []).mergeBlockReason == "keine Merge-Methode erlaubt")
        #expect(makePR().mergeBlockReason == nil)
    }

    @Test func sortiertReviewAngefragtVorBereitVorRestUndNachUpdatedAt() {
        let restNew = makePR(number: 1, updatedOffset: -10, reviewDecision: "CHANGES_REQUESTED")
        let restOld = makePR(number: 2, updatedOffset: -200, reviewDecision: "REVIEW_REQUIRED")
        let readyOld = makePR(number: 3, updatedOffset: -300, reviewDecision: "APPROVED")
        let readyNew = makePR(number: 4, updatedOffset: -50, reviewDecision: "APPROVED")
        let reviewOld = makePR(
            number: 5,
            updatedOffset: -600,
            reviewDecision: "REVIEW_REQUIRED",
            reviewRequestedFromViewer: true
        )
        let reviewNew = makePR(
            number: 6,
            updatedOffset: -120,
            reviewDecision: "REVIEW_REQUIRED",
            reviewRequestedFromViewer: true
        )

        let sorted = PullRequestParser.sorted([restOld, readyOld, restNew, reviewOld, readyNew, reviewNew])
        #expect(sorted.map(\.number) == [6, 5, 4, 3, 1, 2])
    }

    @Test func displayRepoEntferntViewerPraefix() {
        #expect(PullRequestParser.displayRepo("alice/app-core", viewer: "alice") == "app-core")
        #expect(PullRequestParser.displayRepo("Alice/app-core", viewer: "alice") == "app-core")
        #expect(PullRequestParser.displayRepo("acme-org/app-core", viewer: "alice") == "acme-org/app-core")
        #expect(PullRequestParser.displayRepo("alice/app-core", viewer: "") == "alice/app-core")
    }

    @Test func bevorzugteMergeMethodeUndFlags() {
        #expect(makePR(mergeMethods: [.rebase, .squash, .merge]).preferredMergeMethod == .merge)
        #expect(makePR(mergeMethods: [.rebase, .squash]).preferredMergeMethod == .squash)
        #expect(makePR(mergeMethods: [.rebase]).preferredMergeMethod == .rebase)
        #expect(makePR(mergeMethods: []).preferredMergeMethod == nil)

        #expect(MergeMethod.merge.flag == "--merge")
        #expect(MergeMethod.squash.flag == "--squash")
        #expect(MergeMethod.rebase.flag == "--rebase")
    }

    @Test func approveNurBeiFremdemAutor() {
        let own = makePR(author: "alice")
        let ownUpper = makePR(author: "Alice")
        let foreign = makePR(author: "bob")

        #expect(!own.canApprove(viewer: "alice"))
        #expect(!ownUpper.canApprove(viewer: "alice"))
        #expect(foreign.canApprove(viewer: "alice"))
        #expect(!foreign.canApprove(viewer: ""))
    }

    @Test func fehlerAbbildungUndGraphQLError() {
        let notFound = UsageError(message: "gh nicht gefunden")
        #expect(PullRequestStore.friendlyErrorMessage(for: notFound) == PullRequestStore.authErrorMessage)

        let notLoggedIn = UsageError(message: "gh Fehler 1: To get started with GitHub CLI, please run: gh auth login")
        #expect(PullRequestStore.friendlyErrorMessage(for: notLoggedIn) == PullRequestStore.authErrorMessage)

        let other = UsageError(message: "Netzwerkfehler")
        #expect(PullRequestStore.friendlyErrorMessage(for: other) == "Netzwerkfehler")

        let errorJSON = #"{"errors":[{"message":"Bad credentials"}]}"#
        #expect(throws: PullRequestError(message: "Bad credentials")) {
            _ = try PullRequestParser.parse(Data(errorJSON.utf8))
        }
    }
}

struct HotkeyDescriptionTests {
    @Test func beschreibungFolgtSeiten() {
        let text = GlobalHotKeys.descriptions.last?.1 ?? ""
        #expect(text == "Zum Abschnitt (Mac 1–4 · Deck 5 · Zuhause 6–8 · Studium 9)")
    }
}

struct PullRequestCommentTests {
    @Test func unterhaltungParsen() throws {
        let json = """
        {"data":{"repository":{"pullRequest":{
          "comments":{"nodes":[{"id":"c1","author":{"login":"anna"},"body":"Erster","createdAt":"2026-01-01T10:00:00Z"}]},
          "reviews":{"nodes":[
            {"id":"r1","author":{"login":"ben"},"body":"","state":"COMMENTED","submittedAt":"2026-01-01T11:00:00Z",
             "comments":{"nodes":[{"id":"i1","author":{"login":"ben"},"body":"Hier","path":"a.swift","line":3,"createdAt":"2026-01-01T11:00:00Z"}]}},
            {"id":"r2","author":null,"body":"","state":"APPROVED","submittedAt":"2026-01-01T12:00:00Z","comments":{"nodes":[]}}
          ]}
        }}}}
        """
        let comments = try PullRequestCommentParser.parse(Data(json.utf8))
        #expect(comments.map(\.id) == ["c1", "i1", "r2"])
        #expect(comments[1].kind == .inline(path: "a.swift", line: 3))
        #expect(comments[2].kind == .review(state: "APPROVED"))
        #expect(comments[2].author == "ghost")
    }

    @Test func graphQLFehlerWerden() {
        let json = #"{"data":{"repository":{"pullRequest":{"comments":{"nodes":[]},"reviews":{"nodes":[]}}}},"errors":[{"message":"rate limit"}]}"#
        #expect(throws: PullRequestError.self) { try PullRequestCommentParser.parse(Data(json.utf8)) }
    }

    @Test func argumenteFuerRepo() {
        let args = PullRequestCommentParser.arguments(repo: "owner/app", number: 7) ?? []
        #expect(args.contains("owner=owner"))
        #expect(args.contains("name=app"))
        #expect(args.contains("number=7"))
        #expect(PullRequestCommentParser.arguments(repo: "kaputt", number: 1) == nil)
    }
}

struct MarkdownBlockTests {
    @Test func bloeckeErkennen() {
        let text = """
        <!-- Vorlage -->
        ## Was

        Erster Absatz
        mit zweiter Zeile.

        - [x] erledigt
        - [ ] offen
        1. eins

        > Zitat

        ```swift
        let a = 1
        ```
        ---
        """
        let blocks = MarkdownBlock.parse(text)
        #expect(blocks == [
            .heading(level: 2, text: "Was"),
            .paragraph("Erster Absatz\nmit zweiter Zeile."),
            .listItem(marker: "☑", indent: 0, text: "erledigt"),
            .listItem(marker: "☐", indent: 0, text: "offen"),
            .listItem(marker: "1.", indent: 0, text: "eins"),
            .quote("Zitat"),
            .code("let a = 1"),
            .rule,
        ])
    }

    @Test func beschreibungZuerst() throws {
        let json = """
        {"data":{"repository":{"pullRequest":{"id":"pr1","body":"Beschreibung","createdAt":"2026-01-01T09:00:00Z","author":{"login":"anna"},
          "comments":{"nodes":[{"id":"c1","author":{"login":"ben"},"body":"früher?","createdAt":"2025-12-31T10:00:00Z"}]},
          "reviews":{"nodes":[]}}}}}
        """
        let comments = try PullRequestCommentParser.parse(Data(json.utf8))
        #expect(comments.first?.kind == .description)
        #expect(comments.first?.body == "Beschreibung")
    }
}


struct MarkdownTableTests {
    @Test func tabelleErkennen() {
        let text = """
        Messung:

        | Fall | Zeit (s) | Ergebnis |
        |:-----|-----:|:---:|
        | klein | 1,2 | ok |
        | groß | 8 |
        Danach.
        """
        #expect(MarkdownBlock.parse(text) == [
            .paragraph("Messung:"),
            .table(header: ["Fall", "Zeit (s)", "Ergebnis"], alignments: [.leading, .trailing, .center],
                   rows: [["klein", "1,2", "ok"], ["groß", "8", ""]]),
            .paragraph("Danach."),
        ])
    }

    @Test func pipeOhneTrennzeileBleibtText() {
        #expect(MarkdownBlock.parse("a | b") == [.paragraph("a | b")])
    }
}
