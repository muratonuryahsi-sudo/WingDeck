import SwiftUI

struct AudioDeviceControls: View {
    @Environment(\.widgetGrid) private var grid
    let isDemo: Bool
    let onError: (String) -> Void
    @State private var openRoute: AudioRoute?
    @State private var selections: [AudioRoute: AudioSelection] = [:]

    var body: some View {
        let layout = grid.contentWidth < 500 ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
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
            }
        }
    }

    @ViewBuilder private var controls: some View {
        menu(.input, title: "Mikrofon", symbol: "mic.fill")
        menu(.output, title: "Ausgabe", symbol: "speaker.wave.2.fill")
    }

    private func menu(_ route: AudioRoute, title: String, symbol: String) -> some View {
        let selection = selections[route] ?? AudioSelection()
        let name = selection.selected?.name ?? (selection.devices.isEmpty ? "Kein Gerät" : "Bitte wählen")
        let tint = route == .input ? Color(red: 0.74, green: 0.63, blue: 1) : Color(red: 0.37, green: 0.91, blue: 0.92)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Button {
            openRoute = route
        } label: {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: symbol)
                        .font(.system(size: 19, weight: .semibold))
                        .frame(width: 38, height: 38)
                        .background(tint.opacity(0.16), in: Circle())
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(tint)
                HStack(spacing: 6) {
                    Text(name)
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down").font(.headline)
                }
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 116)
            .background {
                ZStack(alignment: .topTrailing) {
                    LinearGradient(colors: [tint.opacity(0.25), tint.opacity(0.065)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    AudioRibbon(isInput: route == .input, tint: tint)
                        .frame(height: 76)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(tint.opacity(0.26)))
            .contentShape(shape)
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
        .accessibilityValue(name)
        .help(name)
    }
}

/// Dekorative Linien, unabhängig vom Mikrofonpegel.
private struct AudioRibbon: View {
    let isInput: Bool
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let width = min(size.width * 0.54, size.width - 144)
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
