import SwiftUI

struct MonitorPanel: View {
    @Bindable var store: MonitorStore
    let dismiss: () -> Void
    @State private var page = 0

    var body: some View {
        GeometryReader { proxy in
            let count = proxy.size.width < 630 ? 1 : 2
            let shown = store.screens.dropFirst(page * count).prefix(count)
            ZStack {
                Color.black.opacity(0.58).ignoresSafeArea().onTapGesture(perform: dismiss)
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        Image(systemName: "display.2").font(.title2).foregroundStyle(WidgetPalette.cyan)
                        Text("Feineinstellungen").font(.system(size: 23, weight: .bold, design: .rounded))
                        Spacer()
                        Button { Task { await store.refresh() } } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 36, height: 36)
                        }
                        .disabled(store.loading || store.saving)
                        .accessibilityLabel("Werte neu lesen")
                        Button(action: dismiss) {
                            Image(systemName: "xmark").frame(width: 36, height: 36)
                                .background(.white.opacity(0.1), in: Circle())
                        }
                        .keyboardShortcut(.cancelAction).accessibilityLabel("Schließen")
                    }
                    HStack {
                        Button {
                            store.charts.show(ids: Set(store.screens.map(\.id)))
                        } label: {
                            Label("Testbild", systemImage: "rectangle.split.3x1.fill")
                                .padding(.vertical, 7).padding(.horizontal, 12)
                                .background(.white.opacity(0.08), in: Capsule())
                        }
                        .disabled(store.screens.isEmpty)
                        Spacer()
                        if store.screens.count > count {
                            Button("Weitere →") { page = (page + 1) % ((store.screens.count + count - 1) / count) }
                        }
                        Toggle("Regler gemeinsam bewegen", isOn: $store.linked)
                            .toggleStyle(.switch).fixedSize().disabled(store.screens.count < 2)
                            .help("Regler verschieben sich gemeinsam. Unterschiede bleiben bis zur Grenze erhalten.")
                    }
                    HStack(spacing: 12) {
                        ForEach(shown) { screen in
                            MonitorControls(screen: screen) { key, value in store.edit(screen.id, key, value) }
                        }
                    }
                    .disabled(store.loading)
                    HStack(spacing: 10) {
                        ForEach(["Original", "Tag", "Abend"], id: \.self) { name in
                            Button { store.apply(name) } label: {
                                Label(name == "Tag" ? "Arbeit" : name, systemImage: name == "Original" ? "arrow.uturn.backward" : (name == "Tag" ? "sun.max" : "moon"))
                                    .padding(.vertical, 10).frame(maxWidth: .infinity)
                                    .background(.white.opacity(0.08), in: .rect(cornerRadius: 12))
                            }
                            .disabled(store.profiles[name] == nil)
                        }
                        Menu {
                            Button("Aktuelle Werte als Arbeitsprofil für den Farbabgleich speichern") { store.save("Tag") }
                            Button("Abend speichern") { store.save("Abend") }
                        } label: { Image(systemName: "square.and.arrow.down").frame(width: 36, height: 34) }
                            .menuStyle(.borderlessButton).frame(width: 54)
                            .accessibilityLabel("Profil speichern")
                    }
                    .disabled(store.loading || store.saving || store.screens.isEmpty)
                    HStack(spacing: 8) {
                        if store.loading || store.saving { ProgressView().controlSize(.small) }
                        else { Image(systemName: store.error == nil ? "checkmark.circle" : "exclamationmark.triangle") }
                        Text(store.error ?? (store.saving ? "Werte werden geprüft …" : store.notice)).lineLimit(2)
                        Spacer()
                    }
                    .font(.callout)
                    .foregroundStyle(store.error == nil ? Color.white.opacity(0.72) : WidgetPalette.orange)
                }
                .buttonStyle(.plain)
                .padding(18)
                .frame(maxWidth: min(840, proxy.size.width - 36))
                .background(Color(red: 0.075, green: 0.09, blue: 0.135), in: .rect(cornerRadius: 28))
                .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(.white.opacity(0.14)))
                .shadow(color: .black.opacity(0.45), radius: 32, y: 12)
            }
            .onChange(of: count) { page = 0 }
        }
        .onChange(of: store.screens.map(\.id)) { page = 0 }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            store.charts.close()
        }
        .onDisappear { store.charts.close() }
        .preferredColorScheme(.dark)
    }
}

private struct MonitorControls: View {
    let screen: DisplayLevels
    let edit: (String, Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "display").foregroundStyle(WidgetPalette.cyan)
                Text(screen.name).lineLimit(1).font(.system(size: 16, weight: .semibold))
            }
            .padding(.bottom, 4)
            ForEach(DisplaySetting.allCases, id: \.self) { setting in
                if setting == .red { Divider() }
                let key = setting.rawValue
                let value = screen.values[key] ?? 0
                let limit = screen.limits[key] ?? 100
                VStack(spacing: 0) {
                    HStack {
                        Circle().fill(tint(setting)).frame(width: 8, height: 8)
                        Text(setting.title).font(.system(size: 13, weight: .medium))
                        Spacer()
                        Text(screen.values[key] == nil ? "–" : String(setting == .midtones ? value - ToneTable.neutral : value))
                            .font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    HStack(spacing: 7) {
                        stepButton(-1, key, value)
                        Slider(value: Binding(get: { Double(value) }, set: { edit(key, Int($0.rounded())) }),
                               in: 0...Double(limit))
                            .tint(tint(setting)).accessibilityLabel(setting.title)
                        stepButton(1, key, value)
                    }
                }
                .disabled(screen.values[key] == nil)
            }
        }
        .padding(16).frame(maxWidth: .infinity)
        .background(.white.opacity(0.055), in: .rect(cornerRadius: 18))
    }

    private func stepButton(_ delta: Int, _ key: String, _ value: Int) -> some View {
        Button { edit(key, value + delta) } label: {
            Image(systemName: delta < 0 ? "minus" : "plus")
                .font(.system(size: 12, weight: .semibold)).frame(width: 30, height: 28)
                .background(.white.opacity(0.08), in: .rect(cornerRadius: 9))
        }
        .accessibilityLabel((DisplaySetting(rawValue: key)?.title ?? key) + (delta < 0 ? " verringern" : " erhöhen"))
    }

    private func tint(_ key: DisplaySetting) -> Color {
        switch key {
        case .luminance: .yellow
        case .contrast: WidgetPalette.cyan
        case .midtones: .purple
        case .red: WidgetPalette.red
        case .green: WidgetPalette.green
        case .blue: .blue
        }
    }
}
