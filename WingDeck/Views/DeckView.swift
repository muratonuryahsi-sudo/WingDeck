//
//  DeckView.swift
//  WingDeck
//

import SwiftUI

/// Seiten des Dashboards, umschaltbar über die Leiste unten.
enum DeckPage: String, CaseIterable, Identifiable {
    case system = "System"
    case actions = "Actions"
    case light = "Light"
    case usage = "AI"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .system: "gauge.with.dots.needle.67percent"
        case .actions: "square.grid.3x3.fill"
        case .light: "lightbulb.fill"
        case .usage: "sparkles"
        }
    }
}

/// Dashboard-Container: Kopfzeile mit Fenster-Steuerung, aktuelle Seite, Seitenleiste unten.
struct DeckView: View {
    @Environment(DisplayManager.self) private var displays
    @Environment(\.openSettings) private var openSettings
    let runner: ActionRunner

    @AppStorage("selectedPage") private var page: DeckPage = .system
    /// Versatz der Seiten, solange ein Finger zieht.
    @State private var dragOffset: CGFloat = 0
    /// Richtung der laufenden Geste: erst waagerecht erkannt, dann folgen die Seiten dem Finger.
    @State private var dragIsHorizontal: Bool?

    private static let pageSpring = Animation.spring(response: 0.38, dampingFraction: 0.86)

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)

            VStack(alignment: .leading, spacing: 20) {
                header(orientation: orientation)

                pager(orientation: orientation)

                tabBar
            }
            .padding(24)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .background(.black)
        .foregroundStyle(.white)
    }

    // MARK: - Seiten

    /// Alle Seiten nebeneinander; der Ausschnitt gleitet wie auf dem iPhone-Homescreen.
    private func pager(orientation: Orientation) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let pages = DeckPage.allCases
            let index = pages.firstIndex(of: page) ?? 0

            HStack(spacing: 0) {
                ForEach(pages) { candidate in
                    pageView(candidate, orientation: orientation)
                        .frame(width: width, height: proxy.size.height, alignment: .top)
                }
            }
            .frame(width: width, alignment: .leading)
            .offset(x: -CGFloat(index) * width + dragOffset)
            .animation(Self.pageSpring, value: page)
            .contentShape(Rectangle())
            // Slider und Farbwähler fangen ihr eigenes Ziehen ab, bevor es hier ankommt.
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in
                        if dragIsHorizontal == nil {
                            // Nur eindeutig waagerechte Gesten blättern, diagonale nicht.
                            dragIsHorizontal = abs(value.translation.width) > 1.5 * abs(value.translation.height)
                        }
                        guard dragIsHorizontal == true else { return }
                        dragOffset = PagerMath.dragOffset(value.translation.width, index: index, count: pages.count)
                    }
                    .onEnded { value in
                        defer { dragIsHorizontal = nil }
                        guard dragIsHorizontal == true else { return }
                        let target = PagerMath.target(index: index, count: pages.count,
                                                      translation: value.translation.width,
                                                      predicted: value.predictedEndTranslation.width,
                                                      width: width)
                        withAnimation(Self.pageSpring) {
                            page = pages[target]
                            dragOffset = 0
                        }
                    }
            )
        }
        .clipped()
    }

    @ViewBuilder
    private func pageView(_ page: DeckPage, orientation: Orientation) -> some View {
        switch page {
        case .system: SystemPageView(orientation: orientation)
        case .actions: ActionsPageView(orientation: orientation, runner: runner)
        case .light: LightPageView(orientation: orientation, isActive: self.page == .light)
        case .usage: UsagePageView(orientation: orientation, isActive: self.page == .usage)
        }
    }

    private func header(orientation: Orientation) -> some View {
        @Bindable var displays = displays
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) {
                title(orientation: orientation)
                Spacer()
                controls(displays: $displays)
            }
            VStack(alignment: .leading, spacing: 12) {
                title(orientation: orientation)
                controls(displays: $displays)
            }
        }
    }

    private func title(orientation: Orientation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("WingDeck")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            if let current = displays.current {
                Text("\(current.name) · \(current.resolutionText) · \(orientation.rawValue)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func controls(displays: Bindable<DisplayManager>) -> some View {
        HStack(spacing: 16) {
            Button {
                displays.wrappedValue.moveToNextDisplay()
            } label: {
                Label("Next Display", systemImage: "rectangle.portrait.and.arrow.right")
            }
            Toggle("Fill", isOn: displays.fillScreen)
            Toggle("On Top", isOn: displays.alwaysOnTop)
            Button {
                // Das Deck ist ein nicht aktivierendes Panel: App erst nach vorne holen.
                NSApp.activate()
                openSettings()
            } label: {
                Label("Einstellungen", systemImage: "gearshape")
            }
        }
        .toggleStyle(.switch)
        .controlSize(.large)
    }

    /// Große Tabs, damit sie auf dem iPad per Finger gut treffbar sind.
    private var tabBar: some View {
        HStack(spacing: 12) {
            ForEach(DeckPage.allCases) { candidate in
                Button {
                    page = candidate
                } label: {
                    Label(candidate.rawValue, systemImage: candidate.symbol)
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(
                            candidate == page ? Color.white.opacity(0.18) : Color.white.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 14)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
