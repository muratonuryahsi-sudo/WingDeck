//
//  PullRequestStore.swift
//  WingDeck
//
//  Lädt offene Pull Requests aller zugänglichen GitHub-Repositories über `gh api graphql`
//  und führt Merge- und Approve-Aktionen über die GitHub CLI aus.
//

import Foundation
import Observation

/// Zentraler Store für den Abschnitt „PRs“. CLI-Aufrufe laufen asynchron im Hintergrund,
/// Zustandsänderungen landen gebündelt auf dem MainActor.
@Observable
final class PullRequestStore {
    private(set) var prs: [PullRequest] = []
    private(set) var viewer: String = ""
    private(set) var lastUpdatedAt: Date?
    private(set) var errorMessage: String?
    private(set) var isDemoMode = false
    private(set) var busyIDs: Set<String> = []
    private(set) var isRefreshing = false
    /// Geladene Unterhaltungen je PR-ID, mit dem `updatedAt`-Stand, zu dem sie geladen wurden.
    private(set) var comments: [String: [PRComment]] = [:]
    private(set) var commentErrors: [String: String] = [:]
    @ObservationIgnored private var commentStamps: [String: Date] = [:]
    /// Laufende Abrufe je PR (Stand `updatedAt`), damit nichts doppelt startet und Altes nichts überschreibt.
    @ObservationIgnored private var commentRequests: [String: Date] = [:]

    /// Lesestand je PR-ID; `nil`, solange noch nie voll geladen wurde.
    private(set) var seen: [String: PRSeenState]?
    @ObservationIgnored private let defaults: UserDefaults
    nonisolated static let seenKey = "pullRequests.seen"

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var demoReferenceDate: Date?
    /// Stand, zu dem zuletzt erfolgreich voll geladen wurde.
    @ObservationIgnored private var signature: PullRequestSignature?
    /// Zeitpunkt der letzten erfolgreichen Vollabfrage; `nil` nach einem Fehler.
    @ObservationIgnored private var lastFullRefreshAt: Date?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        seen = defaults.data(forKey: Self.seenKey)
            .flatMap { try? JSONDecoder().decode([String: PRSeenState].self, from: $0) }
    }

    /// Neues an diesem PR seit dem letzten Lesen.
    func unread(for pr: PullRequest) -> PRUnread? {
        guard let seen else { return nil }
        return PRUnread.compute(pr: pr, seen: seen[pr.id])
    }

    var unreadCount: Int {
        prs.count { unread(for: $0) != nil }
    }

    func markRead(_ pr: PullRequest) {
        guard seen != nil, seen?[pr.id] != PRSeenState(pr) else { return }
        seen?[pr.id] = PRSeenState(pr)
        saveSeen()
    }

    func markAllRead() {
        seen = Dictionary(prs.map { ($0.id, PRSeenState($0)) }, uniquingKeysWith: { first, _ in first })
        saveSeen()
    }

    /// Übernimmt eine erfolgreich geladene Liste und pflegt den Lesestand.
    func apply(_ loaded: [PullRequest]) {
        if prs != loaded {
            prs = loaded
        }
        if let current = seen {
            let open = Set(loaded.map(\.id))
            let pruned = current.filter { open.contains($0.key) }
            if pruned.count != current.count {
                seen = pruned
                saveSeen()
            }
        } else {
            // Erster Start: Vorhandenes gilt als gelesen.
            markAllRead()
        }
    }

    private func saveSeen() {
        guard !isDemoMode, let seen, let data = try? JSONEncoder().encode(seen) else { return }
        defaults.set(data, forKey: Self.seenKey)
    }

    /// GraphQL-Abfrage für alle offenen PRs des angemeldeten Kontos.
    nonisolated static let graphQLQuery = """
    query {
      viewer {
        login
        repositories(first: 100, affiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], isArchived: false, orderBy: {field: PUSHED_AT, direction: DESC}) {
          nodes {
            nameWithOwner
            mergeCommitAllowed squashMergeAllowed rebaseMergeAllowed
            pullRequests(states: OPEN, first: 20, orderBy: {field: UPDATED_AT, direction: DESC}) {
              nodes {
                number title url isDraft createdAt updatedAt additions deletions changedFiles
                author { login }
                headRefName headRefOid baseRefName
                comments { totalCount } reviews { totalCount }
                mergeable mergeStateStatus reviewDecision viewerCanUpdate
                reviewRequests(first: 10) { nodes { requestedReviewer { ... on User { login } } } }
                commits(last: 1) { totalCount nodes { commit { statusCheckRollup { state contexts(first: 30) { nodes { ... on CheckRun { name conclusion status } ... on StatusContext { context state } } } } } } }
              }
            }
          }
        }
      }
    }
    """

    /// Einheitlicher Hinweis, wenn `gh` fehlt oder nicht angemeldet ist.
    nonisolated static let authErrorMessage = "GitHub CLI nicht angemeldet – im Terminal gh auth login"

    /// Untertitel für Abschnitts-Überschrift und Detailblatt.
    var subtitle: String {
        prs.isEmpty ? "keine offenen" : "\(prs.count) offen"
    }

    /// Befüllt den Store mit festen, neutralen Demodaten und beendet laufende Abfragen.
    func applyDemo(prs: [PullRequest], viewer: String, now: Date = Date()) {
        stop()
        isDemoMode = true
        demoReferenceDate = now
        self.viewer = viewer
        self.prs = PullRequestParser.sorted(prs)
        self.seen = DemoData.pullRequestSeen(for: self.prs)
        self.lastUpdatedAt = now
        self.errorMessage = nil
        self.busyIDs = []
    }

    /// Startet die zyklische Abfrage über `gh` (Standard: alle 30 Sekunden eine Vorabprüfung).
    func start(interval: Duration = PullRequestPrecheck.interval) {
        guard !isDemoMode, task == nil else { return }

        task = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshIfChanged()
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// Beendet die laufende Hintergrund-Abfrage.
    func stop() {
        task?.cancel()
        task = nil
    }

    /// Prüft günstig, ob sich etwas geändert hat, und lädt nur dann alles neu.
    private func refreshIfChanged() async {
        guard !isDemoMode else { return }
        // Scheitert die Vorabprüfung, lädt die Vollabfrage und meldet den Fehler.
        let current = try? await fetchSignature()
        guard !Task.isCancelled else { return }
        guard let current else {
            await refresh()
            return
        }
        guard PullRequestPrecheck.needsFullRefresh(
            previous: signature,
            current: current,
            lastFullRefreshAt: lastFullRefreshAt,
            hasPendingChecks: prs.contains(where: \.hasPendingChecks),
            now: Date()
        ) else {
            // Unverändert: Die Anzeige ist aktuell.
            lastUpdatedAt = Date()
            return
        }
        // Die Signatur gilt erst nach erfolgreicher Vollabfrage als bekannt.
        if await refresh() {
            signature = current
        }
    }

    private func fetchSignature() async throws -> PullRequestSignature {
        let data = try await CommandLine.run(
            "gh",
            ["api", "graphql", "-f", "query=\(PullRequestPrecheck.query)"],
            timeout: 30
        )
        return try PullRequestPrecheck.parse(data)
    }

    /// Lädt alle offenen Pull Requests einmalig über `gh api graphql`.
    /// - Returns: `true`, wenn der Stand erfolgreich übernommen wurde.
    @discardableResult
    func refresh() async -> Bool {
        guard !isDemoMode, !isRefreshing else { return false }
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let data = try await CommandLine.run(
                "gh",
                ["api", "graphql", "-f", "query=\(Self.graphQLQuery)"],
                timeout: 30
            )
            let parsed = try PullRequestParser.parse(data)
            guard !Task.isCancelled else { return false }
            viewer = parsed.viewer
            apply(parsed.prs)
            lastUpdatedAt = Date()
            lastFullRefreshAt = lastUpdatedAt
            errorMessage = nil
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            errorMessage = Self.friendlyErrorMessage(for: error)
            lastFullRefreshAt = nil
            return false
        }
    }

    /// Mergt den Pull Request über `gh pr merge` und aktualisiert die Liste sofort danach.
    func merge(_ pr: PullRequest, method: MergeMethod, deleteBranch: Bool) async throws {
        guard !busyIDs.contains(pr.id) else { return }
        busyIDs.insert(pr.id)
        defer { busyIDs.remove(pr.id) }

        if isDemoMode {
            try? await Task.sleep(for: .milliseconds(200))
            prs.removeAll { $0.id == pr.id }
            return
        }

        // Wird der Branch gelöscht, schließt GitHub PRs, die auf ihm aufbauen.
        var delete = deleteBranch
        if delete {
            let dependents = try? await CommandLine.run(
                "gh",
                ["pr", "list", "-R", pr.repo, "--base", pr.headRef, "--state", "open", "--json", "number"],
                timeout: 30
            )
            delete = Self.hasNoDependents(dependents)
        }
        let arguments = Self.mergeArguments(number: pr.number, repo: pr.repo, method: method, deleteBranch: delete)

        do {
            _ = try await CommandLine.run("gh", arguments, timeout: 30)
        } catch {
            let mapped = Self.friendlyErrorMessage(for: error)
            throw PullRequestError(message: mapped)
        }

        await refresh()
    }

    /// `true` nur, wenn die Antwort von `gh pr list` sicher keine abhängigen PRs enthält.
    nonisolated static func hasNoDependents(_ data: Data?) -> Bool {
        guard let data, let list = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return false }
        return list.isEmpty
    }

    nonisolated static func mergeArguments(number: Int, repo: String, method: MergeMethod, deleteBranch: Bool) -> [String] {
        ["pr", "merge", String(number), "-R", repo, method.flag] + (deleteBranch ? ["--delete-branch"] : [])
    }

    /// Gibt den Pull Request über `gh pr review --approve` frei und aktualisiert die Liste sofort danach.
    func approve(_ pr: PullRequest) async throws {
        guard !busyIDs.contains(pr.id) else { return }
        busyIDs.insert(pr.id)
        defer { busyIDs.remove(pr.id) }

        if isDemoMode {
            try? await Task.sleep(for: .milliseconds(200))
            if let index = prs.firstIndex(where: { $0.id == pr.id }) {
                let current = prs[index]
                var updated = PullRequest(
                    repo: current.repo,
                    number: current.number,
                    title: current.title,
                    url: current.url,
                    isDraft: current.isDraft,
                    createdAt: current.createdAt,
                    updatedAt: current.updatedAt,
                    additions: current.additions,
                    deletions: current.deletions,
                    changedFiles: current.changedFiles,
                    author: current.author,
                    headRef: current.headRef,
                    baseRef: current.baseRef,
                    mergeable: current.mergeable,
                    mergeStateStatus: current.mergeStateStatus == "BLOCKED" ? "CLEAN" : current.mergeStateStatus,
                    reviewDecision: "APPROVED",
                    viewerCanUpdate: current.viewerCanUpdate,
                    reviewRequestedFromViewer: false,
                    checksState: current.checksState,
                    checks: current.checks,
                    mergeMethods: current.mergeMethods
                )
                updated.commitCount = current.commitCount
                updated.commentCount = current.commentCount
                updated.reviewCount = current.reviewCount
                updated.headOid = current.headOid
                prs[index] = updated
                prs = PullRequestParser.sorted(prs)
            }
            return
        }

        let arguments = [
            "pr", "review",
            String(pr.number),
            "-R", pr.repo,
            "--approve",
        ]

        do {
            _ = try await CommandLine.run("gh", arguments, timeout: 30)
        } catch {
            let mapped = Self.friendlyErrorMessage(for: error)
            throw PullRequestError(message: mapped)
        }

        await refresh()
    }

    /// Lädt die Unterhaltung eines PRs, wenn sie fehlt oder der PR seitdem aktualisiert wurde.
    func loadComments(for pr: PullRequest) async {
        if isDemoMode {
            if comments[pr.id] == nil { comments[pr.id] = DemoData.pullRequestComments(for: pr) }
            return
        }
        if comments[pr.id] != nil, commentStamps[pr.id] == pr.updatedAt { return }
        guard commentRequests[pr.id] != pr.updatedAt,
              let arguments = PullRequestCommentParser.arguments(repo: pr.repo, number: pr.number) else { return }
        commentRequests[pr.id] = pr.updatedAt
        let result: Result<[PRComment], Error>
        do {
            let data = try await CommandLine.run("gh", arguments, timeout: 30)
            result = .success(try PullRequestCommentParser.parse(data))
        } catch {
            result = .failure(error)
        }
        // Inzwischen wurde ein neuerer Stand angefragt: dieses Ergebnis verwerfen.
        guard commentRequests[pr.id] == pr.updatedAt else { return }
        commentRequests[pr.id] = nil
        switch result {
        case .success(let parsed):
            comments[pr.id] = parsed
            commentStamps[pr.id] = pr.updatedAt
            commentErrors[pr.id] = nil
        case .failure(let error):
            commentErrors[pr.id] = Self.friendlyErrorMessage(for: error)
        }
    }

    /// Aktueller Bezugszeitpunkt (im Demomodus fest, damit Beispieldaten nicht altern).
    func referenceDate(for now: Date = Date()) -> Date {
        demoReferenceDate ?? now
    }

    /// Sucht einen Pull Request anhand seiner ID (für Live-Updates im Detailblatt).
    func pullRequest(withID id: String) -> PullRequest? {
        prs.first { $0.id == id }
    }

    /// Übersetzt fehlendes `gh` oder fehlende Anmeldung in einen klaren Hinweis.
    nonisolated static func friendlyErrorMessage(for error: Error) -> String {
        let raw = error.localizedDescription
        let lower = raw.lowercased()
        if lower.contains("gh nicht gefunden")
            || lower.contains("auth")
            || lower.contains("not logged")
            || lower.contains("authentication") {
            return authErrorMessage
        }
        return raw
    }
}
