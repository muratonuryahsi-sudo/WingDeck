//
//  SettingsView.swift
//  WingDeck
//

import ServiceManagement
import SwiftUI

extension Notification.Name {
    static let wingDeckSettings = Notification.Name("WingDeck.showSettings")
}

struct SettingsView: View {
    @State var tab: Int
    let dismiss: () -> Void
    @State private var edited = false
    @State private var confirmClose = false
    @Namespace private var pill

    private static let tabs: [(title: String, symbol: String)] = [
        ("Allgemein", "slider.horizontal.3"), ("Deck", "square.grid.2x2.fill"),
        ("Display", "display"), ("Verbindungen", "link")
    ]

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(Self.tabs.indices, id: \.self) { index in
                let item = Self.tabs[index]
                Button {
                    withAnimation(DeckMotion.snappy) { tab = index }
                } label: {
                    Label(item.title, systemImage: item.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tab == index ? .white : WidgetPalette.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if tab == index {
                                Capsule().fill(WidgetPalette.indigo.opacity(0.75))
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(tab == index ? .isSelected : [])
            }
        }
        .padding(4)
        .background(.white.opacity(0.07), in: Capsule())
    }

    private func close() {
        if edited { confirmClose = true } else { dismiss() }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                DialogScrim(onTap: close)
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 32, height: 38)
                            .accessibilityHidden(true)
                        Text("Einstellungen")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        Spacer()
                        RoundIconButton(symbol: "xmark", label: "Schließen", action: close)
                            .keyboardShortcut(.cancelAction)
                    }
                    tabBar
                    ZStack {
                        // Entwurf auch beim Wechsel des Bereichs erhalten.
                        DeckEditor(edited: $edited)
                            .opacity(tab == 1 ? 1 : 0).allowsHitTesting(tab == 1)
                            .disabled(tab != 1).accessibilityHidden(tab != 1)
                        switch tab {
                        case 0: GeneralSettings().transition(.opacity)
                        case 2: DisplaySettings().transition(.opacity)
                        case 3: ConnectionSettings().transition(.opacity)
                        default: EmptyView()
                        }
                    }.frame(height: 432)
                }
                .padding(20)
                .frame(width: 736)
                .dialogPanel(radius: 28, accent: WidgetPalette.indigo)
                .disabled(confirmClose)
                .overlay {
                    if confirmClose {
                        ZStack {
                            Color.black.opacity(0.72).clipShape(.rect(cornerRadius: 28))
                            VStack(spacing: 18) {
                                Text("Änderungen am Deck verwerfen?").font(.system(size: 18, weight: .bold))
                                HStack(spacing: 10) {
                                    SettingButton(title: "Weiter bearbeiten") { confirmClose = false }
                                        .keyboardShortcut(.cancelAction)
                                    SettingButton(title: "Verwerfen", tint: WidgetPalette.red, action: dismiss)
                                }
                            }.padding(24).cardSurface(radius: 22)
                        }
                    }
                }
                .scaleEffect(min(1, (proxy.size.width - 24) / 736, (proxy.size.height - 24) / 572))
            }.frame(width: proxy.size.width, height: proxy.size.height)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Bausteine

private struct SettingIcon: View {
    let symbol: String
    let tint: Color
    private let size: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: .rect(cornerRadius: size * 0.29))
            .accessibilityHidden(true)
    }
}

private struct SettingButton: View {
    let title: String
    var tint: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 16).frame(minHeight: 36)
                .background(tint ?? .white.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
    }
}

/// Zeile mit farbigem Symbol, Titel, optionaler Erklärung und Bedienelement rechts.
private struct SettingRow<Trailing: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    var note: String?
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 13) {
            SettingIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .medium))
                if let note {
                    Text(note).font(.system(size: 12)).foregroundStyle(WidgetPalette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .frame(minHeight: 52)
    }
}

private struct SettingToggle: View {
    let title: String
    let symbol: String
    let tint: Color
    var note: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingRow(title: title, symbol: symbol, tint: tint, note: note) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.large).tint(WidgetPalette.green)
        }
    }
}

private struct SettingGroup<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WidgetPalette.secondaryText).padding(.leading, 6)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row
                        if row.id != rows.last?.id {
                            Rectangle().fill(.white.opacity(0.07)).frame(height: 1).padding(.leading, 59)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            .cardSurface(radius: 20)
        }
    }
}

private struct SettingPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(.vertical, 8).padding(.horizontal, 4)
        }
        .scrollIndicators(.never)
    }
}

private struct SettingNote: View {
    let text: String
    var tint = WidgetPalette.secondaryText
    var isCommand = false

    var body: some View {
        Text(text)
            .font(isCommand ? .system(size: 12, design: .monospaced) : .system(size: 12))
            .foregroundStyle(tint)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 59).padding(.trailing, 14).padding(.vertical, 9)
    }
}

// MARK: - Bereiche

private struct GeneralSettings: View {
    @AppStorage("localSitesRoot") private var localSitesRoot = "~/workspace"
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        SettingPage {
            SettingGroup(title: "Start") {
                SettingToggle(title: "Bei Anmeldung starten", symbol: "power", tint: WidgetPalette.green,
                              note: "WingDeck öffnet sich nach dem Anmelden automatisch.", isOn: Binding(
                                  get: { launchAtLogin },
                                  set: { setLaunchAtLogin($0) }
                              ))
                if SMAppService.mainApp.status == .requiresApproval {
                    SettingNote(text: "macOS wartet auf Freigabe: Systemeinstellungen → Allgemein → Anmeldeobjekte.",
                                tint: WidgetPalette.orange)
                }
                if let error { SettingNote(text: error, tint: WidgetPalette.red) }
            }
            SettingGroup(title: "Lokale Seiten") {
                SettingRow(title: "Suchordner", symbol: "folder", tint: WidgetPalette.cyan,
                           note: "Nur vertrauenswürdige Projekte auswählen. Starten führt den Projektbefehl aus.") {
                    Button {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.allowsMultipleSelection = false
                        panel.begin { result in
                            if result == .OK, let url = panel.url { localSitesRoot = url.path }
                        }
                    } label: {
                        Text(localSitesRoot).lineLimit(1).truncationMode(.middle).frame(maxWidth: 250)
                    }
                    .help("Suchordner ändern")
                }
            }
            SettingGroup(title: "Tastenkürzel (überall)") {
                ForEach(GlobalHotKeys.descriptions, id: \.0) { keys, meaning in
                    SettingRow(title: meaning, symbol: "keyboard", tint: WidgetPalette.indigo) {
                        Text(keys)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(.white.opacity(0.1), in: .rect(cornerRadius: 9))
                    }
                }
            }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

private struct DisplaySettings: View {
    @Environment(DisplayManager.self) private var displays

    var body: some View {
        @Bindable var displays = displays
        SettingPage {
            VStack(alignment: .leading, spacing: 8) {
                Text("WingDeck anzeigen auf").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WidgetPalette.secondaryText).padding(.leading, 6)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    choice("Automatisch", detail: "WingDeck wählt", symbol: "sparkles.rectangle.stack", name: nil)
                    ForEach(displays.displays) { display in
                        choice(display.name, detail: display.resolutionText, symbol: "display", name: display.name)
                    }
                }
            }
            SettingGroup(title: "Fenster") {
                SettingToggle(title: "Bildschirm füllen", symbol: "arrow.up.left.and.arrow.down.right", tint: WidgetPalette.blue,
                              note: "Randlos über das ganze Display.", isOn: $displays.fillScreen)
                SettingToggle(title: "Immer im Vordergrund", symbol: "square.3.layers.3d.top.filled", tint: WidgetPalette.purple,
                              note: "Andere Fenster verdecken das Deck nicht.", isOn: $displays.alwaysOnTop)
                SettingRow(title: "Auf nächsten Bildschirm", symbol: "rectangle.portrait.and.arrow.right", tint: WidgetPalette.orange) {
                    SettingButton(title: "Verschieben") { displays.moveToNextDisplay() }
                }
            }
        }
    }

    private func choice(_ title: String, detail: String, symbol: String, name: String?) -> some View {
        let selected = displays.preferredName == name
        return Button {
            withAnimation(DeckMotion.snappy) { displays.preferredName = name }
        } label: {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 28, weight: .light))
                    .foregroundStyle(selected ? .white : WidgetPalette.secondaryText)
                    .frame(height: 36)
                Text(title).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(detail).font(.system(size: 12)).foregroundStyle(WidgetPalette.secondaryText).lineLimit(1)
            }
            .padding(12).frame(maxWidth: .infinity, minHeight: 108)
            .cardSurface(radius: 20, tint: selected ? WidgetPalette.indigo : nil, isHighlighted: selected)
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(WidgetPalette.indigo).padding(11)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ConnectionSettings: View {
    @Environment(LightController.self) private var light
    @Environment(AccessibilityPermission.self) private var accessibility
    @Environment(PlugStore.self) private var plugs
    @Environment(RobotStore.self) private var robot
    @Environment(StudyStore.self) private var study
    @State private var hasGoveeKey = false

    private var bridgeInstalled: Bool {
        if light.isDemoMode { return true }
        let settings = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json")
        let text = (try? String(contentsOf: settings, encoding: .utf8)) ?? ""
        return text.contains("claude-statusline-bridge")
    }

    var body: some View {
        @Bindable var plugs = plugs
        @Bindable var study = study
        SettingPage {
            SettingGroup(title: "Studium") {
                SettingRow(title: "Lernserver", symbol: "graduationcap.fill", tint: WidgetPalette.indigo,
                           note: study.isConfigured && study.isOffline ? "Gerade nicht erreichbar" : "Adresse der eigenen Lernseite") {
                    TextField("http://…", text: $study.address)
                        .labelsHidden().textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .medium))
                        .autocorrectionDisabled()
                        .onSubmit { Task { await study.refresh() } }
                        .padding(.horizontal, 12).frame(width: 270, height: 36)
                        .background(.white.opacity(0.09), in: .rect(cornerRadius: 11))
                }
            }
            SettingGroup(title: "Zuhause") {
                SettingRow(title: "Govee-Licht", symbol: "lightbulb.fill", tint: WidgetPalette.orange,
                           note: light.device.map { "\($0.name) (\($0.sku))" } ?? "API-Key im Schlüsselbund") {
                    badge(hasGoveeKey)
                }
                if !hasGoveeKey { SettingNote(text: GoveeKeychain.setupCommand, isCommand: true) }
                SettingRow(title: "Roborock", symbol: "robotic.vacuum.fill", tint: WidgetPalette.cyan,
                           note: robot.snapshot?.name ?? "Helfer in ~/.roborock-local") {
                    badge(robot.isConfigured)
                }
                if !robot.isConfigured {
                    SettingNote(text: "Einmal im Terminal anmelden: ~/.roborock-local/venv/bin/roborock login --email …", isCommand: true)
                }
                SettingRow(title: "Steckdosen", symbol: "powerplug.fill", tint: WidgetPalette.green,
                           note: "Helfer in ~/.tuya-local") {
                    badge(plugs.isConfigured)
                }
                if let error = plugs.error { SettingNote(text: error, tint: WidgetPalette.red) }
                SettingRow(title: "Strompreis", symbol: "eurosign", tint: WidgetPalette.green) {
                    HStack(spacing: 6) {
                        TextField("€/kWh", value: $plugs.pricePerKWh,
                                  format: .number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(2...4)))
                            .labelsHidden().textFieldStyle(.plain)
                            .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 64)
                        Text("€/kWh").font(.system(size: 13)).foregroundStyle(WidgetPalette.secondaryText)
                    }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(.white.opacity(0.09), in: .rect(cornerRadius: 11))
                }
            }
            SettingGroup(title: "Mac") {
                SettingRow(title: "Bedienungshilfen", symbol: "accessibility", tint: WidgetPalette.blue,
                           note: "Nötig für Tastenkombinationen in Deck-Tasten.") {
                    if accessibility.isTrusted {
                        badge(true)
                    } else {
                        SettingButton(title: "Freigeben", tint: WidgetPalette.orange) { accessibility.openSettings() }
                    }
                }
                SettingRow(title: "Claude-Statusline", symbol: "terminal.fill", tint: WidgetPalette.purple,
                           note: "Nur für Claude Code im Terminal. Die Limits liest WingDeck alle fünf Minuten über /usage; "
                               + "die Anmeldung verwaltet Claude Code.") {
                    badge(bridgeInstalled)
                }
            }
        }
        .onAppear {
            hasGoveeKey = light.isDemoMode ? true : (GoveeKeychain.readKey() != nil)
        }
    }

    private func badge(_ ok: Bool) -> some View {
        Label(ok ? "Eingerichtet" : "Fehlt", systemImage: ok ? "checkmark" : "exclamationmark")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(ok ? WidgetPalette.green : WidgetPalette.orange)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background((ok ? WidgetPalette.green : WidgetPalette.orange).opacity(0.16), in: Capsule())
            .fixedSize()
    }
}
