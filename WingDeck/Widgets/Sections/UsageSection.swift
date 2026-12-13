//
//  UsageSection.swift
//  WingDeck
//
//  Abschnitt „KI-Limits“: verbleibende Kontingente je Tool als Ringanzeigen in Medium-Widgets.
//

import CoreGraphics
import Foundation
import SwiftUI

struct UsageSection: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.widgetGrid) private var grid

    var onOpenDetail: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let entries = buildEntries(at: now)
            let groups = chunked(entries, size: 4)
            let errors = sourceErrors()

            VStack(alignment: .leading, spacing: 12) {
                if let notice = noticeText(for: errors) {
                    WidgetSectionNotice(
                        symbol: "exclamationmark.triangle.fill",
                        color: WidgetPalette.orange,
                        text: notice
                    )
                }

                VStack(alignment: .leading, spacing: grid.spacing) {
                    if grid.orientation == .landscape {
                        let rows = chunked(groups, size: 2)
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, pair in
                            HStack(alignment: .top, spacing: grid.spacing) {
                                ForEach(Array(pair.enumerated()), id: \.offset) { _, group in
                                    groupCard(group)
                                }
                            }
                        }
                    } else {
                        ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                            groupCard(group)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onScrollVisibilityChange(threshold: 0.1) { visible in
            if visible {
                Task { await store.refresh(force: false) }
            }
        }
    }

    // MARK: - Karte

    private var gaugeDiameter: CGFloat {
        min(78, max(54, (grid.frame(for: .medium).width - 64) / 4.8))
    }

    private func groupCard(_ group: [GaugeEntry]) -> some View {
        let diameter = gaugeDiameter
        let stroke: CGFloat = diameter < 64 ? 6 : 7

        return WidgetCard(size: .medium, style: .plain, onTap: onOpenDetail) {
            HStack(spacing: 8) {
                ForEach(group) { entry in
                    RingGauge(
                        fraction: entry.fraction,
                        color: entry.color,
                        centerText: entry.centerText,
                        title: entry.title,
                        subtitle: entry.subtitle,
                        diameter: diameter,
                        lineWidth: stroke
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    // MARK: - Aufbereitung

    private func buildEntries(at now: Date) -> [GaugeEntry] {
        var result: [GaugeEntry] = []

        for source in store.sources {
            let color = color(for: source.id)

            if source.usages.isEmpty {
                result.append(
                    GaugeEntry(
                        id: "\(source.id)-placeholder",
                        fraction: 0,
                        color: color,
                        centerText: "–",
                        title: source.id,
                        subtitle: source.error != nil ? "Fehler" : "Lädt …"
                    )
                )
                continue
            }

            for (index, usage) in source.usages.enumerated() {
                result.append(entry(for: usage, sourceID: source.id, index: index, color: color, now: now))
            }
        }

        return result
    }

    private func entry(
        for usage: ProviderUsage,
        sourceID: String,
        index: Int,
        color: Color,
        now: Date
    ) -> GaugeEntry {
        let entryID = "\(sourceID)-\(index)-\(usage.name)"

        // Primäres Meter: höchster effektiver Verbrauch, bei Gleichstand das erste.
        if let meter = primaryMeter(in: usage.meters, at: now) {
            let remaining = min(max(1 - meter.effectiveUsed(at: now), 0), 1)
            return GaugeEntry(
                id: entryID,
                fraction: remaining,
                color: color,
                centerText: "\(Int((remaining * 100).rounded()))",
                title: usage.name,
                subtitle: subtitle(for: meter, now: now)
            )
        }

        // Unbegrenztes Kontingent (z. B. Copilot ohne Limit).
        if isUnlimited(usage) {
            return GaugeEntry(
                id: entryID,
                fraction: 1.0,
                color: color,
                centerText: "∞",
                title: usage.name,
                subtitle: "Unbegrenzt"
            )
        }

        return GaugeEntry(
            id: entryID,
            fraction: 0,
            color: color,
            centerText: "–",
            title: usage.name,
            subtitle: usage.detail ?? "Kein Limit"
        )
    }

    private func primaryMeter(in meters: [UsageMeter], at now: Date) -> UsageMeter? {
        meters.max { $0.effectiveUsed(at: now) < $1.effectiveUsed(at: now) } ?? meters.first
    }

    private func isUnlimited(_ usage: ProviderUsage) -> Bool {
        usage.detail?.localizedCaseInsensitiveContains("unbegrenzt") == true
    }

    private func subtitle(for meter: UsageMeter, now: Date) -> String {
        guard let reset = meter.resetsAt else { return meter.title }
        if reset <= now { return "Zurückgesetzt" }
        return "Reset \(shortCountdown(to: reset, from: now))"
    }

    private func shortCountdown(to date: Date, from now: Date) -> String {
        let seconds = Int(date.timeIntervalSince(now))
        guard seconds > 0 else { return "jetzt" }
        let minutes = seconds / 60
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 { return "\(days) T" }
        if hours > 0 { return "\(hours) h" }
        return "\(max(minutes, 1)) m"
    }

    private func color(for sourceID: String) -> Color {
        switch sourceID {
        case "Claude": WidgetPalette.orange
        case "Codex": .white
        case "Copilot": WidgetPalette.indigo
        case "Antigravity": WidgetPalette.cyan
        default: WidgetPalette.blue
        }
    }

    private func sourceErrors() -> [(id: String, message: String)] {
        store.sources.compactMap { source in
            guard let error = source.error, !error.isEmpty else { return nil }
            return (source.id, error)
        }
    }

    private func noticeText(for errors: [(id: String, message: String)]) -> String? {
        guard !errors.isEmpty else { return nil }
        if errors.count == 1, let single = errors.first {
            if single.message.hasPrefix(single.id) {
                return single.message
            }
            return "\(single.id): \(single.message)"
        }
        let names = errors.map(\.id).joined(separator: ", ")
        return "Abruf fehlgeschlagen: \(names)"
    }

    private func chunked<T>(_ items: [T], size: Int) -> [[T]] {
        guard size > 0, !items.isEmpty else { return [] }
        return stride(from: 0, to: items.count, by: size).map { start in
            Array(items[start..<min(start + size, items.count)])
        }
    }
}

private nonisolated struct GaugeEntry: Identifiable, Sendable {
    let id: String
    let fraction: Double
    let color: Color
    let centerText: String
    let title: String
    let subtitle: String
}
