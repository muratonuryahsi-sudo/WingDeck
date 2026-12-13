//
//  PlugsPageView.swift
//  WingDeck
//
//  Strom-Seite: Smart-Life-Steckdosen schalten (immer mit Sicherheitsabfrage),
//  Leistung, Verbrauch und Kosten je Steckdose.
//

import Charts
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
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: orientation == .portrait ? 300 : 340),
                                                     spacing: 16, alignment: .top)],
                                  spacing: 16) {
                            ForEach(snapshot.plugs) { plug in
                                PlugCard(plug: plug,
                                         price: store.pricePerKWh,
                                         isPending: store.pending.contains(plug.id)) { on in
                                    withAnimation(.easeOut(duration: 0.15)) {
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
                ConfirmOverlay(confirmation: confirmation) {
                    withAnimation(.easeOut(duration: 0.15)) { self.confirmation = nil }
                } onConfirm: {
                    let request = confirmation
                    withAnimation(.easeOut(duration: 0.15)) { self.confirmation = nil }
                    Task { await store.setPower(request.plug, on: request.on) }
                }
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
            SummaryTile(title: "Jetzt", value: PlugMath.watts(watts),
                        detail: "≈ \(PlugMath.euro(PlugMath.monthlyProjection(watts: watts, price: price))) / Monat")
            SummaryTile(title: "Heute", value: PlugMath.euro(PlugMath.cost(kwh: today, price: price)),
                        detail: PlugMath.energy(today))
            SummaryTile(title: "Dieser Monat", value: PlugMath.euro(PlugMath.cost(kwh: month, price: price)),
                        detail: PlugMath.energy(month))
        }
    }

    @ViewBuilder
    private func notices(_ snapshot: PlugSnapshot, now: Date) -> some View {
        if PlugMath.isStale(updatedAt: snapshot.updatedDate, now: now, interval: snapshot.interval) {
            Notice(symbol: "clock.badge.exclamationmark", color: .orange,
                   text: "Messwerte veraltet (Stand \(snapshot.updatedDate.formatted(date: .omitted, time: .shortened))). Der Helfer startet neu.")
        }
        if let error = store.error {
            Notice(symbol: "exclamationmark.triangle.fill", color: .red, text: error)
        }
    }

    @ViewBuilder
    private var waiting: some View {
        if !store.isConfigured {
            Notice(symbol: "wrench.and.screwdriver", color: .orange,
                   text: "Steckdosen-Helfer nicht eingerichtet: Python-Umgebung in ~/.tuya-local und das Skript aus scripts/install.sh werden gebraucht.")
        } else if let error = store.error {
            Notice(symbol: "exclamationmark.triangle.fill", color: .red, text: error)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Warte auf die ersten Messwerte …").foregroundStyle(.secondary)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(detail).font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct Notice: View {
    let symbol: String
    let color: Color
    let text: String

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct PlugCard: View {
    let plug: PlugReading
    let price: Double
    let isPending: Bool
    let onToggle: (Bool) -> Void

    private var isOn: Bool { plug.on == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            live
            Divider().overlay(Color.white.opacity(0.1))
            costs
            history
        }
        .padding(18)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
        .opacity(plug.online ? 1 : 0.6)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: plug.kind.symbol)
                .font(.title2)
                .frame(width: 36)
                .foregroundStyle(isOn ? .yellow : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(plug.title).font(.title3.bold()).lineLimit(2)
                Text(plug.online ? (isOn ? "Eingeschaltet" : "Ausgeschaltet") : "Nicht erreichbar")
                    .font(.caption)
                    .foregroundStyle(plug.online ? Color.secondary : Color.orange)
            }
            Spacer()
            Button {
                onToggle(!isOn)
            } label: {
                ZStack {
                    if isPending {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "power").font(.title2.bold())
                    }
                }
                .frame(width: 64, height: 64)
                .background(isOn ? Color.green.opacity(0.85) : Color.white.opacity(0.1), in: Circle())
                .foregroundStyle(isOn ? .black : .white)
            }
            .buttonStyle(.plain)
            .disabled(isPending || !plug.online || plug.on == nil)
            .accessibilityLabel(isOn ? "Ausschalten" : "Einschalten")
        }
    }

    private var live: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text(PlugMath.watts(isOn ? (plug.powerW ?? 0) : 0))
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .monospacedDigit()
            if let volts = plug.voltageV {
                Text(volts.formatted(.number.precision(.fractionLength(0))) + " V")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            if let amps = plug.currentA {
                Text(amps.formatted(.number.precision(.fractionLength(2))) + " A")
                    .foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }

    private var costs: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            row("Heute", kwh: plug.todayKwh)
            row("Gestern", kwh: plug.yesterdayKwh)
            row("Monat", kwh: plug.monthKwh)
            GridRow {
                Text("Hochrechnung").foregroundStyle(.secondary)
                Text("bei aktueller Leistung").font(.caption).foregroundStyle(.secondary)
                Text(PlugMath.euro(PlugMath.monthlyProjection(watts: isOn ? (plug.powerW ?? 0) : 0, price: price)) + " / Monat")
                    .gridColumnAlignment(.trailing)
            }
        }
        .font(.callout)
        .monospacedDigit()
    }

    private func row(_ title: String, kwh: Double) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(PlugMath.energy(kwh))
            Text(PlugMath.euro(PlugMath.cost(kwh: kwh, price: price)))
                .gridColumnAlignment(.trailing)
        }
    }

    @ViewBuilder
    private var history: some View {
        let days = Array(plug.days.suffix(30))
        VStack(alignment: .leading, spacing: 6) {
            Text("Letzte 30 Tage").font(.caption).foregroundStyle(.secondary)
            Chart(days) { day in
                BarMark(x: .value("Tag", PlugMath.dayLabel(day.day)),
                        y: .value("kWh", day.kwh))
                    .foregroundStyle(Color.yellow.gradient)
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
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// Eigene Sicherheitsabfrage statt Alert: Das Deck ist ein nicht aktivierendes Panel und wird
/// auf dem iPad per Touch bedient.
private struct ConfirmOverlay: View {
    let confirmation: PlugsPageView.Confirmation
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var name: String { confirmation.plug.title }
    private var kind: PlugKind { confirmation.plug.kind }
    private var isSevere: Bool { !confirmation.on && kind != .normal }

    var body: some View {
        ZStack {
            Color.black.opacity(0.7)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)
            VStack(spacing: 18) {
                Image(systemName: isSevere ? "exclamationmark.triangle.fill" : "power")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(isSevere ? .red : (confirmation.on ? .green : .orange))
                Text("„\(name)“ \(confirmation.on ? "einschalten" : "ausschalten")?")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(confirmation.on ? "Die Steckdose bekommt wieder Strom." : kind.offWarning)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(isSevere ? .white : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !confirmation.on, !confirmation.plug.devices.isEmpty {
                    Text("Betroffen: " + confirmation.plug.devices.joined(separator: ", "))
                        .font(.callout.bold())
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("Abbrechen").frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button(action: onConfirm) {
                        Text(confirmation.on ? "Einschalten" : "Ausschalten").bold()
                            .frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(confirmation.on ? Color.green : Color.red, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(confirmation.on ? .black : .white)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(26)
            .frame(maxWidth: 440)
            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(isSevere ? Color.red.opacity(0.6) : Color.white.opacity(0.1)))
            .padding(24)
        }
    }
}
