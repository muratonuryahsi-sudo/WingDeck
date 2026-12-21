import AppKit
import SwiftUI

struct MonitorChart: View {
    let name: String
    let close: () -> Void

    private func grey(_ level: Int) -> Color {
        let v = Double(level) / 255
        return Color(.sRGB, red: v, green: v, blue: v)
    }

    private func strip(_ colors: [Color]) -> some View {
        HStack(spacing: 0) {
            ForEach(colors.indices, id: \.self) { i in colors[i] }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "display")
                Text(name).font(.headline)
                Spacer()
                Button("Schließen", action: close).keyboardShortcut(.cancelAction)
            }
            strip([255, 188, 128].map(grey)).frame(height: 165)
            strip([0, 6, 12, 24, 48, 96, 128, 160, 192, 224, 240, 248, 255].map(grey))
            strip([0x633f32, 0x97644c, 0xc98d72, 0xf3cab2, 0xb44a45, 0xe7b958, 0x599b71, 0x4384bc].map {
                Color(.sRGB, red: Double($0 >> 16) / 255, green: Double(($0 >> 8) & 255) / 255, blue: Double($0 & 255) / 255)
            })
            Text("Vergleiche zuerst Weiß und Mittelgrau, dann die Farbtöne.").font(.callout)
        }
        .foregroundStyle(.white).padding(20).frame(width: 580, height: 390)
        .background(grey(58))
    }
}

@MainActor
final class ChartWindows {
    private var panels: [NSPanel] = []
    func show(ids: Set<String>) {
        close()
        for screen in NSScreen.screens {
            guard let uuid = screen.monitorUUID, ids.contains(uuid) else { continue }
            let frame = screen.visibleFrame
            let panel = NSPanel(contentRect: NSRect(x: frame.midX-290, y: frame.midY-195, width: 580, height: 390),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.isMovableByWindowBackground = true
            panel.hidesOnDeactivate = false
            panel.level = .floating
            panel.hasShadow = true
            panel.contentView = NSHostingView(rootView: MonitorChart(name: screen.localizedName) { [weak self] in self?.close() })
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    func close() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }
    var isOpen: Bool { !panels.isEmpty }
}
