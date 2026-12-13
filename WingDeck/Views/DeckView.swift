//
//  DeckView.swift
//  WingDeck
//
//  Hauptansicht: vertikal scrollender Widget-Feed mit schwebender Glas-Leiste oben.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Hauptansicht des Dashboards: dunkler Verlauf, alle sieben Abschnitte untereinander,
/// schwebende Kapsel-Leiste zum Springen und Nachverfolgen der Scrollposition.
struct DeckView: View {
    private enum ActiveDetail: Equatable {
        case section(DeckSection)
        case agentSession(AgentSession)
    }

    @Environment(DisplayManager.self) private var displays
    @Environment(AgentStore.self) private var agents
    @Environment(SystemStatsProvider.self) private var systemStats
    @Environment(PlugStore.self) private var plugs
    @Environment(RobotStore.self) private var robot
    @Environment(LightController.self) private var light
    @Environment(\.openSettings) private var openSettings
    let runner: ActionRunner

    private let navigation = DeckNavigation.shared

    @State private var modals = ModalPresenter()
    @State private var newPresetName = ""
    @State private var sectionOffsets: [DeckSection: CGFloat] = [:]
    @State private var isAtBottom = false
    @State private var suppressScrollSyncUntil = Date.distantPast
    @State private var didRestoreInitialSection = false
    /// Geöffnetes Detailblatt.
    @State private var activeDetail: ActiveDetail?

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)
            let grid = WidgetGrid(containerWidth: proxy.size.width, orientation: orientation)

            ZStack(alignment: .top) {
                DeckBackground()

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        // Feste sieben Abschnitte: VStack vermisst alle Köpfe sofort für präzises scrollTo.
                        VStack(alignment: .leading, spacing: 28) {
                            ForEach(DeckSection.allCases) { section in
                                sectionBlock(section, grid: grid)
                                    .id(section)
                            }
                        }
                        .padding(.horizontal, grid.margin)
                    }
                    .coordinateSpace(name: "deckFeed")
                    .safeAreaPadding(.top, 76)
                    .safeAreaPadding(.bottom, 40)
                    .onScrollGeometryChange(for: Bool.self) { geo in
                        let scrollable = geo.contentSize.height > geo.visibleRect.height + 20
                        return scrollable && geo.visibleRect.maxY >= geo.contentSize.height - 20
                    } action: { _, bottom in
                        isAtBottom = bottom
                        updateActiveSectionFromScroll()
                    }
                    .onChange(of: navigation.scrollRequest) { _, request in
                        guard let request else { return }
                        if activeDetail != nil || modals.hasActiveModal {
                            withAnimation(.easeOut(duration: 0.16)) {
                                modals.dismissAll()
                                activeDetail = nil
                            }
                        }
                        suppressScrollSyncUntil = Date().addingTimeInterval(0.45)
                        withAnimation(.easeInOut(duration: 0.35)) {
                            scrollProxy.scrollTo(request.section, anchor: .top)
                        }
                    }
                    .onAppear {
                        guard !didRestoreInitialSection else { return }
                        didRestoreInitialSection = true
                        let initial = navigation.activeSection
                        if initial != DeckSection.allCases.first {
                            suppressScrollSyncUntil = Date().addingTimeInterval(0.45)
                            scrollProxy.scrollTo(initial, anchor: .top)
                        }
                    }
                }

                floatingBar
                    .padding(.top, 14)
                    .padding(.horizontal, grid.margin)

                if let detail = activeDetail {
                    detailOverlay(for: detail, orientation: orientation)
                        .transition(.opacity)
                        .zIndex(10)
                }

                modalOverlays
                    .zIndex(20)
            }
            .environment(\.widgetGrid, grid)
            .environment(modals)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .foregroundStyle(.white)
    }

    // MARK: - Schwebende Kapsel-Leiste

    private var floatingBar: some View {
        ViewThatFits(in: .horizontal) {
            floatingBarRow(fontSize: 14, horizontalPadding: 14, buttonSize: 38, scrollable: false)
            floatingBarRow(fontSize: 13, horizontalPadding: 9, buttonSize: 34, scrollable: false)
            floatingBarRow(fontSize: 13, horizontalPadding: 9, buttonSize: 34, scrollable: true)
        }
    }

    private func floatingBarRow(fontSize: CGFloat, horizontalPadding: CGFloat, buttonSize: CGFloat, scrollable: Bool) -> some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            let pillContent = HStack(spacing: 2) {
                ForEach(DeckSection.allCases) { section in
                    let isSelected = navigation.activeSection == section
                    Button {
                        navigation.select(section)
                    } label: {
                        Text(section.title)
                            .font(.system(size: fontSize, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .black : Color.white.opacity(0.8))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, horizontalPadding)
                            .padding(.vertical, 7)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(Color.white.opacity(0.92))
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)

            Group {
                if scrollable {
                    ScrollView(.horizontal, showsIndicators: false) {
                        pillContent
                    }
                } else {
                    pillContent
                }
            }
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color(red: 40 / 255, green: 40 / 255, blue: 48 / 255).opacity(0.35), in: Capsule())
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            .animation(.easeOut(duration: 0.2), value: navigation.activeSection)

            Button {
                // Nicht aktivierendes Panel: App erst nach vorne holen, damit die Einstellungen sichtbar werden.
                NSApp.activate()
                openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: buttonSize, height: buttonSize)
                    .background(.ultraThinMaterial, in: Circle())
                    .background(Color(red: 40 / 255, green: 40 / 255, blue: 48 / 255).opacity(0.35), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Einstellungen")

            Spacer(minLength: 0)
        }
    }

    // MARK: - Modale Overlays (über dem gesamten Fenster)

    @ViewBuilder
    private var modalOverlays: some View {
        if let confirmation = modals.plugConfirmation {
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
                    withAnimation(.easeOut(duration: 0.16)) { modals.plugConfirmation = nil }
                },
                onConfirm: {
                    let request = confirmation
                    withAnimation(.easeOut(duration: 0.16)) { modals.plugConfirmation = nil }
                    Task { await plugs.setPower(request.plug, on: request.on) }
                }
            )
            .transition(.opacity)
        }

        if modals.robotStartConfirmation {
            AlertConfirmOverlay(
                title: "Reinigung starten?",
                message: robot.describePlan(),
                symbol: "robotic.vacuum.fill",
                symbolColor: WidgetPalette.green,
                confirmTitle: "Starten",
                confirmStyle: .accent(WidgetPalette.green),
                onCancel: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.robotStartConfirmation = false }
                },
                onConfirm: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.robotStartConfirmation = false }
                    let plan = robot.plan
                    Task { await robot.clean(plan) }
                }
            )
            .transition(.opacity)
        }

        if modals.saveLightPreset {
            SavePresetOverlay(
                name: $newPresetName,
                summary: "Speichert \(Int(light.kelvin.rounded())) K und \(Int(light.brightness.rounded())) %.",
                onCancel: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.saveLightPreset = false }
                },
                onSave: {
                    light.savePreset(named: newPresetName)
                    newPresetName = ""
                    withAnimation(.easeOut(duration: 0.16)) { modals.saveLightPreset = false }
                }
            )
            .transition(.opacity)
            .onAppear { newPresetName = "" }
        }
    }

    // MARK: - Abschnitte

    private func sectionBlock(_ section: DeckSection, grid: WidgetGrid) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: section.heading, subtitle: subtitle(for: section))
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named("deckFeed")).minY
                } action: { minY in
                    sectionOffsets[section] = minY
                    updateActiveSectionFromScroll()
                }

            sectionContent(section)
        }
        .frame(width: grid.contentWidth, alignment: .leading)
    }

    @ViewBuilder
    private func sectionContent(_ section: DeckSection) -> some View {
        switch section {
        case .agents:
            AgentsSection { session in
                openAgentDetail(session)
            }
        case .system:
            SystemSection { openDetail(.system) }
        case .power:
            PowerSection { openDetail(.power) }
        case .robot:
            RobotSection(
                onOpenDetail: { openDetail(.robot) },
                onRequestStart: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.robotStartConfirmation = true }
                }
            )
        case .light:
            LightSection { openDetail(.light) }
        case .usage:
            UsageSection { openDetail(.usage) }
        case .actions:
            ActionsSection(runner: runner)
        }
    }

    private func openDetail(_ section: DeckSection) {
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = .section(section)
        }
    }

    private func openAgentDetail(_ session: AgentSession) {
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = .agentSession(session)
        }
    }

    private func closeDetail() {
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = nil
        }
    }

    @ViewBuilder
    private func detailOverlay(for detail: ActiveDetail, orientation: Orientation) -> some View {
        switch detail {
        case .section(let section):
            DetailSheet(
                title: section.heading,
                subtitle: subtitle(for: section),
                symbol: section.symbol,
                accent: accentColor(for: section),
                isBlockedByModal: modals.hasActiveModal,
                onClose: closeDetail
            ) {
                switch section {
                case .agents:
                    EmptyView()
                case .system:
                    SystemPageView(orientation: orientation)
                case .power:
                    PlugsPageView(orientation: orientation)
                case .robot:
                    RobotPageView(orientation: orientation)
                case .light:
                    LightPageView(orientation: orientation, isActive: true)
                case .usage:
                    UsagePageView(orientation: orientation, isActive: true)
                case .actions:
                    ActionsSection(runner: runner)
                }
            }

        case .agentSession(let tapped):
            let current = agents.session(withID: tapped.id) ?? tapped
            DetailSheet(
                title: current.displayTitle,
                subtitle: agentDetailSubtitle(for: current),
                symbol: current.tool.symbol,
                accent: current.tool.color,
                isBlockedByModal: modals.hasActiveModal,
                onClose: closeDetail
            ) {
                AgentSessionDetailView(session: current, now: agents.referenceDate())
            }
        }
    }

    private func agentDetailSubtitle(for session: AgentSession) -> String {
        var parts = [session.tool.title]
        if !session.metadataLine.isEmpty {
            parts.append(session.metadataLine)
        }
        return parts.joined(separator: " · ")
    }

    private func accentColor(for section: DeckSection) -> Color {
        switch section {
        case .agents: WidgetPalette.orange
        case .system: WidgetPalette.blue
        case .power: WidgetPalette.green
        case .robot: WidgetPalette.cyan
        case .light: WidgetPalette.orange
        case .usage: WidgetPalette.indigo
        case .actions: WidgetPalette.purple
        }
    }

    private func subtitle(for section: DeckSection) -> String {
        switch section {
        case .agents:
            agents.overview().subtitle
        case .system:
            systemStats.machineSubtitle
        case .power:
            if let count = plugs.snapshot?.plugs.count, count > 0 {
                "\(count) \(count == 1 ? "Steckdose" : "Steckdosen")"
            } else {
                "Steckdosen"
            }
        case .robot:
            robot.snapshot?.name ?? "Saugroboter"
        case .light:
            light.device?.name ?? "Govee"
        case .usage:
            "verbleibend"
        case .actions:
            "wie Kurzbefehle"
        }
    }

    private func updateActiveSectionFromScroll() {
        guard Date() >= suppressScrollSyncUntil else { return }
        let active = DeckSection.activeSection(positions: sectionOffsets, threshold: 200, isAtBottom: isAtBottom)
        navigation.updateFromScroll(active)
    }
}

/// Einheitliche Abschnitts-Überschrift: 24 pt fett + 15 pt grauer Untertitel.
struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 24, weight: .bold))
                .tracking(0.2)
                .foregroundStyle(.white)
                .lineLimit(1)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Statischer Hintergrund-Verlauf (Blau oben links, Violett rechts, Petrol unten auf fast Schwarz).
struct DeckBackground: View {
    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            ZStack {
                Color(red: 7 / 255, green: 8 / 255, blue: 15 / 255)

                RadialGradient(
                    colors: [Color(red: 31 / 255, green: 58 / 255, blue: 107 / 255), .clear],
                    center: UnitPoint(x: 0.15, y: -0.05),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.65
                )
                RadialGradient(
                    colors: [Color(red: 75 / 255, green: 31 / 255, blue: 94 / 255), .clear],
                    center: UnitPoint(x: 1.05, y: 0.40),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.60
                )
                RadialGradient(
                    colors: [Color(red: 15 / 255, green: 74 / 255, blue: 74 / 255), .clear],
                    center: UnitPoint(x: 0.30, y: 1.10),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.55
                )
            }
        }
        .ignoresSafeArea()
    }
}
