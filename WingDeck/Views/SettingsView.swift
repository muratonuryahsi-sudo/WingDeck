//
//  SettingsView.swift
//  WingDeck
//

import ServiceManagement
import SwiftUI

/// Einstellungen (⌘,): Allgemein, Deck, Display, Verbindungen.
struct SettingsView: View {
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings()
                .tabItem { Label("Allgemein", systemImage: "gearshape") }.tag(0)
            DeckEditor()
                .tabItem { Label("Deck", systemImage: "square.grid.2x2") }.tag(1)
            DisplaySettings()
                .tabItem { Label("Display", systemImage: "display") }.tag(2)
            ConnectionSettings()
                .tabItem { Label("Verbindungen", systemImage: "link") }.tag(3)
        }
        .frame(width: tab == 1 ? 680 : 480)
        .padding()
    }
}

private struct GeneralSettings: View {
    @Environment(DisplayManager.self) private var displays
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        @Bindable var displays = displays
        Form {
            Section("Fenster") {
                Button {
                    displays.moveToNextDisplay()
                } label: {
                    Label("Nächster Bildschirm", systemImage: "rectangle.portrait.and.arrow.right")
                }
                Toggle("Bildschirm füllen", isOn: $displays.fillScreen)
                Toggle("Immer oben", isOn: $displays.alwaysOnTop)
            }
            Section {
                Toggle("Bei Anmeldung starten", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if SMAppService.mainApp.status == .requiresApproval {
                    Text("macOS wartet auf Freigabe: Systemeinstellungen → Allgemein → Anmeldeobjekte.")
                        .font(.callout).foregroundStyle(.orange)
                }
                if let error {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
            Section("Tastenkürzel (überall)") {
                ForEach(GlobalHotKeys.descriptions, id: \.0) { keys, meaning in
                    LabeledContent(meaning) {
                        Text(keys).font(.body.monospaced())
                    }
                }
            }
        }
        .formStyle(.grouped)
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
        Form {
            Picker("Display", selection: $displays.preferredName) {
                Text("Automatisch").tag(String?.none)
                ForEach(displays.displays) { display in
                    Text("\(display.name) (\(display.resolutionText))")
                        .tag(Optional(display.name))
                }
            }
            Toggle("Bildschirm füllen (randlos)", isOn: $displays.fillScreen)
            Toggle("Immer im Vordergrund", isOn: $displays.alwaysOnTop)
        }
        .formStyle(.grouped)
    }
}

private struct ConnectionSettings: View {
    @Environment(LightController.self) private var light
    @Environment(AccessibilityPermission.self) private var accessibility
    @Environment(PlugStore.self) private var plugs
    @Environment(RobotStore.self) private var robot
    @State private var hasGoveeKey = false

    private var bridgeInstalled: Bool {
        if light.isDemoMode { return true }
        let settings = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/settings.json")
        let text = (try? String(contentsOf: settings, encoding: .utf8)) ?? ""
        return text.contains("claude-statusline-bridge")
    }

    var body: some View {
        Form {
            Section("Govee") {
                status("API-Key im Schlüsselbund", ok: hasGoveeKey)
                if !hasGoveeKey {
                    Text(GoveeKeychain.setupCommand)
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                }
                if let device = light.device {
                    LabeledContent("Lampe", value: "\(device.name) (\(device.sku))")
                }
            }
            Section("Tastenkombinationen in Buttons") {
                status("Bedienungshilfen freigegeben", ok: accessibility.isTrusted)
                if !accessibility.isTrusted {
                    Button("Freigabe anfordern") { accessibility.openSettings() }
                }
            }
            Section("Steckdosen") {
                @Bindable var plugs = plugs
                status("Helfer eingerichtet (~/.tuya-local, Skript, Schlüssel)", ok: plugs.isConfigured)
                LabeledContent("Strompreis") {
                    TextField("€/kWh", value: $plugs.pricePerKWh,
                              format: .number.locale(Locale(identifier: "de_DE")).precision(.fractionLength(2...4)))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                    Text("€/kWh").foregroundStyle(.secondary)
                }
                if let error = plugs.error {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
            Section("Roborock") {
                status("Helfer eingerichtet (~/.roborock-local, Anmeldung, Skript)", ok: robot.isConfigured)
                if let name = robot.snapshot?.name {
                    LabeledContent("Roboter", value: name)
                }
                if !robot.isConfigured {
                    Text("Einmal im Terminal anmelden: ~/.roborock-local/venv/bin/roborock login --email …")
                        .font(.callout.monospaced())
                        .textSelection(.enabled)
                }
            }
            Section("Claude") {
                status("Statusline-Bridge eingerichtet (nur Claude Code im Terminal)", ok: bridgeInstalled)
                Text("WingDeck liest die Limits alle fünf Minuten über Claude Code (/usage). Die Anmeldung verwaltet Claude Code.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            hasGoveeKey = light.isDemoMode ? true : (GoveeKeychain.readKey() != nil)
        }
    }

    private func status(_ title: String, ok: Bool) -> some View {
        Label(title, systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
            .foregroundStyle(ok ? .green : .orange)
    }
}
