import SwiftUI
import UniformTypeIdentifiers

struct DeckEditor: View {
    @Binding var edited: Bool
    @Environment(DeckConfigStore.self) private var store
    @Environment(DeckIconProvider.self) private var icons
    @State private var original = DeckConfig(buttons: [])
    @State private var draft = DeckConfig(buttons: [])
    @State private var selected = 0
    @State private var message = ""
    @State private var input = ""
    @State private var addingLink = false
    @State private var addingGroup = false

    private var groups: [String] {
        let all = draft.groupedButtons()
        return DeckArea.allCases.flatMap { area in
            all.filter { DeckArea.area(for: $0) == area }.map(\.name)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Deck bearbeiten").font(.title2.bold())
                Text("\(draft.buttons.count) Tasten").foregroundStyle(.secondary)
                Spacer()
                addMenu
            }
            HStack(spacing: 14) {
                overview
                VStack(alignment: .leading, spacing: 10) {
                    if draft.buttons.indices.contains(selected) {
                        inspector(draft.buttons[selected], index: selected)
                    } else {
                        Text("Wähle eine Taste aus oder füge eine neue hinzu.").foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(16).frame(width: 223)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 16))
            }.frame(height: 326)
            HStack {
                Text(store.error ?? (message.isEmpty && draft != original ? "Ungespeicherte Änderungen" : message)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                Spacer()
                Button(store.config == original ? "Verwerfen" : "Neu laden") { reset() }
                    .disabled(draft == original && store.config == original && message.isEmpty)
                Button("Speichern") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(original == draft || store.error != nil || store.isDemoMode ||
                              draft.buttons.contains { $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            }
        }
        .padding(14)
        .onChange(of: draft != original) { edited = draft != original }
        .onChange(of: draft) { if draft != original { message = "" } }
        .onAppear { if draft == original { reset() } }
        .onChange(of: store.config) { if draft == original && store.config != original { reset() } }
        .alert("Link hinzufügen", isPresented: $addingLink) {
            TextField("https://example.com", text: $input)
            Button("Abbrechen", role: .cancel) {}
            Button("Hinzufügen") {
                if let button = DeckConfig.webLink(input) { add(button) }
                else { message = "Bitte eine gültige Webadresse eingeben." }
            }
        }
        .alert("Neue Gruppe", isPresented: $addingGroup) {
            TextField("Gruppenname", text: $input)
            Button("Abbrechen", role: .cancel) {}
            Button("Verschieben") {
                if draft.buttons.indices.contains(selected) { selected = draft.assign(selected, to: input) }
            }
        }
    }

    private var overview: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(groups, id: \.self) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group).font(.headline).padding(.leading, 6)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                                ForEach(draft.positions(in: group), id: \.self) { i in
                                    let button = draft.buttons[i]
                                    Button { selected = i } label: {
                                        VStack(spacing: 5) {
                                            icon(button, size: 31)
                                            Text(button.title).font(.caption).lineLimit(1)
                                        }
                                        .frame(maxWidth: .infinity, minHeight: 65)
                                        .background(selected == i ? Color.accentColor.opacity(0.16) : .clear, in: .rect(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected == i ? Color.accentColor : .clear))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain).id(i)
                                    .accessibilityLabel(button.title)
                                }
                            }
                        }
                    }
                }.padding(6)
            }
            .frame(maxWidth: .infinity)
            .onChange(of: selected) { reader.scrollTo(selected) }
            .onChange(of: groups) { reader.scrollTo(selected) }
        }
    }

    private func icon(_ button: DeckButton, size: CGFloat) -> some View {
        Group {
            if let image = icons.image(for: button) {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: button.symbol ?? "square.grid.2x2")
                    .font(.system(size: size * 0.52, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: size, height: size)
                    .background(Color.accentColor.opacity(0.12), in: Circle())
            }
        }.frame(width: size, height: size)
        .task(id: DeckIconLookup.cacheKey(for: button)) { icons.loadIfNeeded(for: button) }
    }

    @ViewBuilder private func inspector(_ button: DeckButton, index: Int) -> some View {
        let indices = draft.positions(in: button.resolvedGroup)
        icon(button, size: 42)
        VStack(alignment: .leading) {
            Text("Beschriftung").font(.headline)
            TextField("Name", text: Binding(get: { button.title }, set: { value in
                if draft.buttons.indices.contains(index) { draft.buttons[index].title = value }
            })).textFieldStyle(.roundedBorder)
        }
        VStack(alignment: .leading) {
            Text("Gruppe").font(.headline)
            Menu(button.resolvedGroup) {
                ForEach(groups, id: \.self) { group in
                    Button(group) { selected = draft.assign(index, to: group) }
                }
                Divider()
                Button("Neue Gruppe …") { input = ""; addingGroup = true }
            }
        }
        HStack {
            Button { selected = draft.moveButton(index, by: -1) } label: { Image(systemName: "arrow.left") }
                .disabled(indices.first == index).accessibilityLabel("Nach links")
            Text("\((indices.firstIndex(of: index) ?? 0) + 1) von \(indices.count)").monospacedDigit().frame(maxWidth: .infinity)
            Button { selected = draft.moveButton(index, by: 1) } label: { Image(systemName: "arrow.right") }
                .disabled(indices.last == index).accessibilityLabel("Nach rechts")
        }
        Divider()
        Button(role: .destructive) {
            draft.buttons.remove(at: index)
            selected = max(0, min(index, draft.buttons.count - 1))
            message = ""
        } label: { Label("Aus Deck entfernen", systemImage: "minus.circle") }
        .buttonStyle(.plain).foregroundStyle(.red)
    }

    private var addMenu: some View {
        Menu {
            Button("App …") { choose(app: true) }
            Button("Ordner …") { choose(app: false) }
            Button("Link …") { input = ""; addingLink = true }
            Divider()
            ForEach(["Medien", "System", "Licht", "Fokus"], id: \.self) { group in
                Menu(group) {
                    ForEach(DeckConfig.default.buttons.filter { $0.resolvedGroup == group }, id: \.title) { button in
                        Button(button.title) { add(button) }
                    }
                }
            }
        } label: { Label("Taste hinzufügen", systemImage: "plus") }
        .fixedSize()
    }

    private func choose(app: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = !app
        panel.canChooseFiles = app
        panel.allowsMultipleSelection = true
        if app {
            panel.allowedContentTypes = [.applicationBundle]
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
        }
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            let title = app ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
            add(DeckButton(title: title, symbol: app ? "app" : "folder.fill",
                           action: app ? .app(url.path) : .open(url.path)))
        }
    }

    private func add(_ button: DeckButton) {
        draft.buttons.append(button)
        selected = draft.buttons.count - 1
        message = ""
    }

    private func reset() {
        original = store.config
        draft = original
        selected = 0
        message = ""
    }

    private func save() {
        do {
            try store.save(draft, replacing: original)
            original = draft
            message = "Deck gespeichert"
        } catch { message = error.localizedDescription }
    }
}
