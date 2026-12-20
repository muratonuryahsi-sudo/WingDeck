import SwiftUI

struct AudioDeviceControls: View {
    let isDemo: Bool
    let onError: (String) -> Void
    @State private var selections: [AudioRoute: AudioSelection] = [:]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                controls
            }
            .frame(minWidth: 480)
            VStack(spacing: 8) {
                controls
            }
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
        return Menu {
            ForEach(selection.devices) { device in
                Button {
                    guard !isDemo else { return }
                    if !AudioDevices.select(device.id, for: route) {
                        onError("„\(device.name)“ konnte nicht als \(title) gewählt werden.")
                    }
                    selections = AudioDevices.snapshot()
                } label: {
                    if selection.current == device.id {
                        Label(device.name, systemImage: "checkmark")
                    } else {
                        Text(device.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(route == .input ? WidgetPalette.cyan : WidgetPalette.green)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.caption).foregroundStyle(WidgetPalette.secondaryText)
                    Text(name).font(.headline).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").foregroundStyle(WidgetPalette.secondaryText)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(WidgetPalette.cardPlain, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .disabled(isDemo || selection.devices.isEmpty)
        .accessibilityLabel(title)
        .accessibilityValue(name)
        .help(name)
    }
}
