import SwiftUI

extension WidgetGrid {
    var deckAudioHeight: CGFloat { min(172, max(134, columnWidth * 0.5)) }
}

struct AudioDeviceControls: View {
    @Environment(\.widgetGrid) private var grid
    @Environment(DeckLiveState.self) private var liveState
    let isDemo: Bool
    let onError: (String) -> Void
    @State private var openRoute: AudioRoute?
    @State private var selections: [AudioRoute: AudioSelection] = [:]

    var body: some View {
        let layout = grid.contentWidth < 500 ? AnyLayout(VStackLayout(spacing: grid.spacing)) : AnyLayout(HStackLayout(spacing: grid.spacing))
        layout {
            controls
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
        .buttonStyle(.plain)
        .popover(isPresented: Binding(
            get: { openRoute == route },
            set: { if !$0 && openRoute == route { openRoute = nil } }
        ), arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(selection.devices) { device in
                        let selected = selection.current == device.id
                        Button {
                            openRoute = nil
                            guard !isDemo, !selected else { return }
                            if !AudioDevices.select(device.id, for: route) {
                                onError("„\(device.name)“ konnte nicht als \(title) gewählt werden.")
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
                            .background(tint.opacity(selected ? 0.14 : 0), in: .rect(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            .frame(width: 290, height: CGFloat(min(6, selection.devices.count)) * 48)
            .padding(8)
        }
        .disabled(selection.devices.isEmpty)
        .allowsHitTesting(!isDemo)
        .accessibilityLabel(title)
        .accessibilityValue(muted ? "\(name), \(mutedText)" : name)
        .help(help)
        .animation(.easeInOut(duration: 0.2), value: muted)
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
