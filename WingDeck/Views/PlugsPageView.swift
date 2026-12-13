//
//  PlugsPageView.swift
//  WingDeck
//
//  Strom-Detailansicht: Smart-Life-Steckdosen schalten (immer mit Sicherheitsabfrage),
//  Leistung, Verbrauch, Kosten und 30-Tage-Diagramm je Steckdose.
//

import Charts
import Foundation
import SwiftUI

struct PlugsPageView: View {
    @Environment(PlugStore.self) private var store
    let orientation: Orientation

    /// Offene Sicherheitsabfrage: welche Steckdose in welchen Zustand.
    @State private var confirmation: Confirmation?

    struct Confirmation: Equatable {
        let plug: PlugReading
        let on: Bool
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let snapshot = store.snapshot {
                        summary(snapshot)
                        notices(snapshot, now: context.date)
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: orientation == .portrait ? 280 : 340),
                                               spacing: 16, alignment: .top)],
                            spacing: 16
                        ) {
                            ForEach(snapshot.plugs) { plug in
                                PlugDetailCard(
                                    plug: plug,
                                    price: store.pricePerKWh,
                                    isPending: store.pending.contains(plug.id)
                                ) { on in
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        confirmation = Confirmation(plug: plug, on: on)
                                    }
                                }
                            }
                        }
                    } else {
                        waiting
                    }
                }
            }
        }
        .overlay {
            if let confirmation {
                let kind = confirmation.plug.kind
                let isSevere = !confirmation.on && kind != .normal
                let affected = !confirmation.on && !confirmation.plug.devices.isEmpty
                    ? "Betroffen: " + confirmation.plug.devices.joined(separator: ", ")
                    : nil
                AlertConfirmOverlay(
                    title: "„\(confirmation.plug.title)“ \(confirmation.on ? "einschalten" : "ausschalten")?",
                    message: confirmation.on ? "Die Steckdose bekommt wieder Strom." : kind.offWarning,
                    detail: affected,
                    symbol: isSevere ? "exclamationmark.triangle.fill" : "power",
                    symbolColor: isSevere ? WidgetPalette.red : (confirmation.on ? WidgetPalette.green : WidgetPalette.orange),
                    confirmTitle: confirmation.on ? "Einschalten" : "Ausschalten",
                    confirmStyle: confirmation.on ? .accent(WidgetPalette.green) : .destructive,
                    onCancel: {
                        withAnimation(.easeOut(duration: 0.16)) { self.confirmation = nil }
                    },
                    onConfirm: {
                        let request = confirmation
                        withAnimation(.easeOut(duration: 0.16)) { self.confirmation = nil }
                        Task { await store.setPower(request.plug, on: request.on) }
                    }
                )
                .transition(.opacity)
            }
        }
    }

    // MARK: Kopf

    private func summary(_ snapshot: PlugSnapshot) -> some View {
        let price = store.pricePerKWh
        let watts = snapshot.plugs.reduce(0) { $0 + (($1.on == true ? $1.powerW : 0) ?? 0) }
        let today = snapshot.plugs.reduce(0) { $0 + $1.todayKwh }
        let month = snapshot.plugs.reduce(0) { $0 + $1.monthKwh }
        return HStack(spacing: 12) {
            SummaryTile(
                title: "Jetzt",
                value: PlugMath.watts(watts),
                detail: "≈ \(PlugMath.euro(PlugMath.monthlyProjection(watts: watts, price: price))) / Monat",
                accent: WidgetPalette.green
            )
            SummaryTile(
                title: "Heute",
                value: PlugMath.euro(PlugMath.cost(kwh: today, price: price)),
                detail: PlugMath.energy(today),
                accent: .white
            )
            SummaryTile(
                title: "Dieser Monat",
                value: PlugMath.euro(PlugMath.cost(kwh: month, price: price)),
                detail: PlugMath.energy(month),
                accent: .white
            )
        }
    }

    @ViewBuilder
    private func notices(_ snapshot: PlugSnapshot, now: Date) -> some View {
        if PlugMath.isStale(updatedAt: snapshot.updatedDate, now: now, interval: snapshot.interval) {
            WidgetSectionNotice(
                symbol: "clock.badge.exclamationmark",
                color: WidgetPalette.orange,
                text: "Messwerte veraltet (Stand \(snapshot.updatedDate.formatted(date: .omitted, time: .shortened))). Der Helfer startet neu."
            )
        }
        if let error = store.error {
            WidgetSectionNotice(symbol: "exclamationmark.triangle.fill", color: WidgetPalette.red, text: error)
        }
    }

    @ViewBuilder
    private var waiting: some View {
        if !store.isConfigured {
            WidgetSectionNotice(
                symbol: "wrench.and.screwdriver",
                color: WidgetPalette.orange,
                text: "Steckdosen-Helfer nicht eingerichtet: Python-Umgebung in ~/.tuya-local und das Skript aus scripts/install.sh werden gebraucht."
            )
        } else if let error = store.error {
            WidgetSectionNotice(symbol: "exclamationmark.triangle.fill", color: WidgetPalette.red, text: error)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Warte auf die ersten Messwerte …").foregroundStyle(WidgetPalette.secondaryText)
            }
            .padding(.top, 40)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Bausteine

private struct SummaryTile: View {
    let title: String
    let value: String
    let detail: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(WidgetPalette.secondaryText)
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .foregroundStyle(accent)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.caption)
                .foregroundStyle(WidgetPalette.secondaryText)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(WidgetPalette.cardPlain, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }
}

private struct PlugDetailCard: View {
    let plug: PlugReading
    let price: Double
    let isPending: Bool
    let onToggle: (Bool) -> Void

    private var isOn: Bool { plug.on == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            live
            Rectangle().fill(WidgetPalette.separator).frame(height: 0.5)
            costs
            history
        }
        .padding(18)
        .background(WidgetPalette.cardPlain, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
        .opacity(plug.online ? 1 : 0.6)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: plug.kind.symbol)
                .font(.title2)
                .frame(width: 36)
                .foregroundStyle(isOn ? WidgetPalette.green : WidgetPalette.secondaryText)
            VStack(alignment: .leading, spacing: 2) {
                Text(plug.title)
                    .font(.system(size: 17, weight: .semibold))
                    .lineLimit(2)
                Text(plug.online ? (isOn ? "Eingeschaltet" : "Ausgeschaltet") : "Nicht erreichbar")
                    .font(.caption)
                    .foregroundStyle(plug.online ? WidgetPalette.secondaryText : WidgetPalette.orange)
            }
            Spacer(minLength: 8)
            Button {
                onToggle(!isOn)
            } label: {
                ZStack {
                    if isPending {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "power").font(.system(size: 20, weight: .bold))
                    }
                }
                .frame(width: 56, height: 56)
                .background(isOn ? WidgetPalette.green : Color.white.opacity(0.12), in: Circle())
                .foregroundStyle(isOn ? .black : .white)
            }
            .buttonStyle(.plain)
            .disabled(isPending || !plug.online || plug.on == nil)
            .accessibilityLabel(isOn ? "Ausschalten" : "Einschalten")
        }
    }

    private var live: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(PlugMath.watts(isOn ? (plug.powerW ?? 0) : 0))
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .monospacedDigit()
            if let volts = plug.voltageV {
                Text(volts.formatted(.number.precision(.fractionLength(0))) + " V")
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .monospacedDigit()
            }
            if let amps = plug.currentA {
                Text(amps.formatted(.number.precision(.fractionLength(2))) + " A")
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .monospacedDigit()
            }
        }
    }

    private var costs: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            row("Heute", kwh: plug.todayKwh)
            row("Gestern", kwh: plug.yesterdayKwh)
            row("Monat", kwh: plug.monthKwh)
            GridRow {
                Text("Hochrechnung").foregroundStyle(WidgetPalette.secondaryText)
                Text("bei aktueller Leistung").font(.caption).foregroundStyle(WidgetPalette.secondaryText)
                Text(PlugMath.euro(PlugMath.monthlyProjection(watts: isOn ? (plug.powerW ?? 0) : 0, price: price)) + " / Monat")
                    .gridColumnAlignment(.trailing)
            }
        }
        .font(.callout)
        .monospacedDigit()
    }

    private func row(_ title: String, kwh: Double) -> some View {
        GridRow {
            Text(title).foregroundStyle(WidgetPalette.secondaryText)
            Text(PlugMath.energy(kwh))
            Text(PlugMath.euro(PlugMath.cost(kwh: kwh, price: price)))
                .gridColumnAlignment(.trailing)
        }
    }

    @ViewBuilder
    private var history: some View {
        let days = Array(plug.days.suffix(30))
        VStack(alignment: .leading, spacing: 6) {
            Text("Letzte 30 Tage")
                .font(.caption)
                .foregroundStyle(WidgetPalette.secondaryText)
            Chart(days) { day in
                BarMark(
                    x: .value("Tag", PlugMath.dayLabel(day.day)),
                    y: .value("kWh", day.kwh)
                )
                .foregroundStyle(WidgetPalette.green.gradient)
                .cornerRadius(4)
            }
            .chartXAxis {
                AxisMarks(values: days.enumerated().compactMap { index, day in
                    index % 7 == (days.count - 1) % 7 ? PlugMath.dayLabel(day.day) : nil
                })
            }
            .chartYAxis { AxisMarks(position: .trailing) }
            .frame(height: 110)
            if let since = plug.since {
                Text("Gezählt seit \(PlugMath.sinceLabel(since)), nur solange WingDeck läuft")
                    .font(.caption2)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
        }
    }
}
