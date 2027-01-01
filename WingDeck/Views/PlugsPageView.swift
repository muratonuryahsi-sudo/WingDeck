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

/// Reiter der Strom-Detailansicht.
enum PlugTab: String, CaseIterable {
    case costs = "Kosten"
    case devices = "Geräte"
}

struct PlugsPageView: View {
    @Environment(PlugStore.self) private var store
    @Environment(ModalPresenter.self) private var modals
    let orientation: Orientation
    @Binding var tab: PlugTab

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { context in
            DetailScroll {
                VStack(alignment: .leading, spacing: 16) {
                    if let snapshot = store.snapshot {
                        tabBar
                        notices(snapshot, now: context.date)
                        switch tab {
                        case .costs: costs(snapshot, now: context.date)
                        case .devices: devices(snapshot)
                        }
                    } else {
                        waiting
                    }
                }
            }
        }
    }

    // MARK: Reiter

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(PlugTab.allCases, id: \.self) { item in
                Button {
                    withAnimation(DeckMotion.snappy) { tab = item }
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(tab == item ? .black : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(tab == item ? Color.white : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.white.opacity(0.09), in: Capsule())
    }

    @ViewBuilder
    private func costs(_ snapshot: PlugSnapshot, now: Date) -> some View {
        if let months = snapshot.months, !months.isEmpty {
            let costs = PlugMath.monthCosts(months, now: now)
            HStack(spacing: 12) {
                costTile("Dieser Monat", kwh: costs.current?.kwh, accent: .white)
                costTile("Letzter Monat", kwh: costs.previous?.kwh, accent: .white)
                costTile("Gesamt", kwh: costs.totalKwh, accent: WidgetPalette.green)
            }
            MonthHistoryCard(months: months, plugs: snapshot.plugs, names: store.names, price: store.pricePerKWh)
        } else {
            WidgetSectionNotice(symbol: "hourglass", color: WidgetPalette.orange,
                                text: "Noch keine Monatswerte. Der Helfer schreibt sie nach den ersten Messungen.")
        }
    }

    private func costTile(_ title: String, kwh: Double?, accent: Color) -> some View {
        SummaryTile(
            title: title,
            value: kwh.map { PlugMath.euro(PlugMath.cost(kwh: $0, price: store.pricePerKWh)) } ?? "–",
            detail: kwh.map(PlugMath.energy) ?? "Keine Messwerte",
            accent: accent
        )
    }

    @ViewBuilder
    private func devices(_ snapshot: PlugSnapshot) -> some View {
        summary(snapshot)
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: orientation == .portrait ? 280 : 340), spacing: 16, alignment: .top)],
            spacing: 16
        ) {
            ForEach(snapshot.plugs) { plug in
                PlugDetailCard(
                    plug: plug,
                    price: store.pricePerKWh,
                    isPending: store.pending.contains(plug.id),
                    onRename: {
                        withAnimation(DeckMotion.snappy) { modals.plugRename = plug }
                    },
                    onToggle: { on in
                        withAnimation(DeckMotion.snappy) {
                            modals.plugConfirmation = .init(plug: plug, on: on)
                        }
                    }
                )
            }
        }
    }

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
        if !store.isDemoMode,
           PlugMath.isStale(updatedAt: snapshot.updatedDate, now: now, interval: snapshot.interval) {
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
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
        .cardSurface(radius: 18)
    }
}

/// Alle gezählten Monate mit Gesamtsumme; Antippen zeigt die Aufteilung je Steckdose.
private struct MonthHistoryCard: View {
    let months: [PlugMonth]
    let plugs: [PlugReading]
    let names: [String: String]
    let price: Double
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Kosten nach Monat")
                .font(.system(size: 17, weight: .semibold))
                .padding(.bottom, 8)
            ForEach(months.reversed()) { month in
                monthRow(month)
                if expanded.contains(month.month) {
                    shares(month)
                }
                Rectangle().fill(WidgetPalette.separator).frame(height: 0.5)
            }
            total
            Text("Läuft WingDeck nicht, werden fehlende Stunden aus der Tuya-Cloud nachgeholt (falls eingerichtet, höchstens 7 Tage zurück). " +
                 "Alle Monate mit \(price.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(2...4)))) €/kWh gerechnet.")
                .font(.caption)
                .foregroundStyle(WidgetPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .monospacedDigit()
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 22)
    }

    private func monthRow(_ month: PlugMonth) -> some View {
        let isExpanded = expanded.contains(month.month)
        return Button {
            withAnimation(DeckMotion.snappy) {
                if isExpanded { expanded.remove(month.month) } else { expanded.insert(month.month) }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                VStack(alignment: .leading, spacing: 2) {
                    Text(PlugMath.monthLabel(month.month)).font(.system(size: 16, weight: .semibold))
                    Text(PlugMath.measuredLabel(month))
                        .font(.caption)
                        .foregroundStyle(WidgetPalette.secondaryText)
                }
                Spacer(minLength: 8)
                amounts(month.kwh, size: 18)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Zeigt die Aufteilung je Steckdose")
    }

    private func shares(_ month: PlugMonth) -> some View {
        VStack(spacing: 6) {
            ForEach(month.plugs) { share in
                HStack {
                    Text(plugs.first { $0.id == share.id }?.title ?? names[share.id] ?? "Entfernte Steckdose")
                        .lineLimit(1)
                        .foregroundStyle(WidgetPalette.secondaryText)
                    Spacer(minLength: 8)
                    amounts(share.kwh, size: 14)
                }
            }
        }
        .font(.callout)
        .padding(.leading, 22)
        .padding(.bottom, 12)
    }

    private var total: some View {
        HStack {
            Text("Gesamt").font(.system(size: 16, weight: .semibold))
            if let since = months.first?.since {
                Text("seit \(PlugMath.sinceDateLabel(since))")
                    .font(.caption)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
            Spacer(minLength: 8)
            amounts(months.reduce(0) { $0 + max(0, $1.kwh) }, size: 18)
        }
        .padding(.vertical, 12)
    }

    private func amounts(_ kwh: Double, size: CGFloat) -> some View {
        HStack(spacing: 12) {
            Text(PlugMath.energy(kwh))
                .font(.system(size: 14))
                .foregroundStyle(WidgetPalette.secondaryText)
            Text(PlugMath.euro(PlugMath.cost(kwh: kwh, price: price)))
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .frame(minWidth: 76, alignment: .trailing)
        }
        .lineLimit(1)
    }
}

private struct PlugDetailCard: View {
    let plug: PlugReading
    let price: Double
    let isPending: Bool
    let onRename: () -> Void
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
        .cardSurface(radius: 22)
        .opacity(plug.online ? 1 : 0.6)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: plug.kind.symbol)
                .font(.title2)
                .frame(width: 36)
                .foregroundStyle(isOn ? WidgetPalette.green : WidgetPalette.secondaryText)
            VStack(alignment: .leading, spacing: 2) {
                Button(action: onRename) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(plug.title)
                            .font(.system(size: 17, weight: .semibold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "pencil")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WidgetPalette.secondaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(plug.title) umbenennen")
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
            .buttonStyle(.pressable)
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
                Text(volts.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(0))) + " V")
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .monospacedDigit()
            }
            if let amps = plug.currentA {
                Text(amps.formatted(.number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(2))) + " A")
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
                    .frame(maxWidth: .infinity, alignment: .trailing)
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
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var history: some View {
        let days = Array(plug.days.suffix(30))
        VStack(alignment: .leading, spacing: 6) {
            Text("kWh pro Tag, letzte 30 Tage")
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
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .trailing) }
            .frame(height: 110)
            // Eigene Datumszeile: 30 schmale Balken lassen keinen Platz für lesbare Achsenmarken.
            HStack {
                Text(days.first.map { PlugMath.dayLabel($0.day) } ?? "")
                Spacer()
                Text(days.last.map { PlugMath.dayLabel($0.day) } ?? "")
            }
            .font(.caption)
            .foregroundStyle(WidgetPalette.secondaryText)
            .padding(.trailing, 26)
            if let since = plug.since {
                Text("Gezählt seit \(PlugMath.sinceLabel(since))")
                    .font(.caption2)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
        }
    }
}
