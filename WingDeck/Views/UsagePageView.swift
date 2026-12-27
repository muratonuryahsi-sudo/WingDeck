//
//  UsagePageView.swift
//  WingDeck
//
//  KI-Detailansicht: alle verbleibenden Limits und Reset-Countdowns je Tool.
//

import Foundation
import SwiftUI

struct UsagePageView: View {
    @Environment(UsageStore.self) private var store
    let orientation: Orientation
    /// Lädt beim Öffnen des Detailblatts.
    var isActive = true

    var body: some View {
        // Countdown alle 30 Sekunden neu zeichnen, auch ohne neue Daten.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            DetailScroll {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("Verbleibende Kontingente")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(WidgetPalette.secondaryText)
                        Spacer()
                        CapsuleButton(
                            title: "Aktualisieren",
                            symbol: "arrow.clockwise",
                            isLoading: store.isRefreshing
                        ) {
                            Task { await store.refresh(force: true) }
                        }
                    }

                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(), spacing: 16, alignment: .top),
                            count: orientation == .portrait ? 1 : 2
                        ),
                        spacing: 16
                    ) {
                        ForEach(store.visibleSources) { source in
                            SourceDetailCard(source: source, now: context.date)
                        }
                    }
                }
            }
        }
        .task(id: isActive) {
            if isActive { await store.refresh(force: false) }
        }
    }
}

private struct SourceDetailCard: View {
    let source: UsageStore.Source
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(source.usages) { usage in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        UsageLogo(sourceID: source.id, usageName: usage.name, size: 28)
                        Text(usage.name)
                            .font(.system(size: 18, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if let detail = usage.detail {
                            Text(detail)
                                .font(.callout)
                                .foregroundStyle(WidgetPalette.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    if let local = usage.local {
                        HStack {
                            Text(local.availability.label)
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundStyle(local.availability.color)
                            Spacer(minLength: 8)
                            Text([local.speedText, local.todayText].compactMap { $0 }.joined(separator: " · "))
                                .font(.callout)
                                .monospacedDigit()
                                .foregroundStyle(WidgetPalette.secondaryText)
                        }
                        Text("Läuft auf dem eigenen Rechner, ohne Limit")
                            .font(.caption)
                            .foregroundStyle(WidgetPalette.secondaryText)
                    } else if usage.meters.isEmpty {
                        Text("Keine Limits gemeldet")
                            .font(.callout)
                            .foregroundStyle(WidgetPalette.secondaryText)
                    }
                    ForEach(usage.meters, id: \.title) { meter in
                        MeterRow(meter: meter, now: now)
                    }
                    if let updated = usage.updatedAt {
                        Text("Stand: \(UsageMeter.countdown(to: now, from: updated)) alt")
                            .font(.caption)
                            .foregroundStyle(now.timeIntervalSince(updated) > 3600 ? WidgetPalette.orange : WidgetPalette.secondaryText)
                    }
                }
            }
            if source.usages.isEmpty && source.error == nil {
                Text(source.id).font(.system(size: 18, weight: .semibold))
                ProgressView().controlSize(.small)
            }
            if let error = source.error {
                if source.usages.isEmpty {
                    Text(source.id).font(.system(size: 18, weight: .semibold))
                }
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(WidgetPalette.orange)
                    .textSelection(.enabled)
                if !source.usages.isEmpty, let fetched = source.fetchedAt {
                    Text("Werte vom letzten erfolgreichen Abruf vor \(UsageMeter.countdown(to: now, from: fetched))")
                        .font(.caption)
                        .foregroundStyle(WidgetPalette.orange)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 22)
    }
}

private struct MeterRow: View {
    let meter: UsageMeter
    let now: Date

    var body: some View {
        let used = meter.effectiveUsed(at: now)
        let remaining = 1 - used
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(meter.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(Int((remaining * 100).rounded())) %")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color(for: remaining))
            }
            MeterBar(fraction: remaining, tint: color(for: remaining))
            if let reset = meter.resetsAt {
                Text(reset <= now ? "Zurückgesetzt" : "Reset in \(UsageMeter.countdown(to: reset, from: now))")
                    .font(.caption)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
        }
    }

    private func color(for remaining: Double) -> Color {
        switch remaining {
        case ..<0.15: WidgetPalette.red
        case ..<0.4: WidgetPalette.orange
        default: WidgetPalette.green
        }
    }
}
