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
    case power = "Strom"
    case robot = "Roborock"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .system: "gauge.with.dots.needle.67percent"
        case .actions: "square.grid.3x3.fill"
        case .light: "lightbulb.fill"
        case .usage: "sparkles"
        case .power: "powerplug.fill"
        case .robot: "robotic.vacuum.fill"
        }
    }
}

/// Dashboard-Container: Kopfzeile mit Fenster-Steuerung, aktuelle Seite, Seitenleiste unten.
struct DeckView: View {
    @Environment(DisplayManager.self) private var displays
    @Environment(\.openSettings) private var openSettings
    let runner: ActionRunner

    private let pager = PagerModel.shared
    private var page: DeckPage {
        get { pager.page }
        nonmutating set { pager.page = newValue }
    }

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

            HStack(spacing: 0) {
                ForEach(pages) { candidate in
                    pageView(candidate, orientation: orientation)
                        .frame(width: width, height: proxy.size.height, alignment: .top)
                }
            }
            .frame(width: width, alignment: .leading)
            // Nur dieser Modifier liest den Versatz: Ziehen zeichnet die Seiten nicht neu.
            .modifier(PagerOffset(pager: pager, width: width))
            .contentShape(Rectangle())
            // Slider und Farbwähler fangen ihr eigenes Ziehen ab, bevor es hier ankommt.
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in pager.drag(translation: value.translation) }
                    .onEnded { value in
                        pager.dragEnded(translation: value.translation.width,
                                        predicted: value.predictedEndTranslation.width)
                    }
            )
            .onAppear { pager.width = width }
            .onChange(of: width) { pager.width = width }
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
        case .power: PlugsPageView(orientation: orientation)
        case .robot: RobotPageView(orientation: orientation)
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

/// Verschiebt den Seitenstreifen; liest als Einziges den Versatz, damit Gesten flüssig bleiben.
private struct PagerOffset: ViewModifier {
    let pager: PagerModel
    let width: CGFloat

    func body(content: Content) -> some View {
        let index = DeckPage.allCases.firstIndex(of: pager.page) ?? 0
        content
            .offset(x: -CGFloat(index) * width + pager.offset)
            .animation(PagerModel.spring, value: pager.page)
    }
}
