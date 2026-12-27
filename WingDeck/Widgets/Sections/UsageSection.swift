//
//  UsageSection.swift
//  WingDeck
//
//  Abschnitt „KI-Limits“: verbleibende Kontingente je Tool als Ringanzeigen in Medium-Widgets.
//

import CoreGraphics
import Foundation
import AppKit
import SwiftUI

struct UsageSection: View {
    @Environment(UsageStore.self) private var store
    @Environment(\.widgetGrid) private var grid

    var onOpenDetail: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let entries = buildEntries(at: now)
            let errors = sourceErrors()

            VStack(alignment: .leading, spacing: 12) {
                if let notice = noticeText(for: errors) {
                    WidgetSectionNotice(
                        symbol: "exclamationmark.triangle.fill",
                        color: WidgetPalette.orange,
                        text: notice
                    )
                }

                usageCard(entries)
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

    /// Eine breite Karte: alle Kontingente gleichmäßig nebeneinander, App-Logo im Ring.
    private func usageCard(_ entries: [GaugeEntry]) -> some View {
        let perRow = grid.orientation == .landscape ? max(1, min(entries.count, 6)) : 3
        let rows = chunked(entries, size: perRow)
        return Button(action: onOpenDetail) {
            VStack(spacing: 22) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(row) { entry in
                            UsageGauge(entry: entry)
                                .frame(maxWidth: .infinity)
                        }
                        // Letzte Zeile linksbündig im gleichen Raster halten.
                        ForEach(0..<max(0, perRow - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
            }
            .padding(.vertical, 22)
            .padding(.horizontal, 12)
            .frame(width: grid.contentWidth)
            .cardSurface(radius: grid.cornerRadius)
        }
        .buttonStyle(.pressable)
    }

    // MARK: - Aufbereitung

    private func buildEntries(at now: Date) -> [GaugeEntry] {
        var result: [GaugeEntry] = []

        for source in store.visibleSources {
            let color = color(for: source.id)

            if source.usages.isEmpty {
                result.append(
                    GaugeEntry(
                        id: "\(source.id)-placeholder",
                        fraction: 0,
                        color: color,
                        centerText: "–",
                        sourceID: source.id,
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

        // Lokales Modell: kein Kontingent, also Zustand statt Prozent.
        if let local = usage.local {
            return GaugeEntry(id: entryID, fraction: 0, color: local.availability == .off ? WidgetPalette.secondaryText : color,
                              centerText: local.availability.label, sourceID: sourceID, title: usage.name,
                              subtitle: "", local: local)
        }

        // Primäres Meter: höchster effektiver Verbrauch, bei Gleichstand das erste.
        if let meter = primaryMeter(in: usage.meters, at: now) {
            let remaining = min(max(1 - meter.effectiveUsed(at: now), 0), 1)
            let age = UsageFreshness.staleAge(updatedAt: usage.updatedAt, now: now)
            let windows = usage.meters.sorted { $0.title != "Woche" && $1.title == "Woche" }
            return GaugeEntry(
                id: entryID,
                fraction: remaining,
                color: age == nil ? color : WidgetPalette.secondaryText,
                centerText: "\(Int((remaining * 100).rounded())) %",
                sourceID: sourceID,
                title: usage.name,
                subtitle: age.map { "Stand vor \(shortCountdown(to: now, from: now.addingTimeInterval(-$0)))" } ?? "",
                windows: windows.map { GaugeWindow(meter: $0, now: now) }
            )
        }

        // Unbegrenztes Kontingent (z. B. Copilot ohne Limit).
        if isUnlimited(usage) {
            return GaugeEntry(
                id: entryID,
                fraction: 1.0,
                color: color,
                centerText: "∞",
                sourceID: sourceID,
                title: usage.name,
                subtitle: "Unbegrenzt"
            )
        }

        return GaugeEntry(
            id: entryID,
            fraction: 0,
            color: color,
            centerText: "–",
            sourceID: sourceID,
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
        case "Bonsai": AgentTool.local.color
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
    let sourceID: String
    let title: String
    let subtitle: String
    var windows: [GaugeWindow] = []
    var local: LocalModelStatus? = nil
}

/// Gleiche Reihenfolge für alle Anbieter, unabhängig vom aktuellen Verbrauch.
nonisolated struct GaugeWindow: Sendable {
    let title: String
    let remaining: String
    let countdown: String
    var description: String {
        let reset = countdown == "–" ? "Reset unbekannt" : "Reset in \(countdown)"
        return "\(title), \(remaining) übrig, \(reset)"
    }

    init(meter: UsageMeter, now: Date) {
        title = meter.title
        remaining = "\(Int(((1 - meter.effectiveUsed(at: now)) * 100).rounded())) %"
        countdown = meter.resetsAt.map { reset in
            if reset <= now { return "jetzt" }
            return UsageMeter.countdown(to: reset, from: now)
                .replacingOccurrences(of: " min", with: "m")
                .replacingOccurrences(of: " h", with: "h")
                .replacingOccurrences(of: " T", with: "T")
        } ?? "–"
    }
}

/// Ring mit echtem App-Logo in der Mitte, darunter Prozent, Name und Reset.
private struct UsageGauge: View {
    let entry: GaugeEntry

    var body: some View {
        let diameter: CGFloat = 104
        let lineWidth: CGFloat = 8
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(entry.color.opacity(0.14), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: min(max(entry.fraction, 0), 1))
                    .stroke(
                        LinearGradient(colors: [entry.color.mix(with: .white, by: 0.3), entry.color],
                                       startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: entry.color.opacity(0.35), radius: 6)
                    .animation(DeckMotion.value, value: entry.fraction)
                UsageLogo(sourceID: entry.sourceID, usageName: entry.title, size: diameter * 0.5)
                    .opacity(entry.local?.availability == .off ? 0.45 : 1)
            }
            .frame(width: diameter, height: diameter)
            .padding(.bottom, 4)

            Text(entry.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let local = entry.local {
                Text(entry.centerText)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(local.availability.color)
                VStack(spacing: 4) {
                    if let speed = local.speedText { Text(speed) }
                    Text(local.todayText)
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(WidgetPalette.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            } else if entry.windows.isEmpty {
                Text(entry.centerText)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
            } else {
                VStack(spacing: 4) {
                    ForEach(Array(entry.windows.enumerated()), id: \.offset) { _, window in
                        HStack(spacing: 4) {
                            Text(window.title).foregroundStyle(WidgetPalette.secondaryText)
                            Spacer(minLength: 0)
                            Text(window.remaining).bold().foregroundStyle(entry.color.mix(with: .white, by: 0.25))
                            Spacer(minLength: 0)
                            Text(window.countdown).foregroundStyle(.white)
                        }
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(window.description)
                    }
                }
                .frame(maxWidth: 154)
                .padding(.horizontal, 6)
                .help("Verbleibendes Kontingent · Zeit bis zum Reset")
            }
            if !entry.subtitle.isEmpty {
                Text(entry.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .lineLimit(1)
            }
        }
    }
}

extension LocalModelStatus.Availability {
    var color: Color {
        switch self {
        case .ready: WidgetPalette.green
        case .loading: WidgetPalette.cyan
        case .off: WidgetPalette.secondaryText
        }
    }
}

/// Logo eines KI-Anbieters: lokales Emblem, App-Symbol oder neutrales Zeichen.
struct UsageLogo: View {
    let sourceID: String
    let usageName: String
    let size: CGFloat

    var body: some View {
        Group {
            if let name = AgentAppIcon.emblemName(sourceID: sourceID, usageName: usageName),
               let emblem = AgentEmblem.image(named: name) {
                Image(nsImage: emblem).resizable().interpolation(.high).scaledToFit()
            } else if let icon = AgentAppIcon.image(sourceID: sourceID, usageName: usageName) {
                Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.6, weight: .semibold))
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Echte App-Logos der KI-Tools, aus den installierten Apps gelesen (nichts im Repository).
enum AgentAppIcon {
    @MainActor private static var cache: [String: NSImage?] = [:]

    /// Lokales Emblem je Quelle; Gemini-Modelle behalten das Gemini-App-Icon.
    nonisolated static func emblemName(sourceID: String, usageName: String) -> String? {
        switch sourceID {
        case "Claude": "claude"
        case "Codex": "codex"
        case "Copilot": "copilot"
        case "Antigravity": usageName.lowercased().contains("gemini") ? "gemini" : "antigravity"
        case "Bonsai": "bonsai"
        default: nil
        }
    }

    /// Reihenfolge der Kandidaten je Quelle bzw. Modellgruppe; erster installierter gewinnt.
    nonisolated static func candidates(sourceID: String, usageName: String) -> [String] {
        let name = usageName.lowercased()
        switch sourceID {
        case "Claude": return ["Claude"]
        case "Codex": return ["Codex", "ChatGPT"]
        case "Copilot": return ["GitHub Copilot"]
        case "Antigravity":
            if name.contains("gemini") { return ["Gemini", "Antigravity"] }
            return ["Antigravity", "Antigravity IDE"]
        default: return [sourceID]
        }
    }

    @MainActor static func image(sourceID: String, usageName: String) -> NSImage? {
        let key = "\(sourceID)|\(usageName)"
        if let cached = cache[key] { return cached }
        let roots = ["/Applications", NSHomeDirectory() + "/Applications", "/System/Applications"]
        var found: NSImage?
        outer: for app in candidates(sourceID: sourceID, usageName: usageName) {
            for root in roots {
                let path = "\(root)/\(app).app"
                if FileManager.default.fileExists(atPath: path) {
                    found = NSWorkspace.shared.icon(forFile: path)
                    break outer
                }
            }
        }
        cache[key] = found
        return found
    }
}


/// Ab wann Kontingentwerte als veraltet gelten.
nonisolated enum UsageFreshness {
    static let maxAge: TimeInterval = 3600

    /// Alter in Sekunden, wenn älter als `maxAge`, sonst nil.
    static func staleAge(updatedAt: Date?, now: Date) -> TimeInterval? {
        guard let updatedAt else { return nil }
        let age = now.timeIntervalSince(updatedAt)
        return age > maxAge ? age : nil
    }
}
