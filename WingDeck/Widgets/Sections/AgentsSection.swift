//
//  AgentsSection.swift
//  WingDeck
//
//  Abschnitt „Agenten“: Überblick-Widget, Sitzungskarten mit eingerückten Unteragenten
//  und Detailansicht mit den letzten 15 Tätigkeiten.
//

import CoreGraphics
import Foundation
import AppKit
import SwiftUI

/// Abschnitt „Agenten“ ganz oben im Feed: Überblick + Sitzungskarten.
struct AgentsSection: View {
    @Environment(AgentStore.self) private var store
    @Environment(\.widgetGrid) private var grid

    var onSelectSession: (AgentSession) -> Void

    private static let maxVisibleRoots = 8

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            let now = store.referenceDate(for: context.date)
            let overview = store.overview(at: now)
            let nodes = store.visibleNodes(at: now)
            let visibleRoots = Array(nodes.prefix(Self.maxVisibleRoots))
            let overflowCount = max(0, nodes.count - visibleRoots.count)

            VStack(alignment: .leading, spacing: grid.spacing) {
                overviewCard(overview)

                if visibleRoots.isEmpty {
                    emptyCard
                } else {
                    sessionCards(visibleRoots, now: now)
                }

                if overflowCount > 0 {
                    Text("+ \(overflowCount) weitere")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Überblick (Medium)

    /// Volle Breite statt halbleerer Karte: Kennzahlen links, Werkzeuge rechts.
    private func overviewCard(_ overview: AgentOverview) -> some View {
        let isWide = grid.orientation == .landscape
        let layout = isWide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 18))
        return layout {
            HStack(alignment: .top, spacing: 16) {
                overviewMetric(
                    value: overview.workingCount,
                    label: "aktiv",
                    color: overview.workingCount > 0 ? WidgetPalette.green : .white,
                    isLive: overview.workingCount > 0
                )
                overviewMetric(
                    value: overview.waitingCount,
                    label: "wartet",
                    color: overview.waitingCount > 0 ? WidgetPalette.orange : WidgetPalette.secondaryText
                )
                overviewMetric(
                    value: overview.finishedLastHourCount,
                    label: "fertig (1 Std)",
                    color: WidgetPalette.secondaryText
                )
            }
            .frame(maxWidth: .infinity)

            HStack(spacing: 10) {
                ForEach(AgentTool.allCases) { tool in
                    toolTile(tool, active: overview.activeCountByTool[tool] ?? 0)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(18)
        .frame(width: grid.contentWidth, alignment: .leading)
        .cardSurface(radius: grid.cornerRadius)
        .animation(DeckMotion.value, value: overview.workingCount)
    }

    private func toolTile(_ tool: AgentTool, active: Int) -> some View {
        VStack(spacing: 7) {
            AgentToolIcon(tool: tool, size: 28)
            Text(active > 0 ? "\(tool.shortTitle) \(active)" : tool.shortTitle)
                .font(.system(size: 12, weight: active > 0 ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(active > 0 ? .white : WidgetPalette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 74)
        .background(active > 0 ? tool.color.opacity(0.18) : .white.opacity(0.045),
                    in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(active > 0 ? tool.color.opacity(0.45) : .clear, lineWidth: 0.75))
        .opacity(active > 0 ? 1 : 0.7)
    }

    private func overviewMetric(value: Int, label: String, color: Color, isLive: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .contentTransition(.numericText())
                .animation(DeckMotion.value, value: value)
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            HStack(spacing: 6) {
                if isLive { PulsingDot(color: color) }
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Leerzustand

    private var emptyCard: some View {
        let width = grid.contentWidth
        return HStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(WidgetPalette.secondaryText)
            Text("Gerade arbeitet kein Agent")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(WidgetPalette.secondaryText)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 18)
        .frame(width: width, alignment: .leading)
        .cardSurface(radius: grid.cornerRadius)
    }

    // MARK: - Sitzungskarten

    @ViewBuilder
    private func sessionCards(_ roots: [AgentNode], now: Date) -> some View {
        let cardWidth = grid.frame(for: .medium).width

        if grid.orientation == .landscape {
            let rows = chunked(roots, size: 2)
            VStack(alignment: .leading, spacing: grid.spacing) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, pair in
                    HStack(alignment: .top, spacing: grid.spacing) {
                        ForEach(pair) { node in
                            AgentSessionCard(
                                node: node,
                                now: now,
                                width: pair.count == 1 ? grid.contentWidth : cardWidth,
                                cornerRadius: grid.cornerRadius,
                                onSelectSession: onSelectSession
                            )
                        }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: grid.spacing) {
                ForEach(roots) { node in
                    AgentSessionCard(
                        node: node,
                        now: now,
                        width: cardWidth,
                        cornerRadius: grid.cornerRadius,
                        onSelectSession: onSelectSession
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

// MARK: - Sitzungskarte (Wurzel + eingerückte Unteragenten)

private struct AgentSessionCard: View {
    let node: AgentNode
    let now: Date
    let width: CGFloat
    let cornerRadius: CGFloat
    let onSelectSession: (AgentSession) -> Void

    var body: some View {
        let session = node.session
        let isWaiting = session.state == .waiting
        let isFinished = session.state == .finished
        let descendants = Self.flattenChildren(of: node, depth: 1)

        VStack(alignment: .leading, spacing: 10) {
            Button {
                onSelectSession(session)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    // Zeile 1: Tool-Symbol, Titel/Rolle, rechts Zustand-Kapsel & Laufzeit.
                    HStack(alignment: .center, spacing: 8) {
                        AgentToolIcon(session: session, size: 24)

                        Text(primaryTitle(for: session))
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 8)

                        StateCapsule(state: session.state)

                        Text(session.runtimeText(at: now))
                            .font(.system(size: 12, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }

                    // Zeile 2: Modell · Stufe · Projekt (grau).
                    do {
                        Text(session.metadataLine.isEmpty ? session.tool.title : session.metadataLine)
                            .font(.system(size: 12.5))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.leading, 32)
                    }

                    // Zeile 3: Aktuelle Tätigkeit (einzeilig abgeschnitten).
                    // Immer vorhanden, damit alle Karten gleich hoch sind.
                    let activity = session.statusLine
                    Text(activity ?? (session.state == .finished ? "Abgeschlossen" : "Keine Tätigkeit"))
                        .font(.system(size: 13))
                        .foregroundStyle(activity != nil ? Color.white.opacity(0.84) : WidgetPalette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, 32)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)

            if !descendants.isEmpty {
                Rectangle()
                    .fill(WidgetPalette.separator)
                    .frame(height: 0.5)

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(descendants) { item in
                        SubagentRow(
                            session: item.session,
                            depth: item.depth,
                            now: now,
                            onSelect: { onSelectSession(item.session) }
                        )
                    }
                }
            }
        }
        .padding(16)
        .frame(width: width, alignment: .leading)
        .cardSurface(radius: cornerRadius, tint: isWaiting ? WidgetPalette.orange : nil, isHighlighted: isWaiting)
        .animation(DeckMotion.snappy, value: session.state)
        .opacity(isFinished ? 0.62 : 1)
    }

    private func primaryTitle(for session: AgentSession) -> String {
        if let role = session.role,
           !role.isEmpty,
           !session.displayTitle.localizedCaseInsensitiveContains(role) {
            return "\(session.displayTitle) · \(role)"
        }
        return session.displayTitle
    }

    private static func flattenChildren(of node: AgentNode, depth: Int) -> [FlattenedChild] {
        var result: [FlattenedChild] = []
        for child in node.children {
            result.append(FlattenedChild(depth: depth, session: child.session))
            result.append(contentsOf: flattenChildren(of: child, depth: min(depth + 1, 3)))
        }
        return result
    }
}

private nonisolated struct FlattenedChild: Identifiable, Sendable {
    let depth: Int
    let session: AgentSession

    var id: String { session.id }
}

private struct SubagentRow: View {
    let session: AgentSession
    let depth: Int
    let now: Date
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: 6) {
                    Text("↳")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(WidgetPalette.secondaryText)

                    AgentToolIcon(session: session, size: 16)

                    Text(compactTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 6)

                    StateCapsule(state: session.state, compact: true)

                    Text(session.runtimeText(at: now))
                        .font(.system(size: 11.5, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .lineLimit(1)
                        .layoutPriority(1)
                }

                let subDetail = secondaryLine
                if !subDetail.isEmpty {
                    Text(subDetail)
                        .font(.system(size: 12))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, 18)
                }
            }
            .padding(.leading, CGFloat(max(0, depth - 1)) * 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .opacity(session.state == .finished ? 0.55 : 1)
    }

    private var compactTitle: String {
        if let role = session.role, !role.isEmpty, !session.displayTitle.localizedCaseInsensitiveContains(role) {
            return "\(role): \(session.displayTitle)"
        }
        return session.displayTitle
    }

    private var secondaryLine: String {
        var parts: [String] = []
        if let model = session.model, !model.isEmpty {
            if let effort = session.effort, !effort.isEmpty {
                parts.append("\(model) · \(effort)")
            } else {
                parts.append(model)
            }
        }
        if let activity = session.statusLine {
            parts.append(activity)
        }
        return parts.joined(separator: " — ")
    }
}

/// Farbige Zustand-Kapsel (arbeitet · wartet · fertig).
private struct StateCapsule: View {
    let state: AgentState
    var compact: Bool = false

    var body: some View {
        HStack(spacing: 5) {
            if state == .working { PulsingDot(color: state.color, size: 6) }
            Text(state.label)
        }
            .font(.system(size: compact ? 11 : 12, weight: .semibold))
            .foregroundStyle(state.color)
            .padding(.horizontal, compact ? 7 : 8)
            .padding(.vertical, compact ? 2 : 3)
            .background(state.color.opacity(0.18), in: Capsule())
            .lineLimit(1)
            .layoutPriority(1)
    }
}

// MARK: - Detailblatt (letzte 15 Tätigkeiten)

/// Inhalt für `DetailSheet`: Metadaten und die letzten 15 Tätigkeiten einer Sitzung.
struct AgentSessionDetailView: View {
    let session: AgentSession
    let now: Date

    var body: some View {
        DetailScroll {
            VStack(alignment: .leading, spacing: 18) {
                summaryCard
                activitiesCard
            }
        }
    }

    private var summaryCard: some View {
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(session.state.detailedLabel)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(session.state.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(session.state.color.opacity(0.18), in: Capsule())

                Text("Laufzeit \(session.runtimeText(at: now))")
                    .font(.system(size: 13, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(WidgetPalette.secondaryText)

                Spacer(minLength: 8)
            }

            HStack(spacing: 14) {
                if let model = session.model, !model.isEmpty {
                    metaChip(title: "Modell", value: model)
                }
                if let effort = session.effort, !effort.isEmpty {
                    metaChip(title: "Stufe", value: effort)
                }
                if let project = session.project, !project.isEmpty {
                    metaChip(title: "Projekt", value: project)
                }
                if let role = session.role, !role.isEmpty {
                    metaChip(title: "Rolle", value: role)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 20)
    }

    private func metaChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(WidgetPalette.secondaryText)
            Text(value)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
    }

    private var activitiesCard: some View {
        let items = Array(session.activities.prefix(ReaderLimits.maxActivities))

        return VStack(alignment: .leading, spacing: 10) {
            WidgetLabel(
                title: "Letzte Tätigkeiten",
                symbol: "list.bullet.rectangle",
                color: session.tool.color,
                trailing: items.isEmpty ? nil : "\(items.count)"
            )

            if items.isEmpty {
                Text("Noch keine Tätigkeiten bekannt.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        VStack(spacing: 0) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(formattedTime(item.timestamp))
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(WidgetPalette.secondaryText)
                                    .frame(width: 62, alignment: .leading)

                                Image(systemName: item.phrase?.symbol ?? "circle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(session.tool.color)
                                    .frame(width: 22)
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.phrase?.headline ?? item.displayLine)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.white)
                                    if let detail = item.detailLine {
                                        Text(detail)
                                            .font(.system(size: 12))
                                            .foregroundStyle(WidgetPalette.secondaryText)
                                    }
                                }
                                .lineLimit(2)
                                .truncationMode(.tail)

                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 8)

                            if index < items.count - 1 {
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
        .cardSurface(radius: 20)
    }

    private func formattedTime(_ date: Date?) -> String {
        guard let date else { return "–" }
        return date.formatted(date: .omitted, time: .standard)
    }
}


/// Symbol eines KI-Tools: eigenes Emblem aus `agent-icons/<tool>.png` (nur lokal), sonst SF-Symbol.
struct AgentToolIcon: View {
    let tool: AgentTool
    let emblem: String?
    let size: CGFloat

    init(tool: AgentTool, size: CGFloat) {
        self.init(tool: tool, emblem: tool.emblemName, size: size)
    }

    /// Bei lokalen Modellen das Logo des Modells.
    init(session: AgentSession, size: CGFloat) {
        self.init(tool: session.tool, emblem: session.emblemName, size: size)
    }

    private init(tool: AgentTool, emblem: String?, size: CGFloat) {
        self.tool = tool
        self.emblem = emblem
        self.size = size
    }

    var body: some View {
        if let emblem, let image = AgentEmblem.image(named: emblem) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: tool.symbol)
                .font(.system(size: size * 0.64, weight: .semibold))
                .foregroundStyle(tool.color)
                .frame(width: size, height: size)
        }
    }
}

/// Lokale Embleme unter `~/Library/Application Support/WingDeck/agent-icons/` (nie im Repository).
enum AgentEmblem {
    @MainActor private static var cache: [String: NSImage?] = [:]

    nonisolated static var directory: URL {
        URL.applicationSupportDirectory.appending(path: "WingDeck/agent-icons", directoryHint: .isDirectory)
    }

    @MainActor static func image(named name: String) -> NSImage? {
        if let cached = cache[name] { return cached }
        let image = NSImage(contentsOf: directory.appending(path: "\(name).png"))
        cache[name] = image
        return image
    }
}
