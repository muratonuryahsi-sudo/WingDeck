import SwiftUI

struct MonitorStrip: View {
    @Environment(MonitorStore.self) private var store
    @Environment(ModalPresenter.self) private var modals
    @Environment(\.widgetGrid) private var grid
    @State private var page = 0

    static func height(_ width: CGFloat) -> CGFloat { width < 890 ? 192 : 124 }

    var body: some View {
        let compact = grid.contentWidth < 890
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                WidgetLabel(title: "Monitore", symbol: "display.2")
                if store.loading || store.saving {
                    ProgressView().controlSize(.small)
                } else if let error = store.error {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(WidgetPalette.orange).help(error)
                }
                Spacer(minLength: 0)
                if store.screens.count > 2 {
                    Button("Weitere →") { page = (page + 1) % ((store.screens.count + 1) / 2) }
                }
                if store.screens.count > 1 {
                    Button { store.matchColors() } label: {
                        Label("Farben angleichen", systemImage: "circle.lefthalf.filled")
                            .foregroundStyle(WidgetPalette.cyan)
                            .padding(.horizontal, 14).frame(height: 34)
                            .background(WidgetPalette.cyan.opacity(0.11), in: Capsule())
                    }
                    .disabled(store.loading || !store.canMatch)
                    .help(store.canMatch ? "Alle Monitore auf ihre abgestimmten Arbeitswerte zurücksetzen." : "Unter Feineinstellungen ein Arbeitsprofil für alle Monitore speichern.")
                }
                Button { withAnimation(DeckMotion.snappy) { modals.showMonitors = true } } label: {
                    ViewThatFits(in: .horizontal) {
                        Label("Feineinstellungen", systemImage: "slider.horizontal.3")
                        Image(systemName: "slider.horizontal.3")
                    }.frame(height: 34)
                }.accessibilityLabel("Feineinstellungen")
            }
            .font(.system(size: 14, weight: .semibold))
            if store.screens.isEmpty {
                HStack {
                    Text(store.loading ? store.notice : (store.error ?? "Kein Monitor erkannt"))
                    if !store.loading { Button("Erneut suchen") { Task { await store.refresh() } }.foregroundStyle(WidgetPalette.cyan) }
                }.frame(maxWidth: .infinity, minHeight: 46)
            } else {
                let layout = compact ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 18))
                layout {
                    ForEach(store.screens.dropFirst(page * 2).prefix(2)) { screen in
                        controls(screen)
                    }
                }
                .disabled(store.loading)
            }
        }
        .buttonStyle(.pressable)
        .padding(.horizontal, 18)
        .frame(height: Self.height(grid.contentWidth))
        .deckSurface(grid)
        .onChange(of: store.screens.map(\.id)) { page = 0 }
        .task { await store.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            Task { await store.refresh() }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in
            Task { await store.refresh() }
        }
    }

    private func controls(_ screen: DisplayLevels) -> some View {
        let active = store.activeScene(for: screen)
        let isSilent = store.unreachable.contains(screen.id)
        let isDark = store.dark.contains(screen.id)
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(screen.name).font(.system(size: 14, weight: .bold)).minimumScaleFactor(0.75)
                HStack(spacing: 5) {
                    if isDark {
                        Text("Aus")
                    } else if isSilent {
                        Text("Antwortet nicht").foregroundStyle(WidgetPalette.orange)
                    } else {
                        Image(systemName: "sun.max")
                        Text(screen.values["luminance"].map { String($0) } ?? "–").monospacedDigit()
                        if active == nil && !store.saving { Text("· Manuell") }
                    }
                }.font(.caption).foregroundStyle(WidgetPalette.secondaryText)
            }.frame(maxWidth: 154, alignment: .leading)
            if isSilent && !isDark { reconnectHint } else { ForEach(MonitorScene.allCases, id: \.self) { scene in
                let selected = active == scene
                let tint: Color = scene == .work ? WidgetPalette.cyan : (scene == .gaming ? .purple : WidgetPalette.orange)
                Button { store.select(scene, on: screen.id) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: scene == .work ? "briefcase.fill" : (scene == .gaming ? "gamecontroller.fill" : "film"))
                            .font(.system(size: 17))
                        Text(scene.rawValue).font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(selected ? tint : Color.white.opacity(0.78))
                    .background(selected ? tint.opacity(0.16) : .white.opacity(0.045), in: .rect(cornerRadius: 13))
                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? tint.opacity(0.48) : .clear))
                    .animation(DeckMotion.snappy, value: selected)
                }
                .accessibilityLabel(screen.name + " " + scene.rawValue)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .disabled(isDark || screen.values["luminance"] == nil)
                .opacity(isDark ? 0.4 : 1)
            } }
            powerButton(screen, isDark: isDark)
        }.lineLimit(1).frame(maxWidth: .infinity)
    }

    private func powerButton(_ screen: DisplayLevels, isDark: Bool) -> some View {
        Button { store.setDark(screen.id, !isDark) } label: {
            VStack(spacing: 3) {
                Image(systemName: "power").font(.system(size: 17, weight: .semibold))
                Text(isDark ? "An" : "Aus").font(.system(size: 12, weight: .semibold))
            }
            .frame(width: 52, height: 52)
            .foregroundStyle(isDark ? WidgetPalette.green : Color.white.opacity(0.78))
            .background(isDark ? WidgetPalette.green.opacity(0.16) : .white.opacity(0.045), in: .rect(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(isDark ? WidgetPalette.green.opacity(0.48) : .clear))
            .animation(DeckMotion.snappy, value: isDark)
        }
        .accessibilityLabel(screen.name + (isDark ? " anschalten" : " ausschalten"))
        .help(isDark ? "Bild und vorherige Helligkeit zurückholen." : "Monitor schwarz schalten. Ein Klick auf die schwarze Fläche holt ihn auch zurück.")
    }

    private var reconnectHint: some View {
        HStack(spacing: 10) {
            Text("Kabel neu stecken oder Monitor kurz vom Strom trennen.")
                .font(.system(size: 12)).foregroundStyle(WidgetPalette.secondaryText)
                .lineLimit(2).minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            Button { Task { await store.refresh() } } label: {
                Text("Erneut versuchen").font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12).frame(height: 34)
                    .background(.white.opacity(0.12), in: Capsule())
            }.fixedSize()
        }.frame(maxWidth: .infinity, minHeight: 52)
    }
}
