//
//  SystemPageView.swift
//  WingDeck
//
//  System-Detailansicht: alle Kennzahlen, sämtliche Laufwerke und ausführliche Prozessliste.
//

import Foundation
import SwiftUI

/// System-Detailansicht im neuen Widget-Stil (vollständig auf Deutsch).
struct SystemPageView: View {
    @Environment(SystemStatsProvider.self) private var stats
    let orientation: Orientation

    var body: some View {
        if let snapshot = stats.snapshot {
            DetailScroll {
                content(snapshot)
            }
        } else {
            VStack(spacing: 12) {
                ProgressView()
                Text("Systemwerte werden geladen …")
                    .font(.callout)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func content(_ snapshot: SystemSnapshot) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
            count: orientation == .portrait ? 2 : (snapshot.battery == nil ? 3 : 4)
        )

        VStack(alignment: .leading, spacing: 16) {
            LazyVGrid(columns: columns, spacing: 14) {
                StatTile(
                    title: "CPU",
                    systemImage: "cpu",
                    tint: WidgetPalette.blue,
                    value: snapshot.cpuUsage.map { Self.percent($0) } ?? "–",
                    detail: "Auslastung",
                    fraction: snapshot.cpuUsage
                )
                StatTile(
                    title: "Speicher",
                    systemImage: "memorychip",
                    tint: WidgetPalette.purple,
                    value: ByteFormat.memory(snapshot.memoryUsedBytes),
                    detail: "von \(ByteFormat.memory(snapshot.memoryTotalBytes))",
                    fraction: snapshot.memoryTotalBytes > 0
                        ? Double(snapshot.memoryUsedBytes) / Double(snapshot.memoryTotalBytes) : nil
                )
                if let battery = snapshot.battery {
                    StatTile(
                        title: "Akku",
                        systemImage: battery.isCharging ? "battery.100percent.bolt" : "battery.75percent",
                        tint: WidgetPalette.green,
                        value: Self.percent(battery.level),
                        detail: battery.isCharging ? "Lädt" : (battery.isOnPowerAdapter ? "Am Netzteil" : "Im Akkubetrieb"),
                        fraction: battery.level,
                        isLevel: true
                    )
                }
                StatTile(
                    title: "Laufzeit",
                    systemImage: "clock",
                    tint: WidgetPalette.orange,
                    value: UptimeFormat.string(seconds: snapshot.uptime),
                    detail: "Seit letztem Start",
                    fraction: nil
                )
            }

            NetworkCard(down: snapshot.networkDown, up: snapshot.networkUp, history: stats.downloadHistory)

            if orientation == .portrait {
                VolumesCard(volumes: snapshot.volumes)
                ProcessesCard(processes: snapshot.topProcesses)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    VolumesCard(volumes: snapshot.volumes)
                    ProcessesCard(processes: snapshot.topProcesses)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((value * 100).rounded())) %"
    }
}

// MARK: - Bausteine

private struct DetailCard<Content: View>: View {
    let title: String
    let systemImage: String
    var tint: Color = WidgetPalette.secondaryText
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetLabel(title: title, symbol: systemImage, color: tint)
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface(radius: 20)
    }
}

private struct StatTile: View {
    let title: String
    let systemImage: String
    let tint: Color
    let value: String
    let detail: String?
    let fraction: Double?
    /// Füllstand (Akku): niedrig ist kritisch, nicht hoch.
    var isLevel = false

    var body: some View {
        DetailCard(title: title, systemImage: systemImage, tint: tint) {
            Text(value)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(DeckMotion.value, value: value)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            if let fraction {
                if isLevel {
                    MeterBar(fraction: fraction, tint: fraction < 0.2 ? WidgetPalette.red : tint)
                } else {
                    UsageBar(fraction: fraction, tint: tint)
                }
            } else {
                Color.clear.frame(height: 8)
            }
        }
    }
}

private struct UsageBar: View {
    let fraction: Double
    var tint: Color = WidgetPalette.blue

    var body: some View {
        MeterBar(fraction: fraction,
                 tint: fraction > 0.9 ? WidgetPalette.red : fraction > 0.75 ? WidgetPalette.orange : tint)
    }
}

/// Volle Breite, damit der Verlauf lesbar wird.
private struct NetworkCard: View {
    let down: Double?
    let up: Double?
    let history: [Double]

    var body: some View {
        DetailCard(title: "Netzwerk", systemImage: "arrow.up.arrow.down", tint: WidgetPalette.cyan) {
            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("↓ " + (down.map { RateFormat.compact($0) } ?? "–"))
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                    Text("↑ " + (up.map { RateFormat.compact($0) } ?? "–"))
                        .font(.callout)
                        .foregroundStyle(WidgetPalette.secondaryText)
                }
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 180, alignment: .leading)
                AreaLineChart(values: history, color: WidgetPalette.cyan)
                    .frame(maxWidth: .infinity)
                    .frame(height: 84)
            }
        }
    }
}

private struct VolumesCard: View {
    let volumes: [VolumeStat]

    var body: some View {
        DetailCard(title: "Laufwerke", systemImage: "internaldrive", tint: WidgetPalette.orange) {
            if volumes.isEmpty {
                Text("Keine Laufwerke gefunden")
                    .font(.callout)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
            ForEach(volumes) { volume in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Image(systemName: volume.isInternal ? "internaldrive" : "externaldrive")
                            .foregroundStyle(WidgetPalette.orange)
                        Text(volume.name)
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text("\(ByteFormat.file(volume.availableBytes)) frei")
                            .font(.callout)
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    UsageBar(fraction: volume.usedFraction, tint: WidgetPalette.orange)
                }
            }
        }
    }
}

private struct ProcessesCard: View {
    let processes: [ProcessUsage]

    var body: some View {
        DetailCard(title: "Top-Prozesse", systemImage: "list.number", tint: WidgetPalette.blue) {
            if processes.isEmpty {
                Text("Keine Prozessdaten verfügbar")
                    .font(.callout)
                    .foregroundStyle(WidgetPalette.secondaryText)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(processes.enumerated()), id: \.offset) { index, process in
                        WidgetListRow(
                            title: process.name,
                            value: Self.percent(process.cpuPercent),
                            showDivider: index < processes.count - 1
                        )
                    }
                }
            }
        }
    }

    private static func percent(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(1))) + " %"
    }
}

/// Byte-Angaben für die Anzeige.
enum ByteFormat {
    static func memory(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .memory)
    }

    static func file(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file) + "/s"
    }
}
