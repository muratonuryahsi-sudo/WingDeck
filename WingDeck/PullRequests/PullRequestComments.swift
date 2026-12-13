//
//  PullRequestComments.swift
//  WingDeck
//
//  Unterhaltung eines Pull Requests (Kommentare, Reviews, Inline-Kommentare) für das Detailblatt.
//

import Foundation

nonisolated struct PRComment: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// Beschreibung des PRs, die der Autor beim Öffnen geschrieben hat.
        case description
        case comment
        case review(state: String)
        case inline(path: String, line: Int?)
    }

    let id: String
    let author: String
    let body: String
    let createdAt: Date
    let kind: Kind

    /// Deutsche Beschriftung des Review-Zustands.
    static func reviewTitle(_ state: String) -> String {
        switch state.uppercased() {
        case "APPROVED": "hat freigegeben"
        case "CHANGES_REQUESTED": "bittet um Änderungen"
        case "DISMISSED": "Review verworfen"
        default: "hat ein Review geschrieben"
        }
    }
}

nonisolated enum PullRequestCommentParser {
    static let query = """
    query($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        pullRequest(number: $number) {
          id body createdAt author { login }
          comments(last: 100) { nodes { id author { login } body createdAt } }
          reviews(last: 30) { nodes { id author { login } body state submittedAt
            comments(first: 100) { nodes { id author { login } body path line createdAt } } } }
        }
      }
    }
    """

    /// Argumente für `gh api graphql` zu einem PR („owner/repo“ + Nummer).
    static func arguments(repo: String, number: Int) -> [String]? {
        let parts = repo.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        return ["api", "graphql", "-f", "query=\(query)",
                "-F", "owner=\(parts[0])", "-F", "name=\(parts[1])", "-F", "number=\(number)"]
    }

    /// Liest die Antwort; chronologisch sortiert (älteste zuerst, wie auf GitHub).
    /// Leere „COMMENTED“-Reviews werden übersprungen, ihre Inline-Kommentare bleiben.
    static func parse(_ data: Data) throws -> [PRComment] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PullRequestError(message: "Unerwartete Antwort beim Laden der Kommentare")
        }
        if let errors = root["errors"] as? [[String: Any]], !errors.isEmpty {
            let message = (errors.first?["message"] as? String) ?? "unbekannter Fehler"
            throw PullRequestError(message: "GitHub: \(message)")
        }
        guard let dataNode = root["data"] as? [String: Any],
              let repository = dataNode["repository"] as? [String: Any],
              let pull = repository["pullRequest"] as? [String: Any] else {
            throw PullRequestError(message: "Unerwartete Antwort beim Laden der Kommentare")
        }
        var result: [PRComment] = []

        if let id = pull["id"] as? String,
           let date = (pull["createdAt"] as? String).flatMap(PullRequestParser.parseISO8601) {
            result.append(PRComment(id: id, author: login(pull), body: text(pull), createdAt: date, kind: .description))
        }

        for node in nodes(pull["comments"]) {
            guard let id = node["id"] as? String,
                  let date = (node["createdAt"] as? String).flatMap(PullRequestParser.parseISO8601) else { continue }
            result.append(PRComment(id: id, author: login(node), body: text(node), createdAt: date, kind: .comment))
        }

        for review in nodes(pull["reviews"]) {
            let state = (review["state"] as? String) ?? "COMMENTED"
            let body = text(review)
            if let id = review["id"] as? String,
               let date = (review["submittedAt"] as? String).flatMap(PullRequestParser.parseISO8601),
               !(body.isEmpty && state.uppercased() == "COMMENTED") {
                result.append(PRComment(id: id, author: login(review), body: body, createdAt: date, kind: .review(state: state)))
            }
            for inline in nodes(review["comments"]) {
                guard let id = inline["id"] as? String,
                      let date = (inline["createdAt"] as? String).flatMap(PullRequestParser.parseISO8601) else { continue }
                result.append(PRComment(
                    id: id, author: login(inline), body: text(inline), createdAt: date,
                    kind: .inline(path: (inline["path"] as? String) ?? "", line: inline["line"] as? Int)
                ))
            }
        }
        // Beschreibung immer zuerst, danach chronologisch.
        return result.sorted { lhs, rhs in
            if lhs.kind == .description { return rhs.kind != .description }
            if rhs.kind == .description { return false }
            return lhs.createdAt < rhs.createdAt
        }
    }

    private static func nodes(_ container: Any?) -> [[String: Any]] {
        ((container as? [String: Any])?["nodes"] as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
    }

    private static func login(_ node: [String: Any]) -> String {
        ((node["author"] as? [String: Any])?["login"] as? String) ?? "ghost"
    }

    private static func text(_ node: [String: Any]) -> String {
        ((node["body"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
