import SwiftUI

struct DeckEditor: View {
    @Binding var edited: Bool
    @Environment(DeckConfigStore.self) private var store
    @Environment(DeckIconProvider.self) private var icons
    @State private var original = DeckConfig(buttons: [])
    @State private var draft = DeckConfig(buttons: [])
    @State private var selected = 0
    @State private var message = ""
    @State private var adding = false
    @State private var pendingSelection = false
    @State private var groupName = ""
    @State private var moving = false

    private var groups: [String] {
        let all = draft.groupedButtons()
        return DeckArea.allCases.flatMap { area in
            all.filter { DeckArea.area(for: $0) == area }.map(\.name)
        }
    }

    var body: some View {
        Group {
            if adding {
                DeckLibrary(cancel: { pendingSelection = false; adding = false }, finish: { buttons in
                    draft.buttons.append(contentsOf: buttons)
                    selected = max(0, draft.buttons.count - 1)
                    pendingSelection = false
                    adding = false
                }, pendingSelection: $pendingSelection)
            } else if moving {
                groupPicker
            } else {
                editor
            }
        }
        .padding(14)
        .onChange(of: draft != original || pendingSelection) { edited = draft != original || pendingSelection }
        .onChange(of: draft) { if draft != original { message = "" } }
        .onAppear { if draft == original { reset() } }
        .onChange(of: store.config) { if draft == original && store.config != original && !moving && !adding { reset() } }
    }

    private var editor: some View {
        VStack(spacing: 14) {
            HStack {
                Text("Deck bearbeiten").font(.title2.bold())
                Text("\(draft.buttons.count) Tasten").foregroundStyle(.secondary)
                Spacer()
                Button { adding = true } label: { Label("Taste hinzufügen", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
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
    }

    private var groupPicker: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Taste verschieben").font(.title2.bold())
                Spacer()
                Button("Zurück") { moving = false }
            }
            HStack {
                TextField("Neue Gruppe", text: $groupName).textFieldStyle(.roundedBorder)
                    .onSubmit { move(to: groupName) }
                Button("Verschieben") { move(to: groupName) }.buttonStyle(.borderedProminent)
                    .disabled(groupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 10) {
                    ForEach(groups, id: \.self) { name in
                        Button { move(to: name) } label: {
                            Label(name, systemImage: "square.grid.2x2").frame(maxWidth: .infinity, minHeight: 40)
                        }
                    }
                }
            }
        }
    }

    private func move(to name: String) {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        selected = draft.assign(selected, to: name)
        moving = false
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
            .onAppear { reader.scrollTo(selected) }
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
            Button { groupName = ""; moving = true } label: {
                HStack { Text(button.resolvedGroup).lineLimit(1); Spacer(); Image(systemName: "chevron.right") }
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
