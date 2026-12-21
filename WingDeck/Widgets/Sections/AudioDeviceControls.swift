import SwiftUI

extension WidgetGrid {
    var deckAudioHeight: CGFloat { min(172, max(134, columnWidth * 0.5)) }
}

struct AudioDeviceControls: View {
    @Environment(\.widgetGrid) private var grid
    @Environment(DeckLiveState.self) private var liveState
    @Environment(AccessibilityPermission.self) private var accessibility
    @Environment(DisplayManager.self) private var displays
    let isDemo: Bool
    let onError: (String) -> Void
    @State private var openRoute: AudioRoute?
    @State private var selections: [AudioRoute: AudioSelection] = [:]

    private var monitor: MicrophoneMonitor { liveState.microphoneMonitor }

    private var meterUID: String? {
        guard !isDemo, !displays.isHidden, displays.current != nil, monitor.measure, !inputMuted,
              let device = selections[.input]?.selected, device.isUSBPad else { return nil }
        return AudioDevices.uid(device.id)
    }

    private var status: InputSignal? {
        guard !isDemo, !inputMuted else { return nil }
        if monitor.backup.lost != nil { return .lost }
        guard let inputs = selections[.input] else { return nil }
        guard let device = inputs.selected else { return .missing }
        guard device.isUSBPad else { return nil }
        return monitor.measure ? monitor.signal : .ready
    }

    var body: some View {
        let layout = grid.contentWidth < 500 ? AnyLayout(VStackLayout(spacing: grid.spacing)) : AnyLayout(HStackLayout(spacing: grid.spacing))
        layout {
            controls
        }
        .task(id: meterUID) {
            guard !isDemo else { return }
            await monitor.monitor(uid: meterUID)
        }
        .task(id: isDemo) {
            if isDemo {
                selections = [
                    .input: AudioSelection(devices: [.init(id: 1, name: "iPhone-Mikrofon")], current: 1),
                    .output: AudioSelection(devices: [.init(id: 2, name: "MacBook-Lautsprecher")], current: 2)
                ]
                return
            }
            for await _ in AudioDevices.changes() {
                selections = AudioDevices.snapshot()
                liveState.refreshAudio()
            }
        }
    }

    /// Stummschaltung der macOS-Standardgeräte.
    private var inputMuted: Bool { liveState.isMicMuted }
    private var outputMuted: Bool { liveState.isOutputMuted == true }

    @ViewBuilder private var controls: some View {
        menu(.input, title: "Mikrofon", symbol: inputMuted ? "mic.slash.fill" : "mic.fill", muted: inputMuted,
             mutedText: "Standard stumm")
        menu(.output, title: "Ausgabe", symbol: outputMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
             muted: outputMuted, mutedText: "Ton aus")
    }

    private func menu(_ route: AudioRoute, title: String, symbol: String, muted: Bool, mutedText: String) -> some View {
        let selection = selections[route] ?? AudioSelection()
        let name = selection.selected?.name ?? (selection.devices.isEmpty ? "Kein Gerät" : "Bitte wählen")
        let tint = route == .input ? WidgetPalette.purple : WidgetPalette.cyan
        let help = route == .input
            ? "\(name). Die Stummschaltung betrifft das macOS-Standardmikrofon; bei fehlender Gerätesteuerung wechselt "
                + "WingDeck auf das stumme interne Mikrofon. Apps mit fest gewähltem Mikrofon hören weiter zu."
            : name
        return Button {
            openRoute = route
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .background(muted ? WidgetPalette.red : tint.opacity(0.85), in: Circle())
                    Spacer()
                    if route == .input, let status {
                        SignalBadge(status: status)
                    }
                    if muted {
                        // Deutlicher Dauerhinweis, auch ohne Farbe lesbar.
                        Text(mutedText)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(WidgetPalette.red.opacity(0.85), in: Capsule())
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.headline)
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .padding(.top, 4)
                }
                Spacer(minLength: 4)
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                Text(name)
                    .font(.system(size: 15))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.8).truncationMode(.middle)
            }
            .foregroundStyle(.white)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: grid.deckAudioHeight, maxHeight: grid.deckAudioHeight)
            .background(alignment: .topTrailing) {
                AudioRibbon(isInput: route == .input, tint: tint)
                    .padding(.trailing, 54)
                    .frame(height: 76)
                    .opacity(muted ? 0 : 0.65)
            }
            .deckSurface(grid)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .popover(isPresented: Binding(
            get: { openRoute == route },
            set: { if !$0 && openRoute == route { openRoute = nil } }
        ), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(tint.opacity(0.85), in: Circle())
                    Text(title).font(.system(size: 18, weight: .bold))
                }
                deviceList(route, selection: selection, tint: tint, title: title)
                if route == .input { microphoneOptions }
            }
            .frame(width: 330)
            .padding(16)
            .preferredColorScheme(.dark)
        }
        .disabled(route == .output && selection.devices.isEmpty)
        .allowsHitTesting(!isDemo)
        .accessibilityLabel(title)
        .accessibilityValue(muted ? "\(name), \(mutedText)" : [name, route == .input ? status?.rawValue : nil].compactMap { $0 }.joined(separator: ", "))
        .help(help)
        .animation(.easeInOut(duration: 0.2), value: muted)
    }

    private var microphoneOptions: some View {
        @Bindable var settings = monitor
        @Bindable var connection = monitor.reconnect
        return VStack(alignment: .leading, spacing: 8) {
            if monitor.backup.lost != nil {
                HStack {
                    Label("iPad getrennt", systemImage: "cable.connector.slash").foregroundStyle(.red)
                    Spacer()
                    Button("OK") { monitor.acknowledge() }
                }
            }
            optionToggle("iPad automatisch verbinden", symbol: "ipad.landscape", isOn: $connection.enabled)
            if connection.enabled {
                if connection.status != .idle {
                    Text(connection.status.rawValue).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    if !accessibility.isTrusted {
                        Button("Zugriff erlauben …") { accessibility.openSettings() }
                    }
                    if accessibility.isTrusted {
                        Button("Erneut verbinden") { connection.schedule() }
                    }
                    if connection.status == .retry || !accessibility.isTrusted {
                        Button("Audio-MIDI-Setup") { PadAudioSetup.open() }
                    }
                }
            }
            optionToggle("iPad-Pegel im Deck", symbol: "waveform", isOn: $settings.measure,
                         note: "Misst nur, wenn eine andere App das iPad-Mikrofon nutzt und das Deck geöffnet ist. Keine Speicherung oder Übertragung.")
            if monitor.signal == .denied && monitor.measure {
                Button("Mikrofonzugriff erlauben …") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            optionToggle("Internes Mikrofon als Ersatz", symbol: "laptopcomputer", isOn: $settings.enabled,
                         note: "Bei USB-Trennung wechselt der Mac-Standardeingang. Apps mit eigener Gerätewahl bleiben unverändert.")
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private func optionToggle(_ title: String, symbol: String, isOn: Binding<Bool>, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                Image(systemName: symbol).foregroundStyle(WidgetPalette.purple).frame(width: 20)
                Text(title).font(.system(size: 13, weight: .medium))
                Spacer(minLength: 8)
                Toggle(title, isOn: isOn).labelsHidden()
            }
            if let note {
                Text(note).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 29)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(.white.opacity(0.06), in: .rect(cornerRadius: 12))
    }

    private func deviceList(_ route: AudioRoute, selection: AudioSelection, tint: Color, title: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(selection.devices) { device in
                    let selected = selection.current == device.id
                    Button {
                        openRoute = nil
                        if route == .input { monitor.acknowledge() }
                        guard !isDemo, !selected else { return }
                        if !AudioDevices.select(device.id, for: route) {
                            onError("„\(device.name)“ konnte nicht als \(title) gewählt werden.")
                        } else if route == .input && !device.isUSBPad {
                            monitor.reconnect.enabled = false
                        }
                        selections = AudioDevices.snapshot()
                    } label: {
                        HStack {
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? tint : Color.secondary)
                            Text(device.name).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected ? tint.opacity(0.22) : Color.white.opacity(0.05), in: .rect(cornerRadius: 12))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .frame(height: CGFloat(min(6, selection.devices.count)) * 48)
    }
}

private struct SignalBadge: View {
    let status: InputSignal

    private var tint: Color {
        switch status {
        case .live: WidgetPalette.green
        case .quiet: .yellow
        case .lost, .missing, .denied, .failed: WidgetPalette.red
        case .ready, .standby, .waiting: WidgetPalette.cyan
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(status.rawValue).font(.system(size: 12, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(.black.opacity(0.72), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.45), lineWidth: 0.75))
    }
}

/// Dekorative Linien, unabhängig vom Mikrofonpegel.
private struct AudioRibbon: View {
    let isInput: Bool
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let width = min(size.width * 0.54, size.width - 74)
            guard width > 0 else { return }
            for index in 0..<18 {
                let t = Double(index) / 17
                var path = Path()
                for step in 0...100 {
                    let x = Double(step) / 100
                    let phase = isInput ? 0.0 : 2.4
                    let y = 37 + 22 * sin(x * 8 + phase + t * 2.8) * sin(x * 3.2) + (t - 0.5) * 28 * x
                    let point = CGPoint(x: size.width - width * (1 - x), y: y)
                    if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(tint.opacity(0.25 + 0.55 * t)), lineWidth: 0.85)
            }
        }
        .accessibilityHidden(true)
    }
}
