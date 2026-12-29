import SwiftUI

struct LocalSitesSection: View {
    @Environment(\.widgetGrid) private var grid
    @Environment(ModalPresenter.self) private var modals
    @Environment(DisplayManager.self) private var displays
    @AppStorage("localSitesRoot") private var root = "~/workspace"
    let store: LocalSiteStore
    let active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let message = store.message {
                Text(message).foregroundStyle(WidgetPalette.orange)
            } else if store.sites.isEmpty {
                Text("Hier erscheinen Seiten aus .claude/launch.json und laufende HTML-Server im Suchordner.")
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
            ForEach(store.sites) { site in
                if site.id != store.sites.first?.id { Divider() }
                row(site, state: store.state(site))
            }
        }
        .padding(18)
        .frame(width: grid.contentWidth, alignment: .leading)
        .cardSurface(radius: grid.cornerRadius)
        .task(id: "\(active)-\(displays.isHidden)-\(store.revision)-\(root)") {
            guard active, !displays.isHidden else { return }
            try? await store.poll(path: root)
        }
    }

    private func row(_ site: LocalSite, state: LocalSite.State) -> some View {
        let layout = grid.orientation == .portrait
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 20))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                WidgetListRow(title: site.name, value: site.port.map { "Port \($0)" } ?? "Kein Port",
                              valueColor: WidgetPalette.cyan, showDivider: false)
                Text(site.folder).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(WidgetPalette.secondaryText).help(site.project)
                switch state {
                case .running(let item):
                    if store.canForce(item) {
                        Text("Läuft nach 5 s noch").foregroundStyle(WidgetPalette.orange)
                    } else {
                        Text(store.stopping(item) ? "Wird gestoppt …" : "Läuft").foregroundStyle(WidgetPalette.green)
                    }
                case .starting: Text("Startet …").foregroundStyle(WidgetPalette.cyan)
                case .stopped: Text("Gestoppt").foregroundStyle(WidgetPalette.secondaryText)
                case .occupied(let name): Text("Port belegt von \(name)").foregroundStyle(WidgetPalette.orange)
                case .error(let message): Text("Fehler · \(message)").foregroundStyle(WidgetPalette.red)
                }
            }
            .font(.system(size: 13))
            HStack(spacing: 8) {
                if case .running(let item) = state {
                    CapsuleButton(title: "Öffnen", symbol: "safari", isDisabled: store.demo) {
                        if let url = site.url { NSWorkspace.shared.open(url) }
                    }
                    let force = store.canForce(item)
                    CapsuleButton(title: force ? "Beenden erzwingen" : "Stoppen", symbol: "stop.fill",
                                  background: WidgetPalette.red.opacity(0.3),
                                  isDisabled: store.locked(site) || (store.stopping(item) && !force)) {
                        modals.siteStop = .init(site: site, listener: item, force: force)
                    }
                } else if let command = site.command {
                    CapsuleButton(title: "Starten", symbol: "play.fill", background: WidgetPalette.green.opacity(0.3),
                                  isDisabled: store.locked(site) || !canStart(state)) { store.start(site) }
                        .help(([command.executable] + command.arguments).joined(separator: " "))
                }
            }
        }
    }

    private func canStart(_ state: LocalSite.State) -> Bool {
        switch state {
        case .stopped, .error: true
        default: false
        }
    }
}
