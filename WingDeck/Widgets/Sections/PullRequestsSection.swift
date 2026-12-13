//
//  PullRequestsSection.swift
//  WingDeck
//
//  Abschnitt „PRs“: offene Pull Requests im Karten-Raster, große Übersichtsliste
//  und Detailblatt mit Checks sowie Merge-/Approve-Aktionen.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Abschnitt „PRs“ direkt unter „Agenten“ auf der Mac-Seite.
struct PullRequestsSection: View {
    @Environment(PullRequestStore.self) private var store
    @Environment(\.widgetGrid) private var grid

    var onSelectPR: (PullRequest) -> Void
    var onShowAll: () -> Void

    private static let maxVisible = 8

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = store.referenceDate(for: context.date)
            let visible = Array(store.prs.prefix(Self.maxVisible))
            let overflowCount = max(0, store.prs.count - visible.count)

            VStack(alignment: .leading, spacing: grid.spacing) {
                if store.prs.isEmpty {
                    if let error = store.errorMessage {
                        errorCard(error)
                    } else {
                        emptyCard
                    }
                } else {
                    if let error = store.errorMessage {
                        WidgetSectionNotice(
                            symbol: "exclamationmark.triangle.fill",
                            color: WidgetPalette.orange,
                            text: error
                        )
                    }

                    prCards(visible, now: now)

                    if overflowCount > 0 {
                        Button(action: onShowAll) {
                            Text("+ \(overflowCount) weitere")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(WidgetPalette.secondaryText)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Leer- & Fehlerkarte

    private var emptyCard: some View {
        let width = grid.frame(for: .medium).width
        let shape = RoundedRectangle(cornerRadius: grid.cornerRadius, style: .continuous)

        return HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.pull")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(WidgetPalette.secondaryText)

            VStack(alignment: .leading, spacing: 2) {
                Text("Keine offenen Pull Requests")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(WidgetPalette.secondaryText)

                if let updatedAt = store.lastUpdatedAt {
                    Text("Stand \(updatedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 12.5))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.secondaryText.opacity(0.8))
                } else if store.isRefreshing {
                    Text("Abfrage läuft …")
                        .font(.system(size: 12.5))
                        .foregroundStyle(WidgetPalette.secondaryText.opacity(0.8))
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        .frame(width: width, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
    }

    private func errorCard(_ message: String) -> some View {
        let width = grid.frame(for: .medium).width
        let shape = RoundedRectangle(cornerRadius: grid.cornerRadius, style: .continuous)

        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(WidgetPalette.orange)

            VStack(alignment: .leading, spacing: 3) {
                Text("Pull Requests nicht abrufbar")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            if !store.isDemoMode {
                CapsuleButton(
                    title: "Neu laden",
                    symbol: "arrow.clockwise",
                    isLoading: store.isRefreshing
                ) {
                    Task { await store.refresh() }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: width, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: shape)
        .overlay(shape.strokeBorder(WidgetPalette.orange.opacity(0.45), lineWidth: 0.75))
    }

    // MARK: - Karten-Raster

    @ViewBuilder
    private func prCards(_ items: [PullRequest], now: Date) -> some View {
        let cardWidth = grid.frame(for: .medium).width

        if grid.orientation == .landscape {
            let rows = chunked(items, size: 2)
            VStack(alignment: .leading, spacing: grid.spacing) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, pair in
                    HStack(alignment: .top, spacing: grid.spacing) {
                        ForEach(pair) { pr in
                            PullRequestCard(
                                pr: pr,
                                viewer: store.viewer,
                                now: now,
                                unread: store.unread(for: pr),
                                width: cardWidth,
                                cornerRadius: grid.cornerRadius,
                                onSelect: { onSelectPR(pr) }
                            )
                        }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: grid.spacing) {
                ForEach(items) { pr in
                    PullRequestCard(
                        pr: pr,
                        viewer: store.viewer,
                        now: now,
                        unread: store.unread(for: pr),
                        width: cardWidth,
                        cornerRadius: grid.cornerRadius,
                        onSelect: { onSelectPR(pr) }
                    )
                }
            }
        }
    }

    private func chunked<T>(_ items: [T], size: Int) -> [[T]] {
        guard size > 0, !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: size).map { start in
            Array(items[start..<min(start + size, items.count)])
        }
    }
}

// MARK: - PR-Karte (fest 3 Zeilen, gleiche Höhe)

private struct PullRequestCard: View {
    let pr: PullRequest
    let viewer: String
    let now: Date
    let unread: PRUnread?
    let width: CGFloat?
    let cornerRadius: CGFloat
    let onSelect: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let repoTitle = PullRequestParser.displayRepo(pr.repo, viewer: viewer)
        let isHighlighted = pr.reviewRequestedFromViewer

        Button(action: onSelect) {
            HStack(alignment: .top, spacing: 12) {
                // Wie auf GitHub: Pull-Request-Symbol links, grün offen, grau als Entwurf.
                Image(systemName: "arrow.triangle.pull")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(pr.isDraft ? GitHubColors.draft : GitHubColors.open)
                    .frame(width: 22)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 6) {
                    // Zeile 1: Repository (Link-Blau), optional „Review von dir“, rechts Status.
                    HStack(alignment: .center, spacing: 6) {
                        Text(repoTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(GitHubColors.link)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        if pr.reviewRequestedFromViewer {
                            Text("Review von dir")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(WidgetPalette.blue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(WidgetPalette.blue.opacity(0.18), in: Capsule())
                                .lineLimit(1)
                                .layoutPriority(1)
                        }

                        ForEach(unread?.labels ?? [], id: \.self) { label in
                            Text(label)
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(WidgetPalette.blue, in: Capsule())
                                .lineLimit(1)
                                .layoutPriority(1)
                        }

                        Spacer(minLength: 6)

                        PRStatusCapsule(status: pr.status)
                    }

                    // Zeile 2: Nummer gut sichtbar + Titel groß.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("#\(pr.number)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .layoutPriority(1)

                        Text(pr.title)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    // Zeile 3 (grau): wie GitHub „geöffnet vor … von …“, Branches, +/−.
                    HStack(alignment: .center, spacing: 6) {
                        Text("vor \(pr.ageText(at: now)) von \(pr.author) · \(pr.headRef) → \(pr.baseRef)")
                            .font(.system(size: 12.5))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Spacer(minLength: 6)

                        HStack(spacing: 4) {
                            Text("+\(pr.additions)")
                                .foregroundStyle(GitHubColors.open)
                            Text("−\(pr.deletions)")
                                .foregroundStyle(GitHubColors.deleted)
                        }
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .layoutPriority(1)
                    }
                }
            }
            .padding(16)
            .frame(minWidth: width, maxWidth: width ?? .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(WidgetPalette.cardPlain)
                    if isHighlighted {
                        shape.fill(
                            LinearGradient(
                                colors: [WidgetPalette.blue.opacity(0.14), WidgetPalette.blue.opacity(0.03)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay(alignment: .leading) {
                if unread != nil {
                    WidgetPalette.blue.frame(width: 4)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    isHighlighted ? WidgetPalette.blue.opacity(0.6) : Color.white.opacity(0.06),
                    lineWidth: isHighlighted ? 1.2 : 0.5
                )
            }
            .opacity(pr.status == .draft ? 0.72 : 1)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

/// Farbige Status-Kapsel für Pull Requests.
private struct PRStatusCapsule: View {
    let status: PRStatus
    var large: Bool = false

    var body: some View {
        Text(status.title)
            .font(.system(size: large ? 13 : 11, weight: .semibold))
            .foregroundStyle(status.color)
            .padding(.horizontal, large ? 10 : 8)
            .padding(.vertical, large ? 4 : 3)
            .background(status.color.opacity(0.18), in: Capsule())
            .lineLimit(1)
            .layoutPriority(1)
    }
}

// MARK: - Große Übersichtsliste für DetailSheet (.section(.pulls))

/// Alle offenen Pull Requests in großer Listen-/Rasteransicht innerhalb eines `DetailSheet`.
struct PullRequestsPageView: View {
    @Environment(PullRequestStore.self) private var store
    let orientation: Orientation
    var onSelectPR: (PullRequest) -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = store.referenceDate(for: context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        if let updatedAt = store.lastUpdatedAt {
                            Text("Stand \(updatedAt.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 14, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(WidgetPalette.secondaryText)
                        } else {
                            Text("Offene Pull Requests")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(WidgetPalette.secondaryText)
                        }

                        Spacer()

                        if !store.isDemoMode {
                            CapsuleButton(
                                title: "Aktualisieren",
                                symbol: "arrow.clockwise",
                                isLoading: store.isRefreshing
                            ) {
                                Task { await store.refresh() }
                            }
                        }
                    }

                    if let error = store.errorMessage {
                        WidgetSectionNotice(
                            symbol: "exclamationmark.triangle.fill",
                            color: WidgetPalette.orange,
                            text: error
                        )
                    }

                    if store.prs.isEmpty {
                        Text("Keine offenen Pull Requests.")
                            .font(.system(size: 14))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .padding(.top, 12)
                    } else {
                        LazyVGrid(
                            columns: Array(
                                repeating: GridItem(.flexible(), spacing: 14),
                                count: orientation == .portrait ? 1 : 2
                            ),
                            spacing: 14
                        ) {
                            ForEach(store.prs) { pr in
                                PullRequestCard(
                                    pr: pr,
                                    viewer: store.viewer,
                                    now: now,
                                    unread: store.unread(for: pr),
                                    width: nil,
                                    cornerRadius: 20,
                                    onSelect: { onSelectPR(pr) }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Detailblatt für einzelnen Pull Request

/// Inhalt für `DetailSheet`: Metadaten, Aktionen (Mergen, Approven, GitHub) und CI-Checks.
struct PullRequestDetailView: View {
    let pr: PullRequest
    let viewer: String
    let now: Date
    let isBusy: Bool
    let actionError: String?
    var comments: [PRComment]? = nil
    var commentsError: String? = nil
    let onRequestMerge: () -> Void
    let onRequestApprove: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                summaryCard
                actionsCard
                conversationCard
                checksCard
            }
        }
    }

    // MARK: Unterhaltung

    /// Kommentare, Reviews und Inline-Kommentare chronologisch wie auf GitHub.
    private var conversationCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .foregroundStyle(GitHubColors.link)
                Text("Unterhaltung")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                if let comments, !comments.isEmpty {
                    Text("\(comments.count)")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                Spacer()
            }

            if let comments {
                if comments.isEmpty {
                    Text("Noch keine Kommentare.")
                        .font(.system(size: 13))
                        .foregroundStyle(WidgetPalette.secondaryText)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(comments) { comment in
                            PRCommentRow(comment: comment, isAuthor: comment.author == pr.author, now: now)
                        }
                    }
                }
            } else if let commentsError {
                Text(commentsError)
                    .font(.system(size: 13))
                    .foregroundStyle(WidgetPalette.red)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Kommentare werden geladen …")
                        .font(.system(size: 13))
                        .foregroundStyle(WidgetPalette.secondaryText)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
    }

    private var summaryCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                PRStatusCapsule(status: pr.status, large: true)

                if pr.reviewRequestedFromViewer {
                    Text("Review von dir")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(WidgetPalette.blue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(WidgetPalette.blue.opacity(0.18), in: Capsule())
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Text("Erstellt vor \(pr.ageText(at: now)) · Aktualisiert vor \(pr.updatedAgeText(at: now))")
                    .font(.system(size: 12.5, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .lineLimit(1)
            }

            (Text(pr.title).foregroundStyle(.white) + Text("  #\(pr.number)").foregroundStyle(WidgetPalette.secondaryText))
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)],
                alignment: .leading,
                spacing: 12
            ) {
                metaChip(title: "Repository", value: pr.repo)
                metaChip(title: "Autor", value: pr.author)
                metaChip(title: "Branches", value: "\(pr.headRef) → \(pr.baseRef)")
                metaChip(
                    title: "Änderungen",
                    value: "+\(pr.additions) −\(pr.deletions) · \(pr.changedFiles) \(pr.changedFiles == 1 ? "Datei" : "Dateien")"
                )
                metaChip(title: "Review", value: reviewLabel.text, valueColor: reviewLabel.color)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
    }

    private var actionsCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let blockReason = pr.mergeBlockReason

        return VStack(alignment: .leading, spacing: 12) {
            if let actionError, !actionError.isEmpty {
                WidgetSectionNotice(
                    symbol: "exclamationmark.triangle.fill",
                    color: WidgetPalette.red,
                    text: actionError
                )
            }

            HStack(spacing: 10) {
                CapsuleButton(
                    title: "Mergen",
                    symbol: "arrow.triangle.merge",
                    background: WidgetPalette.green,
                    foreground: .black,
                    isLoading: isBusy,
                    isDisabled: blockReason != nil || isBusy
                ) {
                    onRequestMerge()
                }

                if pr.canApprove(viewer: viewer) {
                    CapsuleButton(
                        title: "Approven",
                        symbol: "checkmark.seal.fill",
                        background: WidgetPalette.blue.opacity(0.24),
                        foreground: WidgetPalette.blue,
                        isLoading: isBusy,
                        isDisabled: isBusy
                    ) {
                        onRequestApprove()
                    }
                }

                CapsuleButton(
                    title: "Auf GitHub öffnen",
                    symbol: "arrow.up.right.square",
                    background: Color.white.opacity(0.14),
                    foreground: .white
                ) {
                    NSWorkspace.shared.open(pr.url)
                }

                Spacer(minLength: 0)
            }

            if let blockReason {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("Mergen nicht möglich: \(blockReason)")
                        .font(.system(size: 13))
                }
                .foregroundStyle(WidgetPalette.secondaryText)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
    }

    private var checksCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let passedCount = pr.checks.filter { $0.state == .success }.count

        return VStack(alignment: .leading, spacing: 10) {
            WidgetLabel(
                title: "Checks",
                symbol: "checkmark.shield",
                color: checksHeaderColor,
                trailing: pr.checks.isEmpty ? nil : "\(passedCount)/\(pr.checks.count)"
            )

            if pr.checks.isEmpty {
                Text("Keine Checks gemeldet.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(pr.checks.enumerated()), id: \.offset) { index, check in
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Text(checkGlyph(for: check.state))
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(checkColor(for: check.state))
                                    .frame(width: 22, height: 22)
                                    .background(checkColor(for: check.state).opacity(0.18), in: Circle())

                                Text(check.name)
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Spacer(minLength: 8)

                                Text(checkStateTitle(for: check.state))
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(checkColor(for: check.state))
                                    .lineLimit(1)
                                    .layoutPriority(1)
                            }
                            .padding(.vertical, 8)

                            if index < pr.checks.count - 1 {
                                Rectangle()
                                    .fill(WidgetPalette.separator)
                                    .frame(height: 0.5)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
    }

    private func metaChip(title: String, value: String, valueColor: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(WidgetPalette.secondaryText)
            Text(value)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var reviewLabel: (text: String, color: Color) {
        switch pr.reviewDecision {
        case "APPROVED": ("Freigegeben", WidgetPalette.green)
        case "CHANGES_REQUESTED": ("Änderungen erbeten", WidgetPalette.orange)
        case "REVIEW_REQUIRED": ("Review nötig", WidgetPalette.blue)
        default: ("Ausstehend", WidgetPalette.secondaryText)
        }
    }

    private var checksHeaderColor: Color {
        if pr.hasFailedChecks { return WidgetPalette.red }
        if pr.hasPendingChecks { return Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255) }
        if !pr.checks.isEmpty { return WidgetPalette.green }
        return WidgetPalette.secondaryText
    }

    private func checkGlyph(for state: PullRequest.Check.State) -> String {
        switch state {
        case .success: "✓"
        case .failure: "✗"
        case .pending: "…"
        case .neutral: "–"
        }
    }

    private func checkStateTitle(for state: PullRequest.Check.State) -> String {
        switch state {
        case .success: "Bestanden"
        case .failure: "Fehlgeschlagen"
        case .pending: "Läuft"
        case .neutral: "Neutral"
        }
    }

    private func checkColor(for state: PullRequest.Check.State) -> Color {
        switch state {
        case .success: WidgetPalette.green
        case .failure: WidgetPalette.red
        case .pending: Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255)
        case .neutral: WidgetPalette.secondaryText
        }
    }
}


/// Farben im Stil von GitHub (dunkles Thema).
enum GitHubColors {
    static let open = Color(red: 0.247, green: 0.725, blue: 0.314)      // #3fb950
    static let draft = Color(red: 0.569, green: 0.596, blue: 0.631)     // #9198a1
    static let link = Color(red: 0.267, green: 0.576, blue: 0.973)      // #4493f8
    static let deleted = Color(red: 0.973, green: 0.318, blue: 0.286)   // #f85149
}


/// Ein Eintrag der Unterhaltung: Kopfzeile wie GitHub („autor hat kommentiert · vor 2 h“), Text als Markdown.
struct PRCommentRow: View {
    let comment: PRComment
    let isAuthor: Bool
    let now: Date

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(String(comment.author.prefix(1)).uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(avatarColor, in: Circle())
                Text(comment.author)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(action)
                    .font(.system(size: 12.5))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .lineLimit(1)
                if isAuthor {
                    Text("Autor")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.2), lineWidth: 0.75))
                }
                Spacer(minLength: 6)
                Text("vor \(PullRequest.relativeAge(from: comment.createdAt, to: now))")
                    .font(.system(size: 12, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(headerTint, in: UnevenRoundedRectangle(topLeadingRadius: 12, topTrailingRadius: 12))

            if case .inline(let path, let line) = comment.kind, !path.isEmpty {
                Text(line.map { "\(path):\($0)" } ?? path)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(GitHubColors.link)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            }

            if !comment.body.isEmpty {
                MarkdownBlocksView(text: comment.body)
                    .padding(12)
            } else if comment.kind == .description {
                Text("Keine Beschreibung.")
                    .font(.system(size: 13.5).italic())
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .padding(12)
            }
        }
        .background(Color.white.opacity(0.03), in: shape)
        .overlay(shape.strokeBorder(borderColor, lineWidth: 0.75))
    }

    private var action: String {
        switch comment.kind {
        case .description: "hat den PR geöffnet"
        case .comment: "hat kommentiert"
        case .review(let state): PRComment.reviewTitle(state)
        case .inline: "hat im Code kommentiert"
        }
    }

    private var reviewState: String? {
        if case .review(let state) = comment.kind { return state.uppercased() }
        return nil
    }

    private var borderColor: Color {
        if comment.kind == .description { return GitHubColors.link.opacity(0.45) }
        return switch reviewState {
        case "APPROVED": GitHubColors.open.opacity(0.6)
        case "CHANGES_REQUESTED": GitHubColors.deleted.opacity(0.6)
        default: Color.white.opacity(0.10)
        }
    }

    private var headerTint: Color {
        if comment.kind == .description { return GitHubColors.link.opacity(0.14) }
        return switch reviewState {
        case "APPROVED": GitHubColors.open.opacity(0.14)
        case "CHANGES_REQUESTED": GitHubColors.deleted.opacity(0.14)
        default: Color.white.opacity(0.05)
        }
    }

    private var avatarColor: Color {
        let palette: [Color] = [WidgetPalette.blue, WidgetPalette.purple, WidgetPalette.orange, WidgetPalette.green, WidgetPalette.indigo]
        let sum = comment.author.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    /// GitHub-Markdown grob darstellen (fett, Code, Links); Zeilenumbrüche bleiben erhalten.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        )) ?? AttributedString(text)
    }
}


/// Stellt GitHub-Markdown vollständig dar (ohne Kürzen): Überschriften, Listen, Aufgaben, Zitate,
/// Codeblöcke, Absätze. Inline-Formatierung (fett, kursiv, `Code`, Links) pro Block.
struct MarkdownBlocksView: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let content):
            Text(Self.inline(content))
                .font(.system(size: level <= 1 ? 19 : (level == 2 ? 17 : 15), weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 4)
        case .paragraph(let content):
            Text(Self.inline(content))
                .font(.system(size: 13.5))
                .foregroundStyle(Color.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        case .listItem(let marker, let indent, let content):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(marker)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(marker == "☑" ? GitHubColors.open : WidgetPalette.secondaryText)
                Text(Self.inline(content))
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * 16)
        case .quote(let content):
            Text(Self.inline(content))
                .font(.system(size: 13.5))
                .foregroundStyle(WidgetPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 10)
                .overlay(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.25)).frame(width: 3)
                }
        case .code(let content):
            Text(content)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .rule:
            Rectangle().fill(Color.white.opacity(0.15)).frame(height: 1)
        case .table(let header, let alignments, let rows):
            MarkdownTableView(header: header, alignments: alignments, rows: rows)
        }
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace, failurePolicy: .returnPartiallyParsedIfPossible)
        )) ?? AttributedString(text)
    }
}

/// Einfache Zerlegung von GitHub-Markdown in Blöcke.
nonisolated enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case listItem(marker: String, indent: Int, text: String)
    case quote(String)
    case code(String)
    case table(header: [String], alignments: [TableAlignment], rows: [[String]])
    case rule

    enum TableAlignment: Equatable { case leading, center, trailing }

    static func parse(_ raw: String) -> [MarkdownBlock] {
        // HTML-Kommentare (z. B. aus PR-Vorlagen) ausblenden.
        var source = raw.replacingOccurrences(of: "\r\n", with: "\n")
        while let start = source.range(of: "<!--"), let end = source.range(of: "-->", range: start.upperBound..<source.endIndex) {
            source.removeSubrange(start.lowerBound..<end.upperBound)
        }

        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var code: [String]?

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
        }

        let lines = source.components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            let line = lines[index]
            index += 1
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // Tabelle: Kopfzeile mit |, darunter Trennzeile aus -, : und |.
            if code == nil, trimmed.contains("|"), index < lines.count,
               let alignments = tableAlignments(lines[index]) {
                let header = tableCells(trimmed)
                if header.count == alignments.count || header.count > 1 {
                    flush()
                    index += 1
                    var rows: [[String]] = []
                    while index < lines.count {
                        let rowLine = lines[index].trimmingCharacters(in: .whitespaces)
                        guard !rowLine.isEmpty, rowLine.contains("|") else { break }
                        var cells = tableCells(rowLine)
                        if cells.count < header.count { cells += Array(repeating: "", count: header.count - cells.count) }
                        rows.append(Array(cells.prefix(header.count)))
                        index += 1
                    }
                    let fitted = (0..<header.count).map { $0 < alignments.count ? alignments[$0] : .leading }
                    blocks.append(.table(header: header, alignments: fitted, rows: rows))
                    continue
                }
            }
            if trimmed.hasPrefix("```") {
                if let open = code {
                    blocks.append(.code(open.joined(separator: "\n")))
                    code = nil
                } else {
                    flush()
                    code = []
                }
                continue
            }
            if code != nil { code?.append(line); continue }

            if trimmed.isEmpty { flush(); continue }
            if trimmed.hasPrefix("#") {
                let level = trimmed.prefix(while: { $0 == "#" }).count
                let rest = trimmed.dropFirst(level)
                if level <= 6, rest.first == " " {
                    flush()
                    blocks.append(.heading(level: level, text: rest.trimmingCharacters(in: .whitespaces)))
                    continue
                }
            }
            if trimmed == "---" || trimmed == "***" || trimmed == "___" { flush(); blocks.append(.rule); continue }
            if trimmed.hasPrefix(">") {
                if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))); paragraph = [] }
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            let indent = (line.prefix(while: { $0 == " " }).count) / 2
            if let item = listItem(trimmed) {
                flush()
                blocks.append(.listItem(marker: item.marker, indent: indent, text: item.text))
                continue
            }
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))); quote = [] }
            paragraph.append(trimmed)
        }
        if let open = code { blocks.append(.code(open.joined(separator: "\n"))) }
        flush()
        return blocks
    }

    /// Zellen einer Tabellenzeile; führende/abschließende | sind optional, \| bleibt Text.
    static func tableCells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") && !text.hasSuffix("\\|") { text.removeLast() }
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in text {
            if escaped { current.append(character); escaped = false; continue }
            if character == "\\" { escaped = true; continue }
            if character == "|" { cells.append(current.trimmingCharacters(in: .whitespaces)); current = ""; continue }
            current.append(character)
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    /// Trennzeile wie `| --- | :---: | ---: |` → Ausrichtungen, sonst nil.
    static func tableAlignments(_ line: String) -> [TableAlignment]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-"), trimmed.allSatisfy({ "|-: ".contains($0) }) else { return nil }
        let cells = tableCells(trimmed)
        guard !cells.isEmpty, cells.allSatisfy({ !$0.isEmpty && $0.contains("-") }) else { return nil }
        return cells.map { cell in
            switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
            case (true, true): .center
            case (false, true): .trailing
            default: .leading
            }
        }
    }

    private static func listItem(_ line: String) -> (marker: String, text: String)? {
        for bullet in ["- ", "* ", "+ "] where line.hasPrefix(bullet) {
            let rest = String(line.dropFirst(2))
            if rest.hasPrefix("[ ] ") { return ("☐", String(rest.dropFirst(4))) }
            if rest.lowercased().hasPrefix("[x] ") { return ("☑", String(rest.dropFirst(4))) }
            return ("•", rest)
        }
        let digits = line.prefix(while: \.isNumber)
        if !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". ") {
            return ("\(digits).", String(line.dropFirst(digits.count + 2)))
        }
        return nil
    }
}


/// Markdown-Tabelle wie auf GitHub: Kopfzeile fett, Rahmenlinien, abwechselnde Zeilen; breit → horizontal scrollbar.
struct MarkdownTableView: View {
    let header: [String]
    let alignments: [MarkdownBlock.TableAlignment]
    let rows: [[String]]

    var body: some View {
        // Passt die Tabelle in die Breite, normal zeigen; sonst seitlich scrollbar.
        ViewThatFits(in: .horizontal) {
            grid
            ScrollView(.horizontal, showsIndicators: false) { grid }
        }
    }

    private var grid: some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(header.indices, id: \.self) { column in
                    cell(header[column], column: column, bold: true)
                }
            }
            .background(Color.white.opacity(0.08))
            ForEach(rows.indices, id: \.self) { row in
                GridRow {
                    ForEach(header.indices, id: \.self) { column in
                        cell(rows[row][column], column: column, bold: false)
                    }
                }
                .background(row % 2 == 1 ? Color.white.opacity(0.04) : Color.clear)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .fixedSize(horizontal: true, vertical: false)
    }

    private func cell(_ text: String, column: Int, bold: Bool) -> some View {
        let alignment = alignments[column]
        return Text(MarkdownBlocksView.inline(text))
            .font(.system(size: 13, weight: bold ? .semibold : .regular))
            .foregroundStyle(Color.white.opacity(bold ? 1 : 0.9))
            .multilineTextAlignment(alignment == .trailing ? .trailing : (alignment == .center ? .center : .leading))
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 60, maxWidth: 320,
                   alignment: alignment == .trailing ? .trailing : (alignment == .center ? .center : .leading))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .gridCellAnchor(alignment == .trailing ? .trailing : (alignment == .center ? .center : .leading))
            .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.75) }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.75) }
    }
}

/// Zähl-Abzeichen neben der Überschrift „PRs“ samt „Alle gelesen“.
struct PRUnreadBadge: View {
    @Environment(PullRequestStore.self) private var store

    var body: some View {
        let count = store.unreadCount
        if count > 0 {
            HStack(spacing: 8) {
                Text("\(count)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(minWidth: 24, minHeight: 24)
                    .background(WidgetPalette.blue, in: Capsule())
                    .accessibilityLabel("\(count) ungelesen")

                CapsuleButton(title: "Alle gelesen", symbol: "checkmark") {
                    store.markAllRead()
                }
            }
        }
    }
}
