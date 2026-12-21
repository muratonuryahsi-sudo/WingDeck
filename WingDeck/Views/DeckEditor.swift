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
        .buttonStyle(.dialog)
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
                    .buttonStyle(.dialogProminent)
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
                    .buttonStyle(.dialogProminent)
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
                Button("Verschieben") { move(to: groupName) }.buttonStyle(.dialogProminent)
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

    private struct Slot: Hashable {
        let group: String
        let position: Int
        let index: Int?
    }

    private struct Frames: PreferenceKey {
        static let defaultValue: [Slot: CGRect] = [:]
        static func reduce(value: inout [Slot: CGRect], nextValue: () -> [Slot: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    private struct Drag {
        let source: Int
        let point: CGPoint
    }

    @State private var frames: [Slot: CGRect] = [:]
    @GestureState private var drag: Drag?
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0

    private func destination(_ point: CGPoint, size: CGSize) -> Slot? {
        guard CGRect(origin: .zero, size: size).contains(point) else { return nil }
        return frames.first { $0.value.insetBy(dx: -4, dy: -4).contains(point) }?.key
    }

    private func measure(_ slot: Slot) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(key: Frames.self, value: [slot: proxy.frame(in: .named("deckGrid"))])
        }
    }

    private func drop(_ source: Int, on slot: Slot) {
        guard draft.buttons.indices.contains(source) else { return }
        let sameGroup = draft.buttons[source].resolvedGroup == slot.group
        let position = slot.index == nil && sameGroup ? slot.position - 1 : slot.position
        withAnimation(DeckMotion.snappy) {
            selected = draft.place(source, in: slot.group, at: position)
        }
    }

    private var overview: some View {
        GeometryReader { proxy in
            let target = drag.flatMap { destination($0.point, size: proxy.size) }
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(groups, id: \.self) { group in
                            let indices = draft.positions(in: group)
                            let end = Slot(group: group, position: indices.count, index: nil)
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(group).font(.headline)
                                    Spacer()
                                    if target == end { Text("Am Ende einfügen").font(.caption) }
                                }
                                .padding(.horizontal, 6).frame(height: 22)
                                .background(target == end ? WidgetPalette.indigo.opacity(0.35) : .clear, in: .rect(cornerRadius: 6))
                                .background(measure(end))
                                ForEach(0..<((indices.count + 3) / 4), id: \.self) { row in
                                    HStack(spacing: 8) {
                                        ForEach(0..<4, id: \.self) { column in
                                            let position = row * 4 + column
                                            if position < indices.count {
                                                let index = indices[position]
                                                let slot = Slot(group: group, position: position, index: index)
                                                tile(index, slot: slot, targeted: target == slot, gridSize: proxy.size)
                                            } else {
                                                Color.clear.frame(maxWidth: .infinity)
                                            }
                                        }
                                    }.frame(height: 65)
                                }
                            }
                        }
                    }.padding(6)
                }
                .scrollPosition($scroll)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in offset = y }
                .onPreferenceChange(Frames.self) { frames = $0 }
                .onAppear { reader.scrollTo(selected) }
                .onChange(of: selected) { reader.scrollTo(selected) }
                .onChange(of: groups) { reader.scrollTo(selected) }
                .overlay {
                    if let drag, draft.buttons.indices.contains(drag.source) {
                        icon(draft.buttons[drag.source], size: 42)
                            .padding(9).background(.regularMaterial, in: .rect(cornerRadius: 15))
                            .shadow(radius: 8, y: 4).position(drag.point).allowsHitTesting(false)
                    }
                }
                .coordinateSpace(name: "deckGrid")
                .task(id: edge(height: proxy.size.height)) {
                    let step = edge(height: proxy.size.height)
                    guard step != 0 else { return }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .milliseconds(45)) } catch { return }
                        scroll.scrollTo(y: max(0, offset + step))
                    }
                }
            }
        }
    }

    private func edge(height: CGFloat) -> CGFloat {
        guard let y = drag?.point.y, (0...height).contains(y) else { return 0 }
        return y < 24 ? -9 : (y > height - 24 ? 9 : 0)
    }

    private func tile(_ index: Int, slot: Slot, targeted: Bool, gridSize: CGSize) -> some View {
        let button = draft.buttons[index]
        let active = drag?.source == index
        let highlight = targeted && !active
        return VStack(spacing: 5) {
            icon(button, size: 31)
            Text(button.title).font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 65)
        .background(highlight || selected == index ? WidgetPalette.indigo.opacity(0.18) : .white.opacity(0.05), in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(highlight || selected == index ? WidgetPalette.indigo : .white.opacity(0.06), lineWidth: highlight ? 2 : 1))
        .opacity(active ? 0.35 : 1)
        .background(measure(slot))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .named("deckGrid"))
            .updating($drag) { value, state, _ in state = Drag(source: index, point: value.location) }
            .onEnded { value in
                if let target = destination(value.location, size: gridSize) { drop(index, on: target) }
            })
        .onTapGesture { selected = index }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(button.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { selected = index }
        .accessibilityAdjustableAction { direction in
            let position = slot.position + (direction == .increment ? 1 : -1)
            selected = draft.place(index, in: slot.group, at: position)
        }
        .id(index)
    }

    private func icon(_ button: DeckButton, size: CGFloat) -> some View {
        Group {
            if let site = button.websiteLogo {
                WebsiteLogo(site: site, size: size)
            } else if let image = icons.image(for: button) {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: button.symbol ?? "square.grid.2x2")
                    .font(.system(size: size * 0.52, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86))
                    .frame(width: size, height: size)
                    .background(.white.opacity(0.13), in: Circle())
            }
        }.frame(width: size, height: size)
        .task(id: DeckIconLookup.cacheKey(for: button)) { icons.loadIfNeeded(for: button) }
    }

    @ViewBuilder private func inspector(_ button: DeckButton, index: Int) -> some View {
        icon(button, size: 42)
        VStack(alignment: .leading) {
            Text("Beschriftung").font(.headline)
            TextField("Name", text: Binding(get: { button.title }, set: { value in
                if draft.buttons.indices.contains(index) { draft.buttons[index].title = value }
            }))
            .textFieldStyle(.plain)
            .padding(.horizontal, 12).frame(height: 34)
            .background(.white.opacity(0.08), in: .rect(cornerRadius: 10))
        }
        VStack(alignment: .leading) {
            Text("Gruppe").font(.headline)
            Button { groupName = ""; moving = true } label: {
                HStack { Text(button.resolvedGroup).lineLimit(1); Spacer(); Image(systemName: "chevron.right") }
            }
        }
        Label("Zum Sortieren eine Taste an die gewünschte Stelle ziehen.", systemImage: "hand.draw")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        Divider()
        Button(role: .destructive) {
            draft.buttons.remove(at: index)
            selected = max(0, min(index, draft.buttons.count - 1))
            message = ""
        } label: { Label("Aus Deck entfernen", systemImage: "minus.circle") }
        .buttonStyle(.pressable).foregroundStyle(.red)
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
