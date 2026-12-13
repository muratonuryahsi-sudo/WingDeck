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
    @Environment(\.openSettings) private var openSettings
    let runner: ActionRunner

    private let navigation = DeckNavigation.shared

    @State private var sectionOffsets: [DeckSection: CGFloat] = [:]
    @State private var isAtBottom = false
    @State private var suppressScrollSyncUntil = Date.distantPast
    @State private var didRestoreInitialSection = false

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
            SectionHeader(title: section.heading, subtitle: placeholderSubtitle(for: section))
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .named("deckFeed")).minY
                } action: { minY in
                    sectionOffsets[section] = minY
                    updateActiveSectionFromScroll()
                }

            // Vorläufiger Platzhalter aus Phase 1; wird in Phase 2 je Abschnitt ersetzt.
            WidgetCard(size: .medium) {
                WidgetPlaceholder(
                    title: section.title,
                    symbol: section.symbol,
                    reason: "Abschnitt wird in Phase 2 befüllt."
                )
            }
        }
        .frame(width: grid.contentWidth, alignment: .leading)
    }

    private func placeholderSubtitle(for section: DeckSection) -> String {
        switch section {
        case .system: "Mac"
        case .power: "Steckdosen"
        case .robot: "Saugroboter"
        case .light: "Govee"
        case .usage: "verbleibend"
        case .actions: "wie Kurzbefehle"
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
