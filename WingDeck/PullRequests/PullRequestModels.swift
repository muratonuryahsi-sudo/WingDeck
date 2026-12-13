//
//  PullRequestModels.swift
//  WingDeck
//
//  Reine Modelle, Status-Logik, Merge-Regeln und GraphQL-Parser für den Abschnitt „PRs“.
//

import Foundation
import SwiftUI

/// Unterstützte Merge-Methoden eines GitHub-Repositories.
nonisolated enum MergeMethod: String, CaseIterable, Identifiable, Equatable, Sendable, Hashable {
    case merge
    case squash
    case rebase

    var id: Self { self }

    /// CLI-Flag für `gh pr merge`.
    var flag: String {
        switch self {
        case .merge: "--merge"
        case .squash: "--squash"
        case .rebase: "--rebase"
        }
    }

    /// Erklärung wie im Merge-Menü von GitHub.
    var detail: String {
        switch self {
        case .merge: "Alle Commits bleiben erhalten, dazu ein Merge-Commit."
        case .squash: "Alle Commits werden zu einem zusammengefasst."
        case .rebase: "Commits werden einzeln auf den Ziel-Branch gesetzt."
        }
    }

    /// Beschriftung des grünen Bestätigungsknopfs.
    var actionTitle: String {
        switch self {
        case .merge: "Mergen"
        case .squash: "Squashen & mergen"
        case .rebase: "Rebasen & mergen"
        }
    }

    /// SF-Symbol je Methode.
    var symbol: String {
        switch self {
        case .merge: "arrow.triangle.merge"
        case .squash: "square.stack.3d.down.right"
        case .rebase: "arrow.up.and.down.text.horizontal"
        }
    }

    /// Deutscher Anzeigename im Bestätigungs-Modal.
    var title: String {
        switch self {
        case .merge: "Merge-Commit"
        case .squash: "Squash & Merge"
        case .rebase: "Rebase"
        }
    }
}

/// Zusammengefasster Zustand eines Pull Requests nach festgelegter Priorität.
nonisolated enum PRStatus: String, Equatable, Sendable, Hashable {
    case draft
    case conflict
    case ciRunning
    case ciFailed
    case changesRequested
    case reviewRequired
    case ready

    /// Kurztitel für die Status-Kapsel.
    var title: String {
        switch self {
        case .draft: "Entwurf"
        case .conflict: "Konflikt"
        case .ciRunning: "CI läuft"
        case .ciFailed: "CI rot"
        case .changesRequested: "Änderungen erbeten"
        case .reviewRequired: "Review nötig"
        case .ready: "bereit"
        }
    }

    /// Farbe für Kapsel und Hervorhebung (nonisolated, damit reine Modelle ohne MainActor auskommen).
    var color: Color {
        switch self {
        case .draft: Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
        case .conflict: Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)
        case .ciRunning: Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255)
        case .ciFailed: Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)
        case .changesRequested: Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255)
        case .reviewRequired: Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255)
        case .ready: Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
        }
    }
}

/// Offener Pull Request aus einem zugänglichen GitHub-Repository.
nonisolated struct PullRequest: Identifiable, Equatable, Sendable {
    /// Einzelner CI-Check (CheckRun oder StatusContext) des letzten Commits.
    nonisolated struct Check: Identifiable, Equatable, Sendable {
        nonisolated enum State: String, Equatable, Sendable {
            case success
            case failure
            case pending
            case neutral
        }

        let name: String
        let state: State

        var id: String { "\(name)-\(state.rawValue)" }
    }

    /// Name mit Owner (`owner/repo`).
    let repo: String
    let number: Int
    let title: String
    let url: URL
    let isDraft: Bool
    let createdAt: Date
    let updatedAt: Date
    let additions: Int
    let deletions: Int
    let changedFiles: Int
    let author: String
    let headRef: String
    let baseRef: String
    let mergeable: String
    let mergeStateStatus: String
    let reviewDecision: String?
    let viewerCanUpdate: Bool
    let reviewRequestedFromViewer: Bool
    let checksState: String?
    let checks: [Check]
    let mergeMethods: [MergeMethod]
    var commitCount = 0
    var commentCount = 0
    var reviewCount = 0
    var headOid = ""

    /// Stabile Kennung im Format `owner/repo#n`.
    var id: String { "\(repo)#\(number)" }

    /// Ob mindestens ein Check fehlgeschlagen ist oder das Rollup einen Fehler meldet.
    var hasFailedChecks: Bool {
        checksState == "FAILURE"
            || checksState == "ERROR"
            || checks.contains(where: { $0.state == .failure })
    }

    /// Ob noch mindestens ein Check läuft oder aussteht.
    var hasPendingChecks: Bool {
        checksState == "PENDING"
            || checksState == "EXPECTED"
            || checks.contains(where: { $0.state == .pending })
    }

    /// Status-Kapsel in Spec-Priorität:
    /// Entwurf → Konflikt → CI läuft → CI rot → Änderungen erbeten → Review nötig → bereit.
    var status: PRStatus {
        if isDraft || mergeStateStatus == "DRAFT" {
            return .draft
        }
        if mergeable == "CONFLICTING" || mergeStateStatus == "DIRTY" {
            return .conflict
        }
        if hasPendingChecks {
            return .ciRunning
        }
        if hasFailedChecks {
            return .ciFailed
        }
        if reviewDecision == "CHANGES_REQUESTED" {
            return .changesRequested
        }
        if reviewDecision == "REVIEW_REQUIRED" {
            return .reviewRequired
        }
        return .ready
    }

    /// Grund, warum der PR nicht gemergt werden kann; `nil` bedeutet mergebar.
    var mergeBlockReason: String? {
        if isDraft || mergeStateStatus == "DRAFT" {
            return "Entwurf"
        }
        if mergeable == "CONFLICTING" || mergeStateStatus == "DIRTY" {
            return "Konflikt"
        }
        if !viewerCanUpdate {
            return "keine Rechte"
        }
        if mergeStateStatus == "BLOCKED" {
            return "durch Regeln blockiert"
        }
        if hasFailedChecks {
            return "CI fehlgeschlagen"
        }
        if mergeMethods.isEmpty {
            return "keine Merge-Methode erlaubt"
        }
        return nil
    }

    /// Erste erlaubte Methode in der Reihenfolge merge → squash → rebase.
    var preferredMergeMethod: MergeMethod? {
        let order: [MergeMethod] = [.merge, .squash, .rebase]
        return order.first { mergeMethods.contains($0) }
    }

    /// Ob der angemeldete Nutzer den PR approven darf (eigene PRs nicht).
    func canApprove(viewer: String) -> Bool {
        !viewer.isEmpty && author.caseInsensitiveCompare(viewer) != .orderedSame
    }

    /// Kompaktes Alter seit Erstellung (z. B. `45 m`, `3 h`, `2 T`).
    func ageText(at now: Date) -> String {
        Self.relativeAge(from: createdAt, to: now)
    }

    /// Kompaktes Alter seit letzter Aktualisierung.
    func updatedAgeText(at now: Date) -> String {
        Self.relativeAge(from: updatedAt, to: now)
    }

    static func relativeAge(from date: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 60 {
            return "\(max(1, seconds)) s"
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return "\(minutes) m"
        }
        let hours = minutes / 60
        if hours < 24 {
            return "\(hours) h"
        }
        let days = hours / 24
        return "\(days) T"
    }
}

/// Fehler beim Abrufen, Parsen oder Ausführen von PR-Aktionen.
nonisolated struct PullRequestError: LocalizedError, Sendable, Equatable {
    let message: String
    var errorDescription: String? { message }
}

/// Parser, Sortierung und Anzeige-Helfer für die GraphQL-Antwort von `gh api graphql`.
nonisolated enum PullRequestParser {
    private struct GraphQLResponse: Decodable {
        struct Payload: Decodable {
            let viewer: Viewer?
        }

        struct GraphQLError: Decodable {
            let message: String
        }

        struct Viewer: Decodable {
            let login: String
            let repositories: RepositoryConnection?
        }

        struct RepositoryConnection: Decodable {
            let nodes: [Repository?]?
        }

        struct Repository: Decodable {
            let nameWithOwner: String
            let mergeCommitAllowed: Bool?
            let squashMergeAllowed: Bool?
            let rebaseMergeAllowed: Bool?
            let pullRequests: PullRequestConnection?
        }

        struct PullRequestConnection: Decodable {
            let nodes: [PRNode?]?
        }

        struct PRNode: Decodable {
            let number: Int
            let title: String
            let url: String
            let isDraft: Bool?
            let createdAt: String
            let updatedAt: String
            let additions: Int?
            let deletions: Int?
            let changedFiles: Int?
            let author: Actor?
            let headRefName: String?
            let headRefOid: String?
            let comments: CountConnection?
            let reviews: CountConnection?
            let baseRefName: String?
            let mergeable: String?
            let mergeStateStatus: String?
            let reviewDecision: String?
            let viewerCanUpdate: Bool?
            let reviewRequests: ReviewRequestConnection?
            let commits: CommitConnection?
        }

        struct Actor: Decodable {
            let login: String?
        }

        struct ReviewRequestConnection: Decodable {
            let nodes: [ReviewRequestNode?]?
        }

        struct ReviewRequestNode: Decodable {
            let requestedReviewer: RequestedReviewer?
        }

        struct RequestedReviewer: Decodable {
            let login: String?
        }

        struct CountConnection: Decodable {
            let totalCount: Int?
        }

        struct CommitConnection: Decodable {
            let totalCount: Int?
            let nodes: [CommitNode?]?
        }

        struct CommitNode: Decodable {
            let commit: Commit?
        }

        struct Commit: Decodable {
            let statusCheckRollup: StatusCheckRollup?
        }

        struct StatusCheckRollup: Decodable {
            let state: String?
            let contexts: ContextConnection?
        }

        struct ContextConnection: Decodable {
            let nodes: [ContextNode?]?
        }

        struct ContextNode: Decodable {
            // CheckRun
            let name: String?
            let conclusion: String?
            let status: String?
            // StatusContext
            let context: String?
            let state: String?
        }

        let data: Payload?
        let errors: [GraphQLError]?
    }

    /// Parst die JSON-Antwort der GraphQL-Query und liefert den angemeldeten Nutzer samt sortierten PRs.
    static func parse(_ data: Data) throws -> (viewer: String, prs: [PullRequest]) {
        let response = try JSONDecoder().decode(GraphQLResponse.self, from: data)
        guard let viewer = response.data?.viewer else {
            let detail = response.errors?.first?.message ?? "Unerwartete Antwort ohne viewer-Daten"
            throw PullRequestError(message: detail)
        }

        var result: [PullRequest] = []
        for case let repo? in viewer.repositories?.nodes ?? [] {
            var methods: [MergeMethod] = []
            if repo.mergeCommitAllowed == true { methods.append(.merge) }
            if repo.squashMergeAllowed == true { methods.append(.squash) }
            if repo.rebaseMergeAllowed == true { methods.append(.rebase) }

            for case let node? in repo.pullRequests?.nodes ?? [] {
                guard let url = URL(string: node.url),
                      let createdAt = parseISO8601(node.createdAt),
                      let updatedAt = parseISO8601(node.updatedAt) else {
                    continue
                }

                let requestedLogins = (node.reviewRequests?.nodes ?? [])
                    .compactMap { $0?.requestedReviewer?.login }
                let reviewRequested = requestedLogins.contains {
                    $0.caseInsensitiveCompare(viewer.login) == .orderedSame
                }

                let rollup = node.commits?.nodes?.compactMap({ $0 }).last?.commit?.statusCheckRollup
                let checks = parseChecks(from: rollup?.contexts?.nodes)

                var pr = PullRequest(
                        repo: repo.nameWithOwner,
                        number: node.number,
                        title: node.title,
                        url: url,
                        isDraft: node.isDraft ?? false,
                        createdAt: createdAt,
                        updatedAt: updatedAt,
                        additions: node.additions ?? 0,
                        deletions: node.deletions ?? 0,
                        changedFiles: node.changedFiles ?? 0,
                        author: node.author?.login ?? "ghost",
                        headRef: node.headRefName ?? "",
                        baseRef: node.baseRefName ?? "",
                        mergeable: node.mergeable ?? "UNKNOWN",
                        mergeStateStatus: node.mergeStateStatus ?? "UNKNOWN",
                        reviewDecision: node.reviewDecision,
                        viewerCanUpdate: node.viewerCanUpdate ?? false,
                        reviewRequestedFromViewer: reviewRequested,
                        checksState: rollup?.state,
                        checks: checks,
                        mergeMethods: methods
                    )
                pr.commitCount = node.commits?.totalCount ?? 0
                pr.commentCount = node.comments?.totalCount ?? 0
                pr.reviewCount = node.reviews?.totalCount ?? 0
                pr.headOid = node.headRefOid ?? ""
                result.append(pr)
            }
        }

        return (viewer: viewer.login, prs: sorted(result))
    }

    /// Sortiert PRs: Review vom Viewer angefragt → bereit → Rest, innerhalb nach `updatedAt` absteigend.
    static func sorted(_ prs: [PullRequest]) -> [PullRequest] {
        prs.sorted { lhs, rhs in
            let lRank = sortRank(for: lhs)
            let rRank = sortRank(for: rhs)
            if lRank != rRank {
                return lRank < rRank
            }
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt > rhs.updatedAt
            }
            return lhs.id < rhs.id
        }
    }

    /// Entfernt das `"<viewer>/"`-Präfix, wenn das Repository dem angemeldeten Konto gehört.
    static func displayRepo(_ repo: String, viewer: String) -> String {
        guard !viewer.isEmpty else { return repo }
        let prefix = "\(viewer)/"
        if repo.count > prefix.count,
           repo.prefix(prefix.count).caseInsensitiveCompare(prefix) == .orderedSame {
            return String(repo.dropFirst(prefix.count))
        }
        return repo
    }

    /// Parst ISO-8601-Zeitstempel mit `Z` (mit oder ohne Sekundenbruchteile).
    static func parseISO8601(_ text: String) -> Date? {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: text) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: text)
    }

    private static func sortRank(for pr: PullRequest) -> Int {
        if pr.reviewRequestedFromViewer { return 0 }
        if pr.status == .ready { return 1 }
        return 2
    }

    private static func parseChecks(from nodes: [GraphQLResponse.ContextNode?]?) -> [PullRequest.Check] {
        guard let nodes else { return [] }
        var checks: [PullRequest.Check] = []
        for case let node? in nodes {
            if let name = node.name, !name.isEmpty {
                let state = mapCheckRunState(status: node.status, conclusion: node.conclusion)
                checks.append(PullRequest.Check(name: name, state: state))
            } else if let context = node.context, !context.isEmpty {
                let state = mapStatusContextState(node.state)
                checks.append(PullRequest.Check(name: context, state: state))
            }
        }
        return checks
    }

    private static func mapCheckRunState(status: String?, conclusion: String?) -> PullRequest.Check.State {
        if let status = status?.uppercased(), status != "COMPLETED" {
            return .pending
        }
        switch conclusion?.uppercased() {
        case "SUCCESS":
            return .success
        case "FAILURE", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE":
            return .failure
        case nil:
            return .pending
        default:
            return .neutral
        }
    }

    private static func mapStatusContextState(_ state: String?) -> PullRequest.Check.State {
        switch state?.uppercased() {
        case "SUCCESS":
            return .success
        case "FAILURE", "ERROR":
            return .failure
        case "PENDING", "EXPECTED":
            return .pending
        default:
            return .neutral
        }
    }
}
