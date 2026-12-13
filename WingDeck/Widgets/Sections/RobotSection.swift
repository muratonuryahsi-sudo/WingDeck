//
//  RobotSection.swift
//  WingDeck
//
//  Roborock-Abschnitt im Widget-Feed: Status mit Steuerung, Wartung und Raum-Auswahl.
//

import CoreGraphics
import Foundation
import SwiftUI

/// Roborock-Abschnitt mit Status-Karte, Wartungsübersicht und Raum-Chips.
struct RobotSection: View {
    var onOpenDetail: () -> Void
    var onRequestStart: () -> Void

    @Environment(RobotStore.self) private var store
    @Environment(\.widgetGrid) private var grid

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            VStack(alignment: .leading, spacing: 12) {
                notices(now: context.date)
                cardsGrid
            }
        }
    }

    // MARK: - Hinweise

    @ViewBuilder
    private func notices(now: Date) -> some View {
        if let snapshot = store.snapshot {
            if let error = snapshot.status?.error {
                WidgetSectionNotice(
                    symbol: "exclamationmark.triangle.fill",
                    color: WidgetPalette.red,
                    text: "Roboter meldet: \(error)"
                )
            }
            if let error = snapshot.error {
                WidgetSectionNotice(
                    symbol: "wifi.exclamationmark",
                    color: WidgetPalette.orange,
                    text: "Keine Verbindung zum Roboter (\(error)). Neuer Versuch läuft."
                )
            } else if !store.isDemoMode,
                      RobotText.isStale(updatedAt: snapshot.updatedDate, now: now, interval: snapshot.interval) {
                WidgetSectionNotice(
                    symbol: "clock.badge.exclamationmark",
                    color: WidgetPalette.orange,
                    text: "Daten veraltet (Stand \(snapshot.updatedDate.formatted(date: .omitted, time: .shortened))). Der Helfer startet neu."
                )
            }
        }
        if let error = store.error {
            WidgetSectionNotice(
                symbol: "exclamationmark.triangle.fill",
                color: WidgetPalette.red,
                text: error
            )
        }
    }

    private var missingReason: String {
        if !store.isConfigured {
            return "Roborock nicht eingerichtet."
        }
        if store.snapshot == nil {
            return "Verbinde mit dem Roboter …"
        }
        return "Noch keine Daten verfügbar."
    }

    // MARK: - Raster

    @ViewBuilder
    private var cardsGrid: some View {
        if grid.orientation == .landscape {
            HStack(alignment: .top, spacing: grid.spacing) {
                statusCard
                maintenanceCard
                roomsCard
            }
        } else {
            VStack(alignment: .leading, spacing: grid.spacing) {
                statusCard
                HStack(alignment: .top, spacing: grid.spacing) {
                    maintenanceCard
                    roomsCard
                }
            }
        }
    }

    // MARK: - Medium: Status & Steuerung

    private var statusCard: some View {
        let hasStatus = store.snapshot?.status != nil
        return WidgetCard(size: .medium, style: hasStatus ? .elevated : .plain, onTap: onOpenDetail) {
            if let snapshot = store.snapshot, let status = snapshot.status {
                statusContent(snapshot: snapshot, status: status)
            } else {
                WidgetPlaceholder(
                    title: "Saugroboter",
                    symbol: "circle.inset.filled",
                    reason: missingReason
                )
            }
        }
    }

    private func statusContent(snapshot: RobotSnapshot, status: RobotStatus) -> some View {
        let ringDiameter = min(78, max(58, grid.frame(for: .medium).height * 0.36))
        let battery = status.battery

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    WidgetLabel(
                        title: RobotText.state(status.state),
                        symbol: "circle.inset.filled",
                        color: status.error != nil ? WidgetPalette.red : WidgetPalette.cyan
                    )
                    BigValue(
                        value: battery.map(String.init) ?? "–",
                        unit: battery != nil ? "%" : nil,
                        size: 42
                    )
                    Text(statusSubtitle(snapshot: snapshot, status: status))
                        .font(.system(size: 13))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }

                Spacer(minLength: 8)

                RingGauge(
                    fraction: Double(battery ?? 0) / 100.0,
                    color: (battery ?? 100) < 20 ? WidgetPalette.red : WidgetPalette.cyan,
                    centerSymbol: "robotic.vacuum.fill",
                    diameter: ringDiameter
                )
                .frame(width: ringDiameter)
            }

            Spacer(minLength: 6)

            HStack(spacing: 8) {
                CapsuleButton(
                    title: "Starten",
                    symbol: "play.fill",
                    background: WidgetPalette.green,
                    foreground: .black,
                    isLoading: store.pending == .start,
                    isDisabled: store.pending != nil
                ) {
                    onRequestStart()
                }
                CapsuleButton(
                    title: "Pause",
                    symbol: "pause.fill",
                    isLoading: store.pending == .pause,
                    isDisabled: store.pending != nil
                ) {
                    Task { await store.send(.pause) }
                }
                CapsuleButton(
                    title: "Station",
                    symbol: "house.fill",
                    isLoading: store.pending == .dock,
                    isDisabled: store.pending != nil
                ) {
                    Task { await store.send(.dock) }
                }
            }
            // Fängt Tipps auch bei deaktivierten Buttons ab, damit das Detailblatt nicht versehentlich öffnet.
            .contentShape(Rectangle())
            .onTapGesture {}
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func statusSubtitle(snapshot: RobotSnapshot, status: RobotStatus) -> String {
        // Während der Reinigung die laufenden Werte; sonst die letzte Reinigung aus dem Verlauf,
        // weil der Roboter seine Statuswerte nach dem Andocken teils auf 0 setzt.
        if status.isBusy {
            return "Aktiv: \(RobotText.area(status.cleanAreaM2 ?? 0)) · \(RobotText.duration(status.cleanTime ?? 0))"
        }
        // Abgebrochene Läufe (0 m², 0 min) überspringen.
        if let last = snapshot.records?.first(where: { $0.areaM2 > 0 || $0.duration > 0 }) {
            return "Zuletzt: \(RobotText.area(last.areaM2)) · \(RobotText.duration(last.duration))"
        }
        return snapshot.name ?? "Saugroboter"
    }

    // MARK: - Small: Wartung

    private var maintenanceCard: some View {
        WidgetCard(size: .small, style: .plain, onTap: onOpenDetail) {
            if let consumables = store.snapshot?.consumables, !consumables.isEmpty {
                maintenanceContent(consumables: consumables)
            } else {
                WidgetPlaceholder(title: "Wartung", reason: missingReason)
            }
        }
    }

    private func maintenanceContent(consumables: [RobotConsumable]) -> some View {
        let due = consumables.filter(\.isDue).sorted { $0.wear > $1.wear }
        let cardHeight = grid.frame(for: .small).height
        let maxDueRows = cardHeight >= 210 ? 3 : 2
        let rows: [RobotConsumable] = if !due.isEmpty {
            Array(due.prefix(maxDueRows))
        } else {
            Array(consumables.sorted { $0.wear > $1.wear }.prefix(2))
        }

        return VStack(alignment: .leading, spacing: 6) {
            WidgetLabel(
                title: "Wartung",
                color: due.isEmpty ? WidgetPalette.green : WidgetPalette.red
            )
            BigValue(
                value: "\(due.count)",
                unit: "fällig",
                size: 40
            )
            Spacer(minLength: 4)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, part in
                    WidgetListRow(
                        title: part.title,
                        value: due.isEmpty ? part.remainingText : "fällig",
                        valueColor: due.isEmpty ? WidgetPalette.secondaryText : WidgetPalette.red,
                        showDivider: index < rows.count - 1
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Small: Räume

    private var roomsCard: some View {
        WidgetCard(size: .small, style: .plain, onTap: onOpenDetail) {
            if let rooms = store.snapshot?.rooms, !rooms.isEmpty {
                roomsContent(rooms: rooms)
            } else {
                WidgetPlaceholder(title: "Räume", reason: missingReason)
            }
        }
    }

    private func roomsContent(rooms: [RobotRoom]) -> some View {
        let cardHeight = grid.frame(for: .small).height
        // Konservatives Limit, damit auch lange Raumnamen nicht über die Kartenhöhe hinauslaufen.
        let maxVisible: Int = if cardHeight >= 260 {
            4
        } else {
            3
        }
        let visibleRooms = Array(rooms.prefix(maxVisible))
        let remaining = max(0, rooms.count - visibleRooms.count)

        return VStack(alignment: .leading, spacing: 10) {
            WidgetLabel(
                title: "Räume",
                trailing: store.plan.rooms.isEmpty ? nil : "\(store.plan.rooms.count)"
            )
            ChipFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(visibleRooms) { room in
                    Chip(
                        title: room.name,
                        selected: store.plan.rooms.contains(room.id),
                        accent: WidgetPalette.cyan
                    ) {
                        store.toggleRoom(room.id)
                    }
                }
                if remaining > 0 {
                    Chip(title: "+\(remaining)", selected: false) {
                        onOpenDetail()
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Zeilenumbruch-Layout für Raum-Chips

/// Ordnet Raum-Chips mit festem Abstand zeilenweise mit Umbruch an.
private nonisolated struct ChipFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 6
    var verticalSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        computeLayout(in: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = computeLayout(in: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, layout.frames) {
            let point = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            subview.place(
                at: point,
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    private func computeLayout(in maxWidth: CGFloat, subviews: Subviews) -> (frames: [CGRect], size: CGSize) {
        let limit = maxWidth.isFinite ? max(0, maxWidth) : CGFloat.infinity
        let childProposal = ProposedViewSize(width: limit.isFinite ? limit : nil, height: nil)

        var frames: [CGRect] = []
        frames.reserveCapacity(subviews.count)

        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(childProposal)
            if x > 0, x + size.width > limit {
                x = 0
                y += rowHeight + verticalSpacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            rowHeight = max(rowHeight, size.height)
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + horizontalSpacing
        }

        let totalHeight = frames.isEmpty ? 0 : y + rowHeight
        let totalWidth = limit.isFinite ? limit : usedWidth
        return (frames, CGSize(width: totalWidth, height: totalHeight))
    }
}
