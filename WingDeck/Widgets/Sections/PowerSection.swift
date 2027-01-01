//
//  PowerSection.swift
//  WingDeck
//
//  Strom-Abschnitt im Widget-Feed: aktuelle Leistung, 7-Tage-Verlauf und Geräteliste.
//

import CoreGraphics
import Foundation
import SwiftUI

/// Strom-Abschnitt mit drei Widgets („Jetzt“, „Stromkosten pro Tag“, „Geräte“).
struct PowerSection: View {
    var onOpenDetail: (PlugTab) -> Void

    @Environment(PlugStore.self) private var store
    @Environment(\.widgetGrid) private var grid

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            VStack(alignment: .leading, spacing: 12) {
                notices(now: context.date)
                cards(now: context.date)
            }
        }
    }

    // MARK: - Hinweise

    @ViewBuilder
    private func notices(now: Date) -> some View {
        if !store.isDemoMode,
           let snapshot = store.snapshot,
           PlugMath.isStale(updatedAt: snapshot.updatedDate, now: now, interval: snapshot.interval) {
            WidgetSectionNotice(
                symbol: "clock.badge.exclamationmark",
                color: WidgetPalette.orange,
                text: "Messwerte veraltet (Stand \(snapshot.updatedDate.formatted(date: .omitted, time: .shortened))). Der Helfer startet neu."
            )
        }
        if let error = store.error {
            WidgetSectionNotice(
                symbol: "exclamationmark.triangle.fill",
                color: WidgetPalette.red,
                text: error
            )
        }
    }

    // MARK: - Raster

    @ViewBuilder
    private func cards(now: Date) -> some View {
        VStack(alignment: .leading, spacing: grid.spacing) {
            mainCards(now: now)
            if let months = store.snapshot?.months, !months.isEmpty {
                MonthCostsCard(costs: PlugMath.monthCosts(months, now: now), price: store.pricePerKWh) { onOpenDetail(.costs) }
            }
            if let snapshot = store.snapshot, !snapshot.plugs.isEmpty {
                PlugUsageCard(plugs: snapshot.plugs, pricePerKWh: store.pricePerKWh, profiles: store.profiles) { onOpenDetail(.devices) }
            }
        }
    }

    @ViewBuilder
    private func mainCards(now: Date) -> some View {
        if grid.orientation == .landscape {
            HStack(alignment: .top, spacing: grid.spacing) {
                nowCard
                weekCard(now: now)
                devicesCard
            }
        } else {
            VStack(alignment: .leading, spacing: grid.spacing) {
                HStack(alignment: .top, spacing: grid.spacing) {
                    nowCard
                    devicesCard
                }
                weekCard(now: now)
            }
        }
    }

    // MARK: - Widgets

    private var nowCard: some View {
        WidgetCard(
            size: .small,
            style: store.snapshot != nil ? .tinted(WidgetPalette.green) : .plain,
            onTap: { onOpenDetail(.devices) }
        ) {
            if let snapshot = store.snapshot {
                let watts = snapshot.plugs.reduce(0.0) { $0 + (($1.on == true ? $1.powerW : 0) ?? 0) }
                let todayKwh = snapshot.plugs.reduce(0.0) { $0 + $1.todayKwh }
                let todayCost = PlugMath.cost(kwh: todayKwh, price: store.pricePerKWh)
                let monthlyCost = PlugMath.monthlyProjection(watts: watts, price: store.pricePerKWh)

                VStack(alignment: .leading, spacing: 0) {
                    WidgetLabel(title: "Jetzt", symbol: "bolt.fill", color: .white)
                    BigValue(
                        value: "\(Int(watts.rounded()))",
                        unit: "W",
                        size: 48,
                        unitColor: .white.opacity(0.75)
                    )
                    .padding(.top, 10)
                    Spacer(minLength: 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Heute \(PlugMath.euro(todayCost))")
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("Monat ≈ \(PlugMath.wholeEuro(monthlyCost))")
                            .font(.system(size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            } else {
                WidgetPlaceholder(title: "Jetzt", symbol: "bolt.fill", reason: missingReason)
            }
        }
    }

    private func weekCard(now: Date) -> some View {
        WidgetCard(size: .medium, style: .plain, onTap: { onOpenDetail(.costs) }) {
            if let snapshot = store.snapshot {
                let days = PlugMath.lastSevenDaysCosts(
                    plugs: snapshot.plugs,
                    price: store.pricePerKWh,
                    now: now
                )
                let avg = PlugMath.averageDailyCost(days)

                VStack(alignment: .leading, spacing: 8) {
                    WidgetLabel(
                        title: "Stromkosten pro Tag",
                        trailing: avg > 0 ? "7 Tage · Ø \(PlugMath.euro(avg))" : "7 Tage"
                    )
                    WidgetBarChart(
                        items: days.map {
                            WidgetBarItem(
                                id: $0.id,
                                label: $0.isToday ? "Heute" : $0.weekday,
                                value: $0.cost,
                                valueLabel: $0.cost > 0 ? PlugMath.euro($0.cost) : "–",
                                isDimmed: $0.isToday
                            )
                        },
                        color: WidgetPalette.green
                    )
                }
            } else {
                WidgetPlaceholder(title: "Stromkosten pro Tag", reason: missingReason)
            }
        }
    }

    private var devicesCard: some View {
        WidgetCard(size: .small, style: .plain, padding: 12, onTap: { onOpenDetail(.devices) }) {
            if let snapshot = store.snapshot, !snapshot.plugs.isEmpty {
                let hasOverflow = snapshot.plugs.count > 4
                let visible = Array(snapshot.plugs.prefix(hasOverflow ? 3 : 4))
                // Bis zwei Geräte untereinander, sonst 2 × 2.
                let perRow = visible.count > 2 ? 2 : 1

                VStack(spacing: 8) {
                    ForEach(Array(stride(from: 0, to: visible.count, by: perRow)), id: \.self) { start in
                        HStack(spacing: 8) {
                            ForEach(visible[start..<min(start + perRow, visible.count)]) { PlugTile(plug: $0) }
                            if hasOverflow, start + perRow > visible.count {
                                Text("+ \(snapshot.plugs.count - visible.count) weitere")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(WidgetPalette.secondaryText)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
            } else {
                WidgetPlaceholder(title: "Geräte", reason: missingReason)
            }
        }
    }

    // MARK: - Hilfsfunktionen

    private var missingReason: String {
        !store.isConfigured ? "Helfer nicht eingerichtet" : (store.error ?? "Warte auf Messwerte …")
    }
}

/// Kachel eines Geräts wie in Apple Home: Symbol, aktuelle Leistung und Name, leuchtet bei Verbrauch.
private struct PlugTile: View {
    let plug: PlugReading

    private var watts: Int { Int((plug.powerW ?? 0).rounded()) }
    private var isDrawing: Bool { plug.online && plug.on != false && watts > 0 }

    private var status: String {
        if !plug.online { return "Offline" }
        return plug.on == false ? "Aus" : "\(watts) W"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: plug.kind.symbol)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(isDrawing ? WidgetPalette.green : WidgetPalette.secondaryText)
                Spacer(minLength: 2)
                Text(status)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(plug.online ? (isDrawing ? .white : WidgetPalette.secondaryText) : WidgetPalette.orange)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            Text(plug.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isDrawing ? .white : .white.opacity(0.7))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isDrawing ? WidgetPalette.green.opacity(0.16) : .white.opacity(0.06), in: shape)
        .overlay(shape.strokeBorder(isDrawing ? WidgetPalette.green.opacity(0.35) : .white.opacity(0.06), lineWidth: 0.75))
        .accessibilityElement(children: .combine)
    }
}


// MARK: - Kosten nach Monat

/// Breite Karte: was der Strom diesen Monat, letzten Monat und insgesamt gekostet hat.
private struct MonthCostsCard: View {
    @Environment(\.widgetGrid) private var grid
    let costs: PlugMath.MonthCosts
    let price: Double
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 12) {
                WidgetLabel(title: "Stromkosten", symbol: "eurosign.circle.fill", color: WidgetPalette.green)
                HStack(alignment: .top, spacing: 16) {
                    column("Dieser Monat", kwh: costs.current?.kwh,
                           detail: PlugMath.monthLabel(costs.currentKey))
                    column("Letzter Monat", kwh: costs.previous?.kwh,
                           detail: costs.previous.map(PlugMath.measuredLabel) ?? PlugMath.monthLabel(costs.previousKey))
                    column("Gesamt", kwh: costs.totalKwh,
                           detail: costs.since.map { "seit \(PlugMath.sinceDateLabel($0))" } ?? "")
                }
            }
            .padding(16)
            .frame(width: grid.contentWidth, alignment: .leading)
            .cardSurface(radius: grid.cornerRadius)
        }
        .buttonStyle(.pressable)
    }

    private func column(_ title: String, kwh: Double?, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WidgetPalette.secondaryText)
            Text(kwh.map { PlugMath.euro(PlugMath.cost(kwh: $0, price: price)) } ?? "–")
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
            Text(kwh.map(PlugMath.energy) ?? "Keine Messwerte")
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.85))
            Text(detail)
                .font(.system(size: 12))
                .foregroundStyle(WidgetPalette.secondaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Verbrauch je Steckdose

/// Zeile der Verbrauchsübersicht: rein berechnet, damit testbar.
nonisolated struct PlugUsageRow: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let liveText: String
    let todayKwh: Double
    let todayCost: Double
    let monthKwh: Double
    let monthCost: Double
    /// Anteil an der aktuellen Gesamtleistung, 0…1 (reagiert sofort, anders als kWh-Zähler).
    let share: Double
    /// Stufe aus dem Lastprofil, z. B. „Desktop“ oder „Spielen“.
    let loadLabel: String?
    /// Kosten pro Stunde bei aktueller Leistung.
    let hourlyCost: Double

    /// Sortiert nach Monatsverbrauch absteigend.
    static func rows(
        for plugs: [PlugReading],
        price: Double,
        profiles: [String: PlugLoadProfile] = [:]
    ) -> [PlugUsageRow] {
        func liveWatts(_ plug: PlugReading) -> Double {
            plug.online && plug.on != false ? max(0, plug.powerW ?? 0) : 0
        }
        let totalWatts = plugs.reduce(0.0) { $0 + liveWatts($1) }
        return plugs.map { plug in
            let watts = liveWatts(plug)
            let live: String = if !plug.online {
                "Offline"
            } else if plug.on == false {
                "Aus"
            } else {
                "\(Int((plug.powerW ?? 0).rounded())) W"
            }
            return PlugUsageRow(
                id: plug.id,
                title: plug.title,
                liveText: live,
                todayKwh: max(0, plug.todayKwh),
                todayCost: PlugMath.cost(kwh: plug.todayKwh, price: price),
                monthKwh: max(0, plug.monthKwh),
                monthCost: PlugMath.cost(kwh: plug.monthKwh, price: price),
                share: totalWatts > 0 ? watts / totalWatts : 0,
                loadLabel: plug.online && plug.on != false ? profiles[plug.name]?.label(forWatts: watts) : nil,
                hourlyCost: PlugMath.cost(kwh: watts / 1000, price: price)
            )
        }
        .sorted { $0.monthKwh > $1.monthKwh }
    }
}

/// Breite Karte: was jede Steckdose heute und diesen Monat verbraucht und kostet.
private struct PlugUsageCard: View {
    @Environment(\.widgetGrid) private var grid
    let plugs: [PlugReading]
    let pricePerKWh: Double
    let profiles: [String: PlugLoadProfile]
    let onTap: () -> Void

    var body: some View {
        let rows = PlugUsageRow.rows(for: plugs, price: pricePerKWh, profiles: profiles)
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    WidgetLabel(title: "Verbrauch je Steckdose", symbol: "powerplug.fill", color: WidgetPalette.green)
                    Spacer()
                    Text("Balken: Anteil jetzt · Heute · Monat")
                        .font(.system(size: 13))
                        .foregroundStyle(WidgetPalette.secondaryText)
                }
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.title)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(row.hourlyCost > 0
                                 ? "\(row.liveText) · \(Int((row.hourlyCost * 100).rounded())) ct/h"
                                 : row.liveText)
                                .font(.system(size: 13))
                                .monospacedDigit()
                                .foregroundStyle(WidgetPalette.secondaryText)
                            if let label = row.loadLabel {
                                Text(label)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(WidgetPalette.green.opacity(0.35), in: Capsule())
                            }
                            Spacer(minLength: 8)
                            Text("\(PlugMath.energy(row.todayKwh)) · \(PlugMath.euro(row.todayCost))")
                                .font(.system(size: 14))
                                .monospacedDigit()
                                .foregroundStyle(WidgetPalette.secondaryText)
                                .lineLimit(1)
                            Text("\(PlugMath.energy(row.monthKwh)) · \(PlugMath.euro(row.monthCost))")
                                .font(.system(size: 15, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .frame(minWidth: 150, alignment: .trailing)
                        }
                        MeterBar(fraction: row.share, tint: WidgetPalette.green)
                    }
                }
            }
            .padding(16)
            .frame(width: grid.contentWidth, alignment: .leading)
            .cardSurface(radius: grid.cornerRadius)
        }
        .buttonStyle(.pressable)
    }
}
