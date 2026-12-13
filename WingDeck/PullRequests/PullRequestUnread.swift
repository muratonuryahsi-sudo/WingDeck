//
//  PullRequestUnread.swift
//  WingDeck
//
//  Lesestand je Pull Request: Was ist seit dem letzten Öffnen dazugekommen?
//

import Foundation

/// Stand eines PRs beim letzten Lesen.
nonisolated struct PRSeenState: Codable, Equatable, Sendable {
    let commitCount: Int
    let commentCount: Int
    let reviewCount: Int
    let headOid: String

    init(_ pr: PullRequest) {
        commitCount = pr.commitCount
        commentCount = pr.commentCount
        reviewCount = pr.reviewCount
        headOid = pr.headOid
    }
}

/// Neues seit dem letzten Lesen.
nonisolated struct PRUnread: Equatable, Sendable {
    var isNew = false
    var commits = 0
    var comments = 0
    var reviews = 0
    var headChanged = false

    /// Kurze Etiketten für die Karte.
    var labels: [String] {
        if isNew { return ["NEU"] }
        var labels: [String] = []
        if commits > 0 { labels.append("\(commits) \(commits == 1 ? "Commit" : "Commits")") }
        if comments > 0 { labels.append("\(comments) \(comments == 1 ? "Kommentar" : "Kommentare")") }
        if reviews > 0 { labels.append("\(reviews) \(reviews == 1 ? "Review" : "Reviews")") }
        // Force-Push: neuer Head-Commit, ohne dass es mehr Commits wurden.
        if headChanged, commits == 0 { labels.append("neuer Stand") }
        return labels
    }

    /// `nil`, wenn nichts Ungelesenes vorliegt.
    static func compute(pr: PullRequest, seen: PRSeenState?) -> PRUnread? {
        guard let seen else { return PRUnread(isNew: true) }
        let unread = PRUnread(
            commits: max(0, pr.commitCount - seen.commitCount),
            comments: max(0, pr.commentCount - seen.commentCount),
            reviews: max(0, pr.reviewCount - seen.reviewCount),
            headChanged: pr.headOid != seen.headOid
        )
        return unread.labels.isEmpty ? nil : unread
    }
}
