import SwiftUI

nonisolated enum DeckDirectory {
    static func children(of root: URL) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isHiddenKey]
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys),
                                                          options: []).filter { url in
            guard !url.lastPathComponent.hasPrefix("."), let info = try? url.resourceValues(forKeys: keys) else { return false }
            // Safari ist unter /Applications als Link auf das Systemvolume installiert.
            // Zum Starten den stabilen Link behalten, nur das Ziel prüfen.
            if info.isSymbolicLink == true {
                guard isApp(url) else { return false }
                let target = url.resolvingSymlinksInPath()
                return isApp(target) && (try? target.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            }
            guard info.isHidden != true, info.isDirectory == true else { return false }
            return info.isPackage != true || isApp(url)
        }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func isApp(_ url: URL) -> Bool { url.pathExtension.lowercased() == "app" }

    static func installedApplications() -> [URL] {
        let roots = [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/System/Applications"),
                     FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
                     URL(fileURLWithPath: "/System/Library/CoreServices/Applications")]
        let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        return applications(in: roots, extras: FileManager.default.fileExists(atPath: finder.path) ? [finder] : [])
    }

    static func applications(in roots: [URL], extras: [URL] = []) -> [URL] {
        var result: [String: URL] = [:]
        var pending = Array(roots.reversed())
        var visited = Set<String>()
        func collect(_ url: URL) {
            let path = url.resolvingSymlinksInPath().path
            if result[path] == nil { result[path] = url }
        }
        while let root = pending.popLast() {
            guard visited.insert(root.resolvingSymlinksInPath().path).inserted else { continue }
            for item in (try? children(of: root)) ?? [] {
                if isApp(item) { collect(item) }
                else { pending.append(item) }
            }
        }
        extras.forEach { collect($0) }
        return result.values.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func button(_ url: URL) -> DeckButton {
        let app = isApp(url)
        let title = app ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
        return DeckButton(title: title, symbol: app ? "app" : "folder.fill",
                          action: app ? .app(url.path) : .open(url.path))
    }
}

struct DeckLibrary: View {
    private enum Section: String, CaseIterable {
        case apps = "Apps", folders = "Ordner", links = "Links", actions = "Aktionen"
    }
    let cancel: () -> Void
    let finish: ([DeckButton]) -> Void
    @State private var section = Section.apps
    @State private var query = ""
    @Environment(DeckIconProvider.self) private var icons
    @State private var webRequest: URL?
    @State private var searchFailed = false
    @State private var address = ""
    @State private var title = ""
    @State private var folder = FileManager.default.homeDirectoryForCurrentUser
    @State private var entries: [URL] = []
    @State private var apps: [URL] = []
    @State private var loading = false
    @State private var error: String?
    @Binding var pendingSelection: Bool
    @State private var chosen: [DeckButton] = []

    private var link: DeckButton? {
        guard var button = DeckConfig.webLink(address) else { return nil }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !name.isEmpty { button.title = name }
        return button
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { if webRequest != nil { webRequest = nil } else { cancel() } } label: { Label("Zurück", systemImage: "chevron.left") }
                Spacer()
                Text("Taste hinzufügen").font(.title3.bold())
                Spacer()
                Button("Hinzufügen (\(chosen.count + (link == nil ? 0 : 1)))") {
                    finish(chosen + [link].compactMap { $0 })
                }
                .buttonStyle(.borderedProminent)
                .disabled((chosen.isEmpty && link == nil) || (!address.isEmpty && link == nil))
            }
            Picker("Typ", selection: $section) {
                ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden()
            switch section {
            case .apps: appGrid
            case .folders: folderList
            case .links: linkForm
            case .actions: actionList
            }
            if section != .links && !address.isEmpty && link == nil {
                Text("Bitte unter Links eine gültige Webadresse eingeben.").foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: !chosen.isEmpty || !address.isEmpty || !title.isEmpty) { _, value in pendingSelection = value }
        .onChange(of: address) { searchFailed = false }
        .onChange(of: section) { query = ""; webRequest = nil }
    }

    private func toggle(_ button: DeckButton) {
        if let index = chosen.firstIndex(of: button) { chosen.remove(at: index) }
        else { chosen.append(button) }
    }

    private var appGrid: some View {
        VStack {
            TextField("App suchen", text: $query).textFieldStyle(.roundedBorder)
            let matches = apps.filter { query.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(query) }
            if apps.isEmpty && loading { ProgressView() }
            else if matches.isEmpty { Text("Keine Treffer. Unter Ordner kannst du weitere Apps auswählen.").foregroundStyle(.secondary) }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 8) {
                    ForEach(matches, id: \.self) { url in
                        let button = DeckDirectory.button(url)
                        let selected = chosen.contains(button)
                        Button { toggle(button) } label: {
                            VStack(spacing: 5) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().scaledToFit().frame(width: 40, height: 40)
                                Text(button.title).font(.caption).lineLimit(1).truncationMode(.middle)
                            }
                            .frame(maxWidth: .infinity, minHeight: 76)
                            .background(selected ? Color.accentColor.opacity(0.25) : .white.opacity(0.045), in: .rect(cornerRadius: 12))
                            .overlay(alignment: .topTrailing) {
                                if selected { Image(systemName: "checkmark.circle.fill").padding(5) }
                            }
                        }.buttonStyle(.pressable).help(url.path).accessibilityLabel(button.title)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }.task {
            guard apps.isEmpty else { return }
            loading = true
            let found = await Task.detached(priority: .userInitiated) { DeckDirectory.installedApplications() }.value
            guard !Task.isCancelled else { return }
            apps = found
            loading = false
        }
    }

    private var folderList: some View {
        VStack(spacing: 10) {
            HStack {
                Button { folder = FileManager.default.homeDirectoryForCurrentUser } label: { Image(systemName: "house") }
                    .accessibilityLabel("Benutzerordner")
                Button { folder = folder.deletingLastPathComponent() } label: { Image(systemName: "arrow.up") }
                    .disabled(folder.path == "/").accessibilityLabel("Übergeordneter Ordner")
                Text(folder.path).lineLimit(1).truncationMode(.head).help(folder.path)
                Spacer()
                selection(DeckDirectory.button(folder), label: "Diesen Ordner")
            }
            TextField("In diesem Ordner suchen", text: $query).textFieldStyle(.roundedBorder)
            if loading { ProgressView() }
            else if let error { Text(error).foregroundStyle(.orange) }
            else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(entries.filter { query.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(query) }, id: \.self) { item in
                            let button = DeckDirectory.button(item)
                            HStack {
                                Button {
                                    if DeckDirectory.isApp(item) { toggle(button) }
                                    else { folder = item }
                                } label: {
                                    HStack {
                                        Label(button.title, systemImage: button.symbol ?? "folder").lineLimit(1)
                                        Spacer()
                                        if !DeckDirectory.isApp(item) { Image(systemName: "chevron.right") }
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.pressable)
                                selection(button, label: "Auswählen")
                            }.padding(8).background(.white.opacity(0.045), in: .rect(cornerRadius: 9))
                        }
                    }
                }.id(folder)
            }
            Spacer(minLength: 0)
        }.task(id: folder) {
            let url = folder
            loading = true
            query = ""
            error = nil
            let items = await Task.detached(priority: .userInitiated) { try? DeckDirectory.children(of: url) }.value
            guard !Task.isCancelled else { return }
            entries = items ?? []
            if items == nil { error = "Ordner konnte nicht gelesen werden." }
            loading = false
        }
    }

    private func selection(_ button: DeckButton, label: String) -> some View {
        let selected = chosen.contains(button)
        return Button { toggle(button) } label: {
            Label(selected && section != .actions ? "Ausgewählt" : label, systemImage: selected ? "checkmark.circle.fill" : "plus")
        }.foregroundStyle(selected ? Color.accentColor : .primary)
    }

    private func actionTile(_ item: DeckButton) -> some View {
        let selected = chosen.contains(item)
        return Button { toggle(item) } label: {
            HStack(spacing: 9) {
                Image(systemName: item.symbol ?? "square.grid.2x2")
                    .foregroundStyle(Color.accentColor).frame(width: 24)
                Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: selected ? "checkmark.circle.fill" : "plus")
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 44)
            .background(selected ? Color.accentColor.opacity(0.2) : .white.opacity(0.055), in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable).accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var linkForm: some View {
        if let request = webRequest {
            HStack {
                Text("DuckDuckGo · Treffer antippen und Adresse prüfen").font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            DeckWebSearch(request: request) { url in
                title = ""
                address = url.absoluteString
                webRequest = nil
            } failed: {
                webRequest = nil
                searchFailed = true
            }
            .clipShape(.rect(cornerRadius: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            localLinks
        }
    }

    private var localLinks: some View {
        let matches = DeckWebsite.suggestions(address)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Website suchen oder Link einfügen", text: $address)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        if link == nil, matches.count == 1, let first = matches.first, !address.isEmpty { address = first.name }
                    }
                if !address.isEmpty {
                    Button { address = ""; title = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.pressable).accessibilityLabel("Suche löschen")
                }
                if let request = DeckSearch.query(address), !icons.isDemoMode, link == nil {
                    Button { searchFailed = false; webRequest = request } label: {
                        Label("Im Web suchen", systemImage: "globe")
                    }
                    .help("Suchbegriff an DuckDuckGo senden")
                }
                Button {
                    if let value = NSPasteboard.general.string(forType: .string) {
                        address = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: { Label("Einfügen", systemImage: "doc.on.clipboard") }
            }
            .padding(10).background(.white.opacity(0.07), in: .rect(cornerRadius: 12))

            if searchFailed {
                Text("Websuche nicht erreichbar. Erneut versuchen oder Link einfügen.").foregroundStyle(.orange)
            }
            if let resolved = DeckConfig.webLink(address), case .url(let url) = resolved.action {
                HStack(spacing: 12) {
                    if let site = resolved.websiteLogo {
                        WebsiteLogo(site: site, size: 36)
                    } else {
                        Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(WidgetPalette.cyan)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(resolved.title).font(.headline)
                        Text(url).font(.callout).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(url)
                    }
                    Spacer()
                    TextField("Eigener Name (optional)", text: $title).textFieldStyle(.roundedBorder).frame(width: 188)
                }
                .padding(12).background(WidgetPalette.cyan.opacity(0.09), in: .rect(cornerRadius: 12))
            }
            if matches.isEmpty && link == nil {
                Label(DeckSearch.query(address) != nil && !icons.isDemoMode
                      ? "Mit „Im Web suchen“ sendest du den Suchbegriff an DuckDuckGo."
                      : "Gib eine Domain ein oder füge einen Link ein.", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            } else if !matches.isEmpty {
                Text(address.isEmpty ? "Beliebte Websites" : "Vorschläge").font(.headline)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                        ForEach(matches) { site in
                            siteTile(site)
                        }
                    }
                }.id(address)
            }
            Spacer(minLength: 0)
        }
    }

    private func siteTile(_ site: DeckWebsite) -> some View {
        let selected = (DeckWebsite.named(address) ?? DeckWebsite.homepage(address))?.id == site.id
        return Button {
            address = site.name
            title = ""
        } label: {
            HStack(spacing: 9) {
                WebsiteLogo(site: site, size: 32)
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor).offset(x: 4, y: 3)
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(site.name).font(.system(size: 13, weight: .semibold))
                    Text(site.host).font(.caption).foregroundStyle(.secondary)
                }.lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? WidgetPalette.cyan.opacity(0.13) : Color.white.opacity(0.055), in: .rect(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable).accessibilityLabel(site.name).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actionList: some View {
        ScrollView {
            ForEach(["Medien", "System", "Licht", "Fokus"], id: \.self) { group in
                Text(group).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach(DeckConfig.default.buttons.filter { $0.resolvedGroup == group }, id: \.title) { item in
                        actionTile(item)
                    }
                }.padding(.bottom, 10)
            }
        }
    }
}
