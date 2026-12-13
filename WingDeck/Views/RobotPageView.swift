//
//  RobotPageView.swift
//  WingDeck
//
//  Roborock-Seite: Zustand, Akku, Steuerung, Verbrauchsteile und letzte Reinigungen.
//

import SwiftUI

struct RobotPageView: View {
    @Environment(RobotStore.self) private var store
    let orientation: Orientation

    /// Starten nur nach Rückfrage: Der Roboter ist laut und fährt los.
    @State private var confirmStart = false
    /// Zusammengestellte Reinigung; beim ersten Laden aus den Einstellungen des Roboters übernommen.
    @State private var plan: RobotCleanPlan?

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
        .onChange(of: store.snapshot?.options, initial: true) {
            guard plan == nil, let snapshot = store.snapshot, snapshot.options != nil else { return }
            plan = RobotCleanPlan.from(snapshot.status, options: snapshot.options)
        }
        .overlay {
            if confirmStart, let plan, let snapshot = store.snapshot {
                StartConfirm(summary: Self.describe(plan, rooms: snapshot.rooms ?? [])) {
                    withAnimation(.easeOut(duration: 0.15)) { confirmStart = false }
                } onConfirm: {
                    withAnimation(.easeOut(duration: 0.15)) { confirmStart = false }
                    Task { await store.clean(plan) }
                }
                .transition(.opacity)
            }
        }
    }

    // MARK: Zustand und Steuerung

    private func statusCard(_ snapshot: RobotSnapshot) -> some View {
        let status = snapshot.status
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "robotic.vacuum.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(status?.isBusy == true ? .green : .secondary)
                    .frame(width: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.name ?? "Roborock").font(.title3.bold())
                    Text(RobotText.state(status?.state))
                        .font(.callout)
                        .foregroundStyle(status?.error != nil ? .red : .secondary)
                }
                Spacer()
                if let battery = status?.battery {
                    BatteryBadge(level: battery, charging: status?.state == "charging")
                }
            }

            if let status, status.cleanAreaM2 != nil || status.cleanTime != nil {
                HStack(spacing: 18) {
                    Label(RobotText.area(status.cleanAreaM2 ?? 0), systemImage: "square.dashed")
                    Label(RobotText.duration(status.cleanTime ?? 0), systemImage: "clock")
                    if status.isDrying {
                        Label("Trocknet Mopp", systemImage: "wind").foregroundStyle(.orange)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                Text(status.isBusy ? "Aktuelle Reinigung" : "Letzte Reinigung")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                controlButton(.start, tint: .green) { confirmStart = true }
                controlButton(.pause, tint: .orange) { Task { await store.send(.pause) } }
                controlButton(.dock, tint: .blue) { Task { await store.send(.dock) } }
            }
            .disabled(store.pending != nil || status == nil || plan == nil)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    private func controlButton(_ command: RobotCommand, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                if store.pending == command {
                    ProgressView().controlSize(.small).frame(height: 22)
                } else {
                    Image(systemName: command.symbol).font(.title2)
                }
                Text(command.title).font(.callout.bold())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(tint.opacity(0.22), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
    }

    // MARK: Reinigung zusammenstellen

    @ViewBuilder
    private func planCard(_ snapshot: RobotSnapshot) -> some View {
        if let options = snapshot.options, plan != nil {
            let binding = Binding { plan ?? RobotCleanPlan() } set: { plan = $0 }
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Reinigung").font(.headline)
                    Spacer()
                    Text(binding.wrappedValue.rooms.isEmpty ? "Ganze Wohnung" : "\(binding.wrappedValue.rooms.count) Räume")
                        .font(.callout).foregroundStyle(.secondary)
                }

                let rooms = snapshot.rooms ?? []
                if !rooms.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                        PlanChip(title: "Alle", selected: binding.wrappedValue.rooms.isEmpty) {
                            binding.wrappedValue.rooms = []
                        }
                        ForEach(rooms) { room in
                            PlanChip(title: room.name, selected: binding.wrappedValue.rooms.contains(room.id)) {
                                if binding.wrappedValue.rooms.contains(room.id) {
                                    binding.wrappedValue.rooms.remove(room.id)
                                } else {
                                    binding.wrappedValue.rooms.insert(room.id)
                                }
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
                    ChoiceRow(title: "Durchgänge", options: ["1", "2", "3"],
                              selection: Binding { String(binding.wrappedValue.repeats) } set: { binding.wrappedValue.repeats = Int($0) ?? 1 },
                              label: { "\($0)×" })
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
        }
    }

    /// "Salon, Mutfağı · Saugen & Wischen · Ausgewogen · Wasser Mittel"
    static func describe(_ plan: RobotCleanPlan, rooms: [RobotRoom]) -> String {
        let names = rooms.filter { plan.rooms.contains($0.id) }.map(\.name)
        var parts = [names.isEmpty ? "Ganze Wohnung" : names.joined(separator: ", ") + (plan.repeats > 1 ? " (\(plan.repeats)×)" : ""),
                     RobotText.option(plan.mode)]
        if plan.vacuums { parts.append("Saugen \(RobotText.option(plan.fan))") }
        if plan.mops { parts.append("Wasser \(RobotText.option(plan.water)), \(RobotText.option(plan.route))") }
        return parts.joined(separator: " · ")
    }

    // MARK: Verbrauchsteile

    private func consumablesCard(_ snapshot: RobotSnapshot) -> some View {
        let parts = snapshot.consumables ?? []
        let due = parts.filter(\.isDue).count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Verbrauchsteile").font(.headline)
                Spacer()
                if due > 0 {
                    Label("\(due) fällig", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.bold()).foregroundStyle(.red)
                }
            }
            if parts.isEmpty {
                Text("Noch keine Daten").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(parts) { part in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(part.title)
                        Spacer()
                        Text(part.remainingText)
                            .foregroundStyle(part.isDue ? .red : .secondary)
                            .monospacedDigit()
                    }
                    .font(.callout)
                    ProgressView(value: min(part.wear, 1))
                        .tint(part.isDue ? .red : (part.wear > 0.8 ? .orange : .green))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: Gesamt und Verlauf

    private func summaryRow(_ snapshot: RobotSnapshot) -> some View {
        let summary = snapshot.summary
        return HStack(spacing: 12) {
            Tile(title: "Reinigungen", value: summary?.count.map(String.init) ?? "–")
            Tile(title: "Laufzeit", value: summary?.hours.map { "\(Int($0.rounded())) h" } ?? "–")
            Tile(title: "Fläche gesamt", value: summary?.areaM2.map { RobotText.area($0) } ?? "–")
            Tile(title: "Absaugungen", value: summary?.dustCollections.map(String.init) ?? "–")
        }
    }

    private func recordsCard(_ snapshot: RobotSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Letzte Reinigungen").font(.headline)
            let records = snapshot.records ?? []
            if records.isEmpty {
                Text("Noch keine Daten").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(records) { record in
                HStack {
                    Image(systemName: record.complete && record.error == 0 ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(record.complete && record.error == 0 ? .green : .orange)
                    Text(record.beginDate.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    Spacer()
                    Text(RobotText.area(record.areaM2)).foregroundStyle(.secondary)
                    Text(RobotText.duration(record.duration)).foregroundStyle(.secondary).frame(width: 90, alignment: .trailing)
                }
                .font(.callout)
                .monospacedDigit()
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    // MARK: Hinweise

    @ViewBuilder
    private func notices(_ snapshot: RobotSnapshot, now: Date) -> some View {
        if let error = snapshot.status?.error {
            Notice(symbol: "exclamationmark.triangle.fill", color: .red, text: "Roboter meldet: \(error)")
        }
        if let error = snapshot.error {
            Notice(symbol: "wifi.exclamationmark", color: .orange, text: "Keine Verbindung zum Roboter (\(error)). Neuer Versuch läuft.")
        } else if RobotText.isStale(updatedAt: snapshot.updatedDate, now: now, interval: snapshot.interval) {
            Notice(symbol: "clock.badge.exclamationmark", color: .orange,
                   text: "Daten veraltet (Stand \(snapshot.updatedDate.formatted(date: .omitted, time: .shortened))). Der Helfer startet neu.")
        }
        if let error = store.error {
            Notice(symbol: "exclamationmark.triangle.fill", color: .red, text: error)
        }
    }

    @ViewBuilder
    private var waiting: some View {
        if !store.isConfigured {
            Notice(symbol: "wrench.and.screwdriver", color: .orange,
                   text: "Roborock nicht eingerichtet: Python-Umgebung in ~/.roborock-local, einmal „roborock login“ und das Skript aus scripts/install.sh werden gebraucht.")
        } else if let error = store.error {
            Notice(symbol: "exclamationmark.triangle.fill", color: .red, text: error)
        } else {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Verbinde mit dem Roboter …").foregroundStyle(.secondary)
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
        .font(.title3.bold())
        .foregroundStyle(level < 20 ? .red : .white)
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

private struct Tile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit()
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

private struct PlanChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.callout.weight(selected ? .bold : .regular))
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .padding(.horizontal, 8)
                .background(selected ? Color.green.opacity(0.3) : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(selected ? .green : .primary)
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
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                ForEach(options, id: \.self) { option in
                    PlanChip(title: label(option), selected: selection == option) { selection = option }
                }
            }
        }
    }
}

private struct StartConfirm: View {
    let summary: String
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.7)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)
            VStack(spacing: 18) {
                Image(systemName: "robotic.vacuum.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.green)
                Text("Reinigung starten?").font(.title2.bold())
                Text(summary)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button(action: onCancel) {
                        Text("Abbrechen").frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button(action: onConfirm) {
                        Text("Starten").bold().frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.green, in: RoundedRectangle(cornerRadius: 14))
                            .foregroundStyle(.black)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(26)
            .frame(maxWidth: 440)
            .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.1)))
            .padding(24)
        }
    }
}
