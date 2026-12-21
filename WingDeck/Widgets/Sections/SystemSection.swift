//
//  SystemSection.swift
//  WingDeck
//
//  System-Abschnitt im Widget-Feed: Auslastung (4 Ringe), Netzwerk und Top-Prozesse.
//

import CoreGraphics
import Foundation
import SwiftUI

/// System-Abschnitt mit Medium-Widget „Auslastung“ und den Small-Widgets „Netzwerk“ und „Prozesse“.
struct SystemSection: View {
    @Environment(SystemStatsProvider.self) private var stats
    @Environment(\.widgetGrid) private var grid

    var onOpenDetail: () -> Void

    private static let germanLocale = Locale(identifier: "de_DE")

    var body: some View {
        if grid.orientation == .landscape {
            HStack(alignment: .top, spacing: grid.spacing) {
                loadCard
                networkCard
                processesCard
            }
        } else {
            VStack(alignment: .leading, spacing: grid.spacing) {
                loadCard
                HStack(alignment: .top, spacing: grid.spacing) {
                    networkCard
                    processesCard
                }
            }
        }
    }

    // MARK: - Auslastung (Medium)

    private var loadCard: some View {
        WidgetCard(size: .medium, style: .plain, onTap: onOpenDetail) {
            if let snapshot = stats.snapshot {
                loadContent(for: snapshot)
            } else {
                WidgetPlaceholder(
                    title: "Auslastung",
                    symbol: "cpu",
                    reason: "Systemwerte werden geladen …"
                )
            }
        }
    }

    private func loadContent(for snapshot: SystemSnapshot) -> some View {
        let diameter = ringDiameter
        let lineWidth: CGFloat = diameter >= 84 ? 9 : (diameter >= 66 ? 7 : 6)

        let cpuFraction = snapshot.cpuUsage ?? 0
        let cpuCenter = snapshot.cpuUsage.map { Self.percentDigits($0) } ?? "–"
        let cpuSubtitle = snapshot.uptime > 0
            ? UptimeFormat.string(seconds: snapshot.uptime)
            : "Aktiv"

        let memoryFraction: Double = snapshot.memoryTotalBytes > 0
            ? Double(snapshot.memoryUsedBytes) / Double(snapshot.memoryTotalBytes)
            : 0
        let memoryCenter = snapshot.memoryTotalBytes > 0
            ? Self.percentDigits(memoryFraction)
            : "–"
        let memorySubtitle = ByteFormat.memory(snapshot.memoryUsedBytes)

        let primaryVolume = snapshot.volumes.first(where: \.isInternal) ?? snapshot.volumes.first
        let ssdFraction = primaryVolume?.usedFraction ?? 0
        let ssdCenter = primaryVolume.map { Self.percentDigits($0.usedFraction) } ?? "–"
        let ssdSubtitle = primaryVolume.map { "\(ByteFormat.file($0.availableBytes)) frei" } ?? "–"

        return VStack(alignment: .leading, spacing: 0) {
            WidgetLabel(title: "Auslastung")

            Spacer(minLength: 8)

            HStack(alignment: .top, spacing: 8) {
                RingGauge(
                    fraction: cpuFraction,
                    color: WidgetPalette.blue,
                    centerText: cpuCenter,
                    title: "CPU",
                    subtitle: cpuSubtitle,
                    diameter: diameter,
                    lineWidth: lineWidth
                )

                RingGauge(
                    fraction: memoryFraction,
                    color: WidgetPalette.purple,
                    centerText: memoryCenter,
                    title: "Speicher",
                    subtitle: memorySubtitle,
                    diameter: diameter,
                    lineWidth: lineWidth
                )

                RingGauge(
                    fraction: ssdFraction,
                    color: WidgetPalette.orange,
                    centerText: ssdCenter,
                    title: "SSD",
                    subtitle: ssdSubtitle,
                    diameter: diameter,
                    lineWidth: lineWidth
                )

                batteryRing(snapshot.battery, diameter: diameter, lineWidth: lineWidth)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func batteryRing(
        _ battery: BatteryStat?,
        diameter: CGFloat,
        lineWidth: CGFloat
    ) -> some View {
        if let battery {
            let digits = Self.percentDigits(battery.level)
            return RingGauge(
                fraction: battery.level,
                color: WidgetPalette.green,
                centerText: battery.isCharging ? nil : digits,
                centerSymbol: battery.isCharging ? "bolt.fill" : nil,
                title: "Akku",
                subtitle: "\(digits) %",
                diameter: diameter,
                lineWidth: lineWidth
            )
        } else {
            return RingGauge(
                fraction: 0,
                color: WidgetPalette.green,
                centerText: "–",
                title: "Akku",
                subtitle: "–",
                diameter: diameter,
                lineWidth: lineWidth
            )
        }
    }

    private var ringDiameter: CGFloat {
        let mediumSize = grid.frame(for: .medium)
        let widthBased = (mediumSize.width - 64) / 4.8
        let heightBased = mediumSize.height - 116
        return min(96, max(52, min(widthBased, heightBased)))
    }

    // MARK: - Netzwerk (Small)

    private var networkCard: some View {
        WidgetCard(size: .small, style: .plain, onTap: onOpenDetail) {
            if let snapshot = stats.snapshot, let down = snapshot.networkDown {
                let parts = RateFormat.parts(down)
                VStack(alignment: .leading, spacing: 0) {
                    WidgetLabel(
                        title: "Netzwerk",
                        symbol: "arrow.up.arrow.down",
                        color: WidgetPalette.cyan
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        BigValue(value: parts.value, unit: parts.unit, size: 40)
                        Text("↑ \(RateFormat.compact(snapshot.networkUp ?? 0))")
                            .font(.system(size: 13))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.top, 8)

                    Spacer(minLength: 6)

                    AreaLineChart(values: stats.downloadHistory, color: WidgetPalette.cyan)
                        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                WidgetPlaceholder(
                    title: "Netzwerk",
                    symbol: "arrow.up.arrow.down",
                    reason: "Warte auf Messwert …"
                )
            }
        }
    }

    // MARK: - Prozesse (Small)

    private var processesCard: some View {
        WidgetCard(size: .small, style: .plain, onTap: onOpenDetail) {
            if let snapshot = stats.snapshot {
                let topProcesses = Array(snapshot.topProcesses.prefix(4))
                if topProcesses.isEmpty {
                    WidgetPlaceholder(
                        title: "Prozesse",
                        reason: "Keine aktiven Prozesse."
                    )
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        WidgetLabel(title: "Prozesse")

                        VStack(spacing: 0) {
                            ForEach(Array(topProcesses.enumerated()), id: \.offset) { index, process in
                                WidgetListRow(
                                    title: process.name,
                                    value: Self.formatProcessCPU(process.cpuPercent),
                                    showDivider: index < topProcesses.count - 1
                                )
                            }
                        }
                        .padding(.top, 6)

                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            } else {
                WidgetPlaceholder(
                    title: "Prozesse",
                    reason: "Warte auf Prozessliste …"
                )
            }
        }
    }

    // MARK: - Formatierung

    private static func percentDigits(_ fraction: Double) -> String {
        let clamped = min(max(fraction, 0), 1)
        return "\(Int((clamped * 100).rounded()))"
    }

    private static func formatProcessCPU(_ cpuPercent: Double) -> String {
        let clamped = max(0, cpuPercent)
        if clamped < 9.95 {
            let formatted = clamped.formatted(
                .number.locale(germanLocale).precision(.fractionLength(1))
            )
            return "\(formatted) %"
        }
        return "\(Int(clamped.rounded())) %"
    }
}
