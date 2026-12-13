//
//  RobotPageView.swift
//  WingDeck
//
//  Roborock-Detailansicht: Zustand, Akku, Steuerung, Reinigungsplan, Verbrauchsteile und Verlauf.
//

import Foundation
import SwiftUI

struct RobotPageView: View {
    @Environment(RobotStore.self) private var store
    let orientation: Orientation

    /// Starten nur nach Rückfrage: Der Roboter ist laut und fährt los.
    @State private var confirmStart = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let snapshot = store.snapshot {
                        notices(snapshot, now: context.date)
                        if orientation == .portrait {
                            statusCard(snapshot)
                            consumablesCard(snapshot)
                        } else {
                            HStack(alignment: .top, spacing: 16) {
                                statusCard(snapshot)
                                consumablesCard(snapshot)
                            }
                        }
                        planCard(snapshot)
                        summaryRow(snapshot)
                        recordsCard(snapshot)
                    } else {
                        waiting
                    }
                }
            }
        }
        .overlay {
            if confirmStart, store.snapshot != nil {
                AlertConfirmOverlay(
                    title: "Reinigung starten?",
                    message: store.describePlan(),
                    symbol: "robotic.vacuum.fill",
                    symbolColor: WidgetPalette.green,
                    confirmTitle: "Starten",
                    confirmStyle: .accent(WidgetPalette.green),
                    onCancel: {
                        withAnimation(.easeOut(duration: 0.16)) { confirmStart = false }
                    },
                    onConfirm: {
                        withAnimation(.easeOut(duration: 0.16)) { confirmStart = false }
                        let currentPlan = store.plan
                        Task { await store.clean(currentPlan) }
                    }
                )
                .transition(.opacity)
            }
        }
    }

    // MARK: Zustand und Steuerung

    private func statusCard(_ snapshot: RobotSnapshot) -> some View {
        let status = snapshot.status
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "robotic.vacuum.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(status?.isBusy == true ? WidgetPalette.green : WidgetPalette.cyan)
                    .frame(width: 44, height: 44)
                    .background(WidgetPalette.cyan.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.name ?? "Roborock")
                        .font(.system(size: 17, weight: .semibold))
                    Text(RobotText.state(status?.state))
                        .font(.callout)
                        .foregroundStyle(status?.error != nil ? WidgetPalette.red : WidgetPalette.secondaryText)
                }
                Spacer(minLength: 8)
                if let battery = status?.battery {
                    BatteryBadge(level: battery, charging: status?.state == "charging")
                }
            }

            if let status, status.cleanAreaM2 != nil || status.cleanTime != nil {
                HStack(spacing: 16) {
                    Label(RobotText.area(status.cleanAreaM2 ?? 0), systemImage: "square.dashed")
                    Label(RobotText.duration(status.cleanTime ?? 0), systemImage: "clock")
                    if status.isDrying {
                        Label("Trocknet Mopp", systemImage: "wind").foregroundStyle(WidgetPalette.orange)
                    }
                }
                .font(.callout)
                .foregroundStyle(WidgetPalette.secondaryText)
                .monospacedDigit()
                Text(status.isBusy ? "Aktuelle Reinigung" : "Letzte Reinigung")
                    .font(.caption)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }

            HStack(spacing: 10) {
                CapsuleButton(
                    title: RobotCommand.start.title,
                    symbol: RobotCommand.start.symbol,
                    background: WidgetPalette.green,
                    foreground: .black,
                    isLoading: store.pending == .start,
                    isDisabled: store.pending != nil || status == nil
                ) {
                    withAnimation(.easeOut(duration: 0.16)) { confirmStart = true }
                }
                CapsuleButton(
                    title: RobotCommand.pause.title,
                    symbol: RobotCommand.pause.symbol,
                    background: Color.white.opacity(0.14),
                    foreground: .white,
                    isLoading: store.pending == .pause,
                    isDisabled: store.pending != nil || status == nil
                ) {
                    Task { await store.send(.pause) }
                }
                CapsuleButton(
                    title: RobotCommand.dock.title,
                    symbol: RobotCommand.dock.symbol,
                    background: Color.white.opacity(0.14),
                    foreground: .white,
                    isLoading: store.pending == .dock,
                    isDisabled: store.pending != nil || status == nil
                ) {
                    Task { await store.send(.dock) }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    // MARK: Reinigung zusammenstellen

    @ViewBuilder
    private func planCard(_ snapshot: RobotSnapshot) -> some View {
        if let options = snapshot.options {
            @Bindable var store = store
            let binding = $store.plan
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    WidgetLabel(title: "Reinigung zusammenstellen", symbol: "slider.horizontal.3", color: WidgetPalette.cyan)
                    Spacer()
                    Text(binding.wrappedValue.rooms.isEmpty ? "Ganze Wohnung" : "\(binding.wrappedValue.rooms.count) Räume")
                        .font(.callout)
                        .foregroundStyle(WidgetPalette.secondaryText)
                }

                let rooms = snapshot.rooms ?? []
                if !rooms.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 8)], spacing: 8) {
                        PlanChip(title: "Alle", selected: binding.wrappedValue.rooms.isEmpty) {
                            binding.wrappedValue.rooms = []
                        }
                        ForEach(rooms) { room in
                            PlanChip(title: room.name, selected: binding.wrappedValue.rooms.contains(room.id)) {
                                store.toggleRoom(room.id)
                            }
                        }
                    }
                }

                ChoiceRow(title: "Modus", options: options.modes, selection: binding.mode)
                if binding.wrappedValue.vacuums {
                    ChoiceRow(title: "Saugstärke", options: options.fan, selection: binding.fan)
                }
                if binding.wrappedValue.mops {
                    ChoiceRow(title: "Wasser", options: options.water, selection: binding.water)
                    ChoiceRow(title: "Wischroute", options: options.route, selection: binding.route)
                }
                if !binding.wrappedValue.rooms.isEmpty {
                    ChoiceRow(
                        title: "Durchgänge",
                        options: ["1", "2", "3"],
                        selection: Binding {
                            String(binding.wrappedValue.repeats)
                        } set: {
                            binding.wrappedValue.repeats = Int($0) ?? 1
                        },
                        label: { "\($0)×" }
                    )
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WidgetPalette.cardPlain, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
            )
        }
    }

    static func describe(_ plan: RobotCleanPlan, rooms: [RobotRoom]) -> String {
        RobotCleanPlan.describe(plan, rooms: rooms)
    }

    // MARK: Verbrauchsteile

    private func consumablesCard(_ snapshot: RobotSnapshot) -> some View {
        let parts = snapshot.consumables ?? []
        let due = parts.filter(\.isDue).count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                WidgetLabel(title: "Verbrauchsteile", symbol: "wrench.and.screwdriver.fill", color: due > 0 ? WidgetPalette.red : WidgetPalette.secondaryText)
                Spacer()
                if due > 0 {
                    Label("\(due) fällig", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.bold())
                        .foregroundStyle(WidgetPalette.red)
                }
            }
            if parts.isEmpty {
                Text("Noch keine Daten")
                    .font(.callout)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
            ForEach(parts) { part in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(part.title).lineLimit(1)
                        Spacer(minLength: 6)
                        Text(part.remainingText)
                            .foregroundStyle(part.isDue ? WidgetPalette.red : WidgetPalette.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .font(.callout)
                    GeometryReader { proxy in
                        let clamped = min(max(part.wear, 0), 1)
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.1))
                            Capsule()
                                .fill(part.isDue ? WidgetPalette.red : (part.wear > 0.8 ? WidgetPalette.orange : WidgetPalette.green))
                                .frame(width: proxy.size.width * CGFloat(clamped))
                        }
                    }
                    .frame(height: 6)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    // MARK: Gesamt und Verlauf

    private func summaryRow(_ snapshot: RobotSnapshot) -> some View {
        let summary = snapshot.summary
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: orientation == .portrait ? 2 : 4)
        return LazyVGrid(columns: columns, spacing: 12) {
            SummaryStatTile(title: "Reinigungen", value: summary?.count.map(String.init) ?? "–")
            SummaryStatTile(title: "Laufzeit", value: summary?.hours.map { "\(Int($0.rounded())) h" } ?? "–")
            SummaryStatTile(title: "Fläche gesamt", value: summary?.areaM2.map { RobotText.area($0) } ?? "–")
            SummaryStatTile(title: "Absaugungen", value: summary?.dustCollections.map(String.init) ?? "–")
        }
    }

    private func recordsCard(_ snapshot: RobotSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetLabel(title: "Letzte Reinigungen", symbol: "clock.arrow.circlepath")
            let records = snapshot.records ?? []
            if records.isEmpty {
                Text("Noch keine Daten")
                    .font(.callout)
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
            ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Image(systemName: record.complete && record.error == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .foregroundStyle(record.complete && record.error == 0 ? WidgetPalette.green : WidgetPalette.orange)
                        Text(record.beginDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(RobotText.area(record.areaM2))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .lineLimit(1)
                        Text(RobotText.duration(record.duration))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .frame(minWidth: 78, alignment: .trailing)
                            .lineLimit(1)
                    }
                    .font(.callout)
                    .monospacedDigit()
                    .padding(.vertical, 6)

                    if index < records.count - 1 {
                        Rectangle().fill(WidgetPalette.separator).frame(height: 0.5)
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WidgetPalette.cardPlain, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    // MARK: Hinweise

    @ViewBuilder
    private func notices(_ snapshot: RobotSnapshot, now: Date) -> some View {
        if let error = snapshot.status?.error {
            WidgetSectionNotice(symbol: "exclamationmark.triangle.fill", color: WidgetPalette.red, text: "Roboter meldet: \(error)")
        }
        if let error = snapshot.error {
            WidgetSectionNotice(symbol: "wifi.exclamationmark", color: WidgetPalette.orange, text: "Keine Verbindung zum Roboter (\(error)). Neuer Versuch läuft.")
        } else if RobotText.isStale(updatedAt: snapshot.updatedDate, now: now, interval: snapshot.interval) {
            WidgetSectionNotice(
                symbol: "clock.badge.exclamationmark",
                color: WidgetPalette.orange,
                text: "Daten veraltet (Stand \(snapshot.updatedDate.formatted(date: .omitted, time: .shortened))). Der Helfer startet neu."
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
                text: "Roborock nicht eingerichtet: Python-Umgebung in ~/.roborock-local, einmal „roborock login“ und das Skript aus scripts/install.sh werden gebraucht."
            )
        } else if let error = store.error {
            WidgetSectionNotice(symbol: "exclamationmark.triangle.fill", color: WidgetPalette.red, text: error)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Verbinde mit dem Roboter …").foregroundStyle(WidgetPalette.secondaryText)
            }
            .padding(.top, 40)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Bausteine

private struct BatteryBadge: View {
    let level: Int
    let charging: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: charging ? "battery.100percent.bolt" : symbol)
            Text("\(level) %").monospacedDigit()
        }
        .font(.system(size: 16, weight: .semibold, design: .rounded))
        .foregroundStyle(level < 20 ? WidgetPalette.red : .white)
    }

    private var symbol: String {
        switch level {
        case ..<13: "battery.0percent"
        case ..<38: "battery.25percent"
        case ..<63: "battery.50percent"
        case ..<88: "battery.75percent"
        default: "battery.100percent"
        }
    }
}

private struct SummaryStatTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(WidgetPalette.secondaryText)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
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

private struct PlanChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.callout.weight(selected ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .padding(.horizontal, 10)
                .background(
                    selected ? WidgetPalette.cyan.opacity(0.25) : Color.white.opacity(0.08),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
                .foregroundStyle(selected ? WidgetPalette.cyan : .white)
        }
        .buttonStyle(.plain)
    }
}

private struct ChoiceRow: View {
    let title: String
    let options: [String]
    @Binding var selection: String
    var label: (String) -> String = RobotText.option

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundStyle(WidgetPalette.secondaryText)
            HStack(spacing: 6) {
                ForEach(options, id: \.self) { option in
                    PlanChip(title: label(option), selected: selection == option) { selection = option }
                }
            }
        }
    }
}
