//
//  PullRequestMergeTests.swift
//  WingDeckTests
//
//  Tests für die Argumente von `gh pr merge`: Der Branch bleibt stehen, solange andere
//  offene PRs auf ihm aufbauen.
//

import Foundation
import Testing
@testable import WingDeck

struct PullRequestMergeTests {
    private func arguments(deleteBranch: Bool, dependents: Data?) -> [String] {
        PullRequestStore.mergeArguments(
            number: 7, repo: "alice/app-core", method: .merge,
            deleteBranch: deleteBranch && PullRequestStore.hasNoDependents(dependents)
        )
    }

    @Test func loeschtBranchOhneAbhaengigePRs() {
        #expect(arguments(deleteBranch: true, dependents: Data("[]".utf8))
            == ["pr", "merge", "7", "-R", "alice/app-core", "--merge", "--delete-branch"])
    }

    @Test func behaeltBranchMitAbhaengigemPR() {
        #expect(!arguments(deleteBranch: true, dependents: Data(#"[{"number": 8}]"#.utf8)).contains("--delete-branch"))
    }

    @Test func behaeltBranchWennPruefungScheitert() {
        #expect(!arguments(deleteBranch: true, dependents: nil).contains("--delete-branch"))
        #expect(!arguments(deleteBranch: true, dependents: Data("kaputt".utf8)).contains("--delete-branch"))
    }

    @Test func ohneLoeschwunschBleibtDerBranch() {
        #expect(!arguments(deleteBranch: false, dependents: Data("[]".utf8)).contains("--delete-branch"))
    }
}
