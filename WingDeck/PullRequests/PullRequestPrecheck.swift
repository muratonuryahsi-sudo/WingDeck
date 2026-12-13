//
//  PullRequestPrecheck.swift
//  WingDeck
//
//  Günstige Vorabprüfung vor der Vollabfrage der Pull Requests: Die Vollabfrage kostet
//  61 GraphQL-Punkte, die Vorabprüfung nur 1 (Limit: 5000 pro Stunde).
//

import Foundation

/// Stand der offenen PRs je Repository; ändert er sich, lohnt sich die Vollabfrage.
nonisolated struct PullRequestSignature: Equatable, Sendable {
    nonisolated struct Entry: Equatable, Sendable {
        let repo: String
        let openCount: Int
        let latestUpdatedAt: Date?
    }

    /// Nach Repository sortiert, nur Repositories mit offenen PRs.
    let entries: [Entry]
}

nonisolated enum PullRequestPrecheck {
    /// Gleiche Repository-Filter wie `PullRequestStore.graphQLQuery`.
    static let query = """
    query {
      viewer {
        repositories(first: 100, affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], isArchived: false, orderBy: {field: PUSHED_AT, direction: DESC}) {
          nodes {
            nameWithOwner
            pullRequests(states: OPEN) { totalCount }
            latest: pullRequests(states: OPEN, first: 1, orderBy: {field: UPDATED_AT, direction: DESC}) { nodes { updatedAt } }
          }
        }
      }
    }
    """

    /// Abstand zwischen zwei Vorabprüfungen.
    static let interval: Duration = .seconds(30)
    /// Spätestens dann wird voll geladen, weil CI-Ergebnisse `updatedAt` nicht ändern.
    static let maxFullRefreshAge: TimeInterval = 300
    /// Kürzeres Alter, solange noch Checks ausstehen.
    static let pendingFullRefreshAge: TimeInterval = 60

    private struct Response: Decodable {
        struct Payload: Decodable { let viewer: Viewer? }
        struct GraphQLError: Decodable { let message: String }
        struct Viewer: Decodable { let repositories: Repositories }
        struct Repositories: Decodable { let nodes: [Repository?] }
        struct Repository: Decodable {
            let nameWithOwner: String
            let pullRequests: Count
            let latest: Latest
        }
        struct Count: Decodable { let totalCount: Int }
        struct Latest: Decodable { let nodes: [Node?] }
        struct Node: Decodable { let updatedAt: String }

        let data: Payload?
        let errors: [GraphQLError]?
    }

    static func parse(_ data: Data) throws -> PullRequestSignature {
        let response = try JSONDecoder().decode(Response.self, from: data)
        if let error = response.errors?.first {
            throw PullRequestError(message: error.message)
        }
        guard let viewer = response.data?.viewer else {
            throw PullRequestError(message: "Antwort ohne viewer")
        }

        let entries = viewer.repositories.nodes
            .compactMap { $0 }
            .filter { $0.pullRequests.totalCount > 0 }
            .map { repo in
                PullRequestSignature.Entry(
                    repo: repo.nameWithOwner,
                    openCount: repo.pullRequests.totalCount,
                    latestUpdatedAt: repo.latest.nodes.compactMap { $0 }.first
                        .flatMap { PullRequestParser.parseISO8601($0.updatedAt) }
                )
            }
            .sorted { $0.repo < $1.repo }

        return PullRequestSignature(entries: entries)
    }

    static func needsFullRefresh(
        previous: PullRequestSignature?,
        current: PullRequestSignature,
        lastFullRefreshAt: Date?,
        hasPendingChecks: Bool,
        now: Date
    ) -> Bool {
        guard let previous, let lastFullRefreshAt, previous == current else { return true }
        let maxAge = hasPendingChecks ? pendingFullRefreshAge : maxFullRefreshAge
        return now.timeIntervalSince(lastFullRefreshAt) >= maxAge
    }
}
