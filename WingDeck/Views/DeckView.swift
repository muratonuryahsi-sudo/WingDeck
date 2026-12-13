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

/// Hauptansicht des Dashboards: dunkler Verlauf, alle sechs Abschnitte untereinander,
/// schwebende Kapsel-Leiste zum Springen und Nachverfolgen der Scrollposition.
struct DeckView: View {
    @Environment(DisplayManager.self) private var displays
    @Environment(SystemStatsProvider.self) private var systemStats
    @Environment(PlugStore.self) private var plugs
    @Environment(RobotStore.self) private var robot
    @Environment(LightController.self) private var light
    @Environment(\.openSettings) private var openSettings
    let runner: ActionRunner

    private let navigation = DeckNavigation.shared

    @State private var sectionOffsets: [DeckSection: CGFloat] = [:]
    @State private var isAtBottom = false
    @State private var suppressScrollSyncUntil = Date.distantPast
    @State private var didRestoreInitialSection = false
    /// Geöffnetes Detailblatt (wird in Phase 3 mit DetailSheet verknüpft).
    @State private var activeDetail: DeckSection?
    /// Bestätigungsdialog für Roborock-Start (wird in Phase 3 als Overlay dargestellt).
    @State private var confirmRobotStart = false

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)
            let grid = WidgetGrid(containerWidth: proxy.size.width, orientation: orientation)

            ZStack(alignment: .top) {
                DeckBackground()

                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 28) {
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
                        let maxOffset = geo.contentSize.height - geo.containerSize.height
                        return maxOffset > 20 && (geo.contentOffset.y + geo.contentInsets.top) >= maxOffset - 24
                    } action: { _, bottom in
                        isAtBottom = bottom
                        updateActiveSectionFromScroll()
                    }
                    .onChange(of: navigation.scrollRequest) { _, request in
                        guard let request else { return }
                        suppressScrollSyncUntil = Date().addingTimeInterval(0.45)
                        withAnimation(.easeInOut(duration: 0.35)) {
                            scrollProxy.scrollTo(request.section, anchor: .top)
                        }
                    }
                    .onAppear {
                        guard !didRestoreInitialSection else { return }
                        didRestoreInitialSection = true
                        let initial = navigation.activeSection
                        if initial != .system {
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

                if confirmRobotStart {
                    AlertConfirmOverlay(
                        title: "Reinigung starten?",
                        message: robot.describePlan(),
                        symbol: "robotic.vacuum.fill",
                        symbolColor: WidgetPalette.green,
                        confirmTitle: "Starten",
                        confirmStyle: .accent(WidgetPalette.green),
                        onCancel: {
                            withAnimation(.easeOut(duration: 0.16)) { confirmRobotStart = false }
                        },
                        onConfirm: {
                            withAnimation(.easeOut(duration: 0.16)) { confirmRobotStart = false }
                            let plan = robot.plan
                            Task { await robot.clean(plan) }
                        }
                    )
                    .transition(.opacity)
                    .zIndex(20)
                }
            }
            .environment(\.widgetGrid, grid)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .foregroundStyle(.white)
    }

    // MARK: - Schwebende Kapsel-Leiste

    private var floatingBar: some View {
        HStack(spacing: 10) {
            Spacer(minLength: 0)

            HStack(spacing: 2) {
                ForEach(DeckSection.allCases) { section in
                    let isSelected = navigation.activeSection == section
                    Button {
                        navigation.select(section)
                    } label: {
                        Text(section.title)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .black : Color.white.opacity(0.8))
                            .lineLimit(1)
                            .padding(.horizontal, 14)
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
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color(red: 40 / 255, green: 40 / 255, blue: 48 / 255).opacity(0.35), in: Capsule())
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
                    .frame(width: 38, height: 38)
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
        case .system:
            SystemSection { openDetail(.system) }
        case .power:
            PowerSection { openDetail(.power) }
        case .robot:
            RobotSection(
                onOpenDetail: { openDetail(.robot) },
                onRequestStart: {
                    withAnimation(.easeOut(duration: 0.16)) { confirmRobotStart = true }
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
            activeDetail = section
        }
    }

    private func closeDetail() {
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = nil
        }
    }

    @ViewBuilder
    private func detailOverlay(for section: DeckSection, orientation: Orientation) -> some View {
        DetailSheet(
            title: section.heading,
            subtitle: subtitle(for: section),
            symbol: section.symbol,
            accent: accentColor(for: section),
            onClose: closeDetail
        ) {
            switch section {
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
    }

    private func accentColor(for section: DeckSection) -> Color {
        switch section {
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
