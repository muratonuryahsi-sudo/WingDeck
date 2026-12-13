# Plan: Abschnitt „PRs“

Spec: docs/superpowers/specs/2026-12-13-pull-requests-design.md. Projekt: SwiftUI macOS, Xcode-Projekt mit
synchronisierten Ordnern (neue Dateien unter WingDeck/ und WingDeckTests/ werden automatisch aufgenommen).
SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor → reine Modelle/Parser `nonisolated`. Imports explizit
(Foundation, SwiftUI, AppKit, Observation). Tests mit Swift Testing (`import Testing`, `@testable import WingDeck`).
Kommentare deutsch. Keine echten Repo-/Nutzernamen in Tests oder Demo.

## 1. Modelle + Parser — WingDeck/PullRequests/PullRequestModels.swift
- `nonisolated struct PullRequest: Identifiable, Equatable, Sendable`: id ("owner/repo#n"), repo (nameWithOwner),
  number, title, url, isDraft, createdAt, updatedAt, additions, deletions, changedFiles, author, headRef, baseRef,
  mergeable (String), mergeStateStatus (String), reviewDecision (String?), viewerCanUpdate, reviewRequestedFromViewer,
  checksState (String?), checks: [Check(name, state: .success/.failure/.pending/.neutral)], mergeMethods: [MergeMethod].
- `enum MergeMethod: String { merge, squash, rebase }` mit `flag` ("--merge" …) und deutschem Titel.
- `enum PRStatus` (draft, conflict, ciRunning, ciFailed, changesRequested, reviewRequired, ready) mit Titel, Farbe,
  berechnet aus PR in Spec-Priorität. `var mergeBlockReason: String?` (Entwurf / Konflikt / keine Rechte /
  durch Regeln blockiert / CI fehlgeschlagen), nil = mergebar.
- `enum PullRequestParser { static func parse(_ data: Data) throws -> (viewer: String, prs: [PullRequest]) }`
  für die Antwort der Query unten (Datumsformat ISO8601 mit Z). Sortierung `sorted(_:)`: reviewRequestedFromViewer,
  dann ready, dann Rest; je updatedAt absteigend. `displayRepo(repo, viewer)` entfernt "viewer/" Präfix.

## 2. Store — WingDeck/PullRequests/PullRequestStore.swift
- `@Observable final class PullRequestStore` nach Muster AgentStore/UsageStore: prs, viewer, lastUpdatedAt,
  errorMessage, isDemoMode, busyIDs. `start(interval: .seconds(60))`, `stop()`, `refresh() async`,
  `applyDemo(prs:viewer:)`.
- Abfrage: `CommandLine.run("gh", ["api", "graphql", "-f", "query=<QUERY>"], timeout: 30)`.
- `merge(_ pr, method, deleteBranch) async throws`: `gh pr merge <n> -R <repo> <flag> [--delete-branch]`, danach refresh.
- `approve(_ pr) async throws`: `gh pr review <n> -R <repo> --approve`, danach refresh.
- Fehler "gh nicht gefunden"/"auth" → errorMessage "GitHub CLI nicht angemeldet – im Terminal gh auth login".
- In AppDelegate wie AgentStore anlegen, `.environment(...)`, start/stop, Demo in DemoData.applyDemo befüllen
  (3–4 neutrale PRs mit unterschiedlichen Status).

Query (wörtlich verwenden):
```graphql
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
            headRefName baseRefName
            mergeable mergeStateStatus reviewDecision viewerCanUpdate
            reviewRequests(first: 10) { nodes { requestedReviewer { ... on User { login } } } }
            commits(last: 1) { nodes { commit { statusCheckRollup { state contexts(first: 30) { nodes { ... on CheckRun { name conclusion status } ... on StatusContext { context state } } } } } } }
          }
        }
      }
    }
  }
}
```

## 3. Navigation — WingDeck/Widgets/DeckSection.swift
- Neuer Fall `case pulls = "PRs"` direkt nach `.agents`; Mac-Seite `[.agents, .pulls, .system, .usage, .actions]`;
  page .mac; Symbol "arrow.triangle.pull"; heading "Pull Requests". Hotkeys folgen allCases (Mac 1–5, Zuhause 6–8):
  Doku-Kommentare anpassen.
- Tests in WingDeckTests/PolishTests.swift (Reihenfolge, Titel, Hotkeys) und ggf. PagesAndDeckTests anpassen.
- DeckView: sectionContent, detailOverlay (.section(.pulls) → Liste groß), accentColor (green), subtitle ("N offen").
- Neues ActiveDetail `.pullRequest(PullRequest)` analog `.agentSession` → DetailSheet mit PullRequestDetailView.

## 4. Views — WingDeck/Widgets/Sections/PullRequestsSection.swift
- Karten-Raster wie AgentsSection (gleiche Kartenoptik, gleiche Höhe, 3 Zeilen, siehe Spec), Leer- und Fehlerkarte.
- PullRequestDetailView: Infos, Checks-Liste, Buttons Mergen/Approven/Auf GitHub öffnen (NSWorkspace.open).
  Mergen-Button deaktiviert + Grund wenn mergeBlockReason != nil. Fehlertext anzeigen.
- Bestätigungs-Modal wie Roborock-Start (siehe modals.robotStartConfirmation in DeckView/Modals): Titel
  "<repo> #<n> mergen?", Methode (Picker nur wenn >1 erlaubt), Schalter "Branch löschen" (Standard an),
  Buttons Abbrechen / Mergen. Approven ebenfalls mit Bestätigung.

## 5. Tests — WingDeckTests/PullRequestTests.swift
Parser mit Fixture-JSON (neutrale Namen): Felder, Status-Priorität, mergeBlockReason, Sortierung, displayRepo,
bevorzugte Merge-Methode. Alle bestehenden Tests müssen weiter grün sein.

## 6. Bericht
Kurzbericht nach docs/superpowers/plans/2026-12-13-pull-requests-bericht.md: geänderte Dateien, offene Punkte.
