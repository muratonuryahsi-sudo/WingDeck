//
//  ActionsSection.swift
//  WingDeck
//
//  Abschnitt „Deck“: Now-Playing-Karte für Spotify und Gruppenkarten mit
//  echten App-/Favicon-Logos sowie runden Symbolflächen mit Live-Zuständen.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Die Gruppen bestimmen die Reihenfolge der Karten auf dem Deck.
nonisolated enum DeckArea: String, CaseIterable {
    case audio = "Audio"
    case apps = "Apps"
    case controls = "Steuerung"
    case shortcuts = "Shortcuts"

    static func area(for group: DeckButtonGroup) -> Self {
        switch group.name.lowercased() {
        case "apps": .apps
        case "medien", "system": .controls
        default: .shortcuts
        }
    }

    static func visible(in groups: [DeckButtonGroup]) -> [Self] {
        let occupied = Set(groups.map(area(for:)))
        return allCases.filter { $0 == .audio || occupied.contains($0) }
    }
}

/// Das Deck hat keinen Scrollbereich. Bei Platzmangel wird die gesamte Tafel
/// einschließlich ihrer Trefferflächen gleichmäßig verkleinert.
struct SinglePageDeck: View {
    @Environment(\.widgetGrid) private var grid
    @State private var measuredHeight: CGFloat = 0
    let runner: ActionRunner

    nonisolated static func scale(content: CGFloat, available: CGFloat) -> CGFloat {
        guard content > 0 else { return 1 }
        return min(1, max(0, available) / content)
    }

    var body: some View {
        GeometryReader { proxy in
            let factor = Self.scale(content: measuredHeight, available: proxy.size.height)
            ActionsSection(runner: runner, availableHeight: proxy.size.height)
                .frame(width: grid.contentWidth)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
                .scaleEffect(factor, anchor: .top)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
        }
    }
}

/// Gruppen teilen sich eine Zeile, solange für jede Taste mindestens 76 pt bleiben.
nonisolated struct DeckKeyLayout {
    static let spacing: CGFloat = 8
    static let minKeySize: CGFloat = 76
    static let padding: CGFloat = 16
    let grid: WidgetGrid
    var availableHeight: CGFloat = 0

    func columnCount(for group: DeckButtonGroup) -> Int {
        let count = group.buttons.count
        let tall = grid.orientation == .portrait && availableHeight >= 1450
        let limit = tall && DeckArea.area(for: group) == .apps ? min(4, columns) : columns
        let lines = max(1, (count + limit - 1) / limit)
        return max(1, (count + lines - 1) / lines)
    }

    var width: CGFloat { grid.contentWidth }
    var columns: Int {
        max(1, min(grid.orientation == .portrait ? 8 : 12,
                   Int((width - 2 * Self.padding + Self.spacing) / (Self.minKeySize + Self.spacing))))
    }

    func rows(_ groups: [DeckButtonGroup]) -> [[DeckButtonGroup]] {
        var result: [[DeckButtonGroup]] = []
        var row: [DeckButtonGroup] = []
        var occupied: CGFloat = 0
        for group in groups {
            let count = CGFloat(group.buttons.count)
            let required = count * (Self.minKeySize + Self.spacing) - Self.spacing + 2 * Self.padding
            let stack = grid.orientation == .portrait && count >= 4
            if !row.isEmpty, stack || occupied + required > width || row.count == grid.columns {
                result.append(row)
                row = []
                occupied = 0
            }
            row.append(group)
            occupied += required + grid.spacing
        }
        if !row.isEmpty { result.append(row) }
        return result
    }

    func groupWidth(_ group: DeckButtonGroup, in row: [DeckButtonGroup]) -> CGFloat {
        let available = width - grid.spacing * CGFloat(row.count - 1)
        let equal = available / CGFloat(row.count)
        let inset = 2 * Self.padding - Self.spacing
        let largest = row.map { $0.buttons.count }.max() ?? 0
        if equal >= CGFloat(largest) * (Self.minKeySize + Self.spacing) + inset { return equal }
        let total = row.reduce(0) { $0 + $1.buttons.count }
        let unit = (available - inset * CGFloat(row.count)) / CGFloat(max(1, total))
        return unit * CGFloat(group.buttons.count) + inset
    }
}

struct ActionsSection: View {
    @Environment(DeckConfigStore.self) private var store
    @Environment(AccessibilityPermission.self) private var accessibility
    @Environment(DeckLiveState.self) private var liveState
    @Environment(\.widgetGrid) private var grid

    let runner: ActionRunner
    var availableHeight: CGFloat = 0

    @State private var lastActionError: String?
    @State private var errorClearTask: Task<Void, Never>?

    var body: some View {
        let keyLayout = DeckKeyLayout(grid: grid, availableHeight: availableHeight)
        let groups = store.config.groupedButtons()

        let monitorGroup = groups.first { $0.name.lowercased() == "system" } ?? groups.first
        let rows = DeckArea.visible(in: groups).flatMap { area in
            keyLayout.rows(groups.filter { DeckArea.area(for: $0) == area })
        }
        let audioRows = liveState.spotify?.isRunning == true && !wideAudio ? 2 : 1
        let reserved = CGFloat(audioRows) * (grid.deckAudioHeight + grid.spacing)
        let lines = rows.reduce(0) { total, row in
            total + (row.map { group in
                let columns = keyLayout.columnCount(for: group)
                return (group.buttons.count + columns - 1) / columns
            }.max() ?? 1)
        }
        // Pro Karte Platz für Beschriftung, Innenabstand und Zwischenräume lassen.
        let overhead = CGFloat(rows.count) * (62 + grid.spacing) + CGFloat(lines - rows.count) * DeckKeyLayout.spacing
        let perKey = (availableHeight - reserved + grid.spacing - overhead) / CGFloat(max(1, lines))
        let keyHeight = min(max(80, perKey), min(160, grid.columnWidth * 0.48))
        let extraInset = min(32, max(0, perKey - keyHeight) / 2)

        VStack(alignment: .leading, spacing: grid.spacing) {
            if let error = store.error {
                WidgetSectionNotice(
                    symbol: "exclamationmark.triangle.fill",
                    color: WidgetPalette.orange,
                    text: error
                )
            }

            if !store.isDemoMode && store.config.needsAccessibility && !accessibility.isTrusted {
                AccessibilityHintCard()
            }

            audio
            ForEach(rows, id: \.first?.id) { row in
                HStack(alignment: .top, spacing: grid.spacing) {
                    ForEach(row) { group in
                        DeckGroupCard(group: group, showsDisplays: !store.isDemoMode && group.id == monitorGroup?.id, layout: keyLayout, keyHeight: keyHeight, extraInset: extraInset,
                                      runner: runner, onError: showActionError)
                            .frame(width: keyLayout.groupWidth(group, in: row))
                    }
                }
            }

            if groups.isEmpty {
                WidgetSectionNotice(symbol: "square.grid.2x2", color: WidgetPalette.secondaryText,
                                    text: "Keine Tasten in deck.json definiert.")
            }
        }
        // Fehler schweben als kompakter Hinweis über dem Deck und verschieben kein Layout.
        .overlay(alignment: .bottom) {
            if let actionError = lastActionError {
                DeckErrorToast(text: actionError) { dismissActionError() }
                    .padding(.bottom, 10)
                    .transition(.opacity.combined(with: .offset(y: 8)))
            }
        }
        .task(id: store.config.buttons) {
            await liveState.observeLights(store.config.buttons)
        }
        .onDisappear {
            errorClearTask?.cancel()
        }
    }

    private var wideAudio: Bool {
        grid.contentWidth >= 960 && grid.orientation == .landscape
    }

    @ViewBuilder private var audio: some View {
        if let spotify = liveState.spotify, spotify.isRunning {
            let layout = wideAudio ? AnyLayout(HStackLayout(spacing: grid.spacing)) : AnyLayout(VStackLayout(spacing: grid.spacing))
            layout {
                AudioDeviceControls(isDemo: store.isDemoMode, onError: showActionError)
                NowPlayingCard(spotify: spotify, artwork: liveState.spotifyArtwork,
                               runner: runner, onError: showActionError)
                    .frame(width: wideAudio ? grid.frame(for: .medium).width : nil)
            }
        } else {
            AudioDeviceControls(isDemo: store.isDemoMode, onError: showActionError)
        }
    }

    private func showActionError(_ message: String) {
        withAnimation(.easeOut(duration: 0.2)) {
            lastActionError = message
        }
        errorClearTask?.cancel()
        errorClearTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            dismissActionError()
        }
    }

    private func dismissActionError() {
        errorClearTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            lastActionError = nil
        }
    }

}

// MARK: - Fehlerhinweis

/// Kompakte, schwebende Fehlerkapsel. Antippen blendet sie sofort aus.
private struct DeckErrorToast: View {
    let text: String
    let onDismiss: () -> Void

    var body: some View {
        Button(action: onDismiss) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WidgetPalette.orange)
                Text(text)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(maxWidth: 520)
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Fehler: \(text)")
        .accessibilityHint("Tippen zum Ausblenden")
    }
}

// MARK: - Now-Playing-Karte (Spotify)

/// Breite Now-Playing-Karte ganz oben im Deck-Abschnitt, sichtbar solange Spotify läuft.
private struct NowPlayingCard: View {
    @Environment(\.widgetGrid) private var grid
    let spotify: SpotifyState
    let artwork: NSImage?
    let runner: ActionRunner
    let onError: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                artworkView
                trackMetadata
                Spacer(minLength: 0)
                transportControls
            }

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    artworkView
                    trackMetadata
                    Spacer(minLength: 0)
                }
                transportControls
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: grid.deckAudioHeight, alignment: .leading)
        .deckSurface(grid)
    }

    private var artworkView: some View {
        let artShape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Group {
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 34 / 255, green: 196 / 255, blue: 94 / 255),
                            Color(red: 18 / 255, green: 112 / 255, blue: 62 / 255),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: 54, height: 54)
        .clipShape(artShape)
        .overlay(artShape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
    }

    private var trackMetadata: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Circle()
                    .fill(spotify.isPlaying ? WidgetPalette.green : WidgetPalette.secondaryText)
                    .frame(width: 7, height: 7)
                Text(spotify.isPlaying ? "Spotify · Läuft" : "Spotify · Pausiert")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(spotify.isPlaying ? WidgetPalette.green : WidgetPalette.secondaryText)
                    .lineLimit(1)
            }

            Text(spotify.title)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)

            if !spotify.artist.isEmpty {
                Text(spotify.artist)
                    .font(.system(size: 14))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(minWidth: 120, alignment: .leading)
    }

    private var transportControls: some View {
        HStack(spacing: 10) {
            transportButton(symbol: "backward.fill", label: "Zurück", size: 38, primary: false, command: "previous")
            transportButton(
                symbol: spotify.isPlaying ? "pause.fill" : "play.fill",
                label: spotify.isPlaying ? "Pause" : "Wiedergabe",
                size: 44,
                primary: true,
                command: "playpause"
            )
            transportButton(symbol: "forward.fill", label: "Weiter", size: 38, primary: false, command: "next")
        }
    }

    private func transportButton(
        symbol: String,
        label: String,
        size: CGFloat,
        primary: Bool,
        command: String
    ) -> some View {
        Button {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            Task {
                do {
                    try await runner.run(.media(command))
                } catch {
                    onError(error.localizedDescription)
                }
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: primary ? 20 : 17, weight: .semibold))
                .foregroundStyle(primary ? .black : .white)
                .frame(width: size, height: size)
                .background(
                    primary ? Color.white.opacity(0.95) : Color.white.opacity(0.12),
                    in: Circle()
                )
                .overlay(
                    Circle().strokeBorder(Color.white.opacity(primary ? 0 : 0.12), lineWidth: 0.5)
                )
                .contentShape(Circle())
        }
        .buttonStyle(DeckKeyButtonStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - Gruppenkarte

/// Widget-Karte für eine Tastengruppe (z. B. Apps, Medien, System, Fokus, Links, Licht).
private struct DeckGroupCard: View {
    @Environment(\.widgetGrid) private var grid

    @Environment(ModalPresenter.self) private var modals
    let group: DeckButtonGroup
    let showsDisplays: Bool
    let layout: DeckKeyLayout
    let keyHeight: CGFloat
    let extraInset: CGFloat
    let runner: ActionRunner
    let onError: (String) -> Void

    var body: some View {
        let columnCount = layout.columnCount(for: group)
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: DeckKeyLayout.spacing), count: columnCount)
        // Statuszeile für die ganze Gruppe reservieren, damit Symbole einer Reihe auf gleicher Höhe stehen.
        let reservesStatus = group.buttons.contains(where: DeckKey.hasLiveState)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                WidgetLabel(title: group.name, symbol: Self.symbol(for: group.name))
                if showsDisplays {
                    Spacer(minLength: 0)
                    Button { modals.showMonitors = true } label: {
                        ViewThatFits(in: .horizontal) {
                            Label("Monitore", systemImage: "display.2")
                            Image(systemName: "display.2")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(WidgetPalette.cyan)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(WidgetPalette.cyan.opacity(0.13), in: Capsule())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Monitore einstellen")
                    .padding(.vertical, -7)
                }
            }

            LazyVGrid(columns: columns, spacing: DeckKeyLayout.spacing) {
                ForEach(Array(group.buttons.enumerated()), id: \.offset) { _, button in
                    DeckKey(button: button, size: keyHeight, reservesStatus: reservesStatus,
                            runner: runner, onError: onError)
                }
            }
        }
        .padding(DeckKeyLayout.padding)
        .padding(.vertical, extraInset)
        .deckSurface(grid)
    }

    private static func symbol(for groupName: String) -> String {
        switch groupName.lowercased() {
        case "apps": "square.grid.2x2.fill"
        case "medien": "play.rectangle.fill"
        case "system": "slider.horizontal.3"
        case "fokus": "timer"
        case "links": "globe"
        case "ordner": "folder.fill"
        case "licht": "lightbulb.fill"
        default: "square.grid.2x2.fill"
        }
    }
}

// MARK: - Stream-Deck-Taste

/// Einzelne Taste: echtes App-/Ordner-/Favicon-Icon oder runde Symbolfläche im Stil des
/// Kontrollzentrums. Live-Zustände (Mikro, Dunkelmodus, Spotify, Ausgabe stumm, Licht, Timer)
/// erscheinen als gefüllte Fläche plus Statuszeile, damit sie auch ohne Farbe eindeutig sind.
struct DeckKey: View {
    @Environment(DeckIconProvider.self) private var icons
    @Environment(DeckLiveState.self) private var liveState

    let button: DeckButton
    let size: CGFloat
    /// Platz für die Statuszeile auch dann reservieren, wenn diese Taste selbst keinen Status hat.
    var reservesStatus = false
    let runner: ActionRunner
    let onError: (String) -> Void

    private enum Feedback: Equatable {
        case none
        case running
        case success
        case failure
    }

    @State private var hovered = false
    @State private var feedback: Feedback = .none
    @State private var showsProgress = false
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        let activeTimer = liveState.timer(for: button)
        let loadedIcon = icons.image(for: button)
        let cacheKey = DeckIconLookup.cacheKey(for: button)
        let visual = currentVisual(activeTimer: activeTimer)

        Button {
            startTrigger()
        } label: {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Group {
                    if let activeTimer {
                        timerContent(activeTimer, visual: visual)
                    } else if let loadedIcon {
                        realIconContent(loadedIcon)
                    } else {
                        symbolCircle(visual)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    feedbackBadge
                        .offset(x: 4, y: -4)
                }
                .padding(.bottom, max(4, size * 0.05))

                Text(displayTitle)
                    .font(.system(size: labelFontSize, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .truncationMode(.tail)
                    .padding(.horizontal, 4)

                if visual.status != nil || reservesStatus {
                    // Ohne Status bleibt die Zeile leer, damit die Reihe ruhig steht.
                    Text(visual.status ?? " ")
                        .font(.system(size: statusFontSize, weight: visual.mode == .active ? .semibold : .regular))
                        .foregroundStyle(Color.white.opacity(visual.mode == .active ? 0.85 : 0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 4)
                        .padding(.top, 1)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: size)
            .brightness(hovered ? 0.06 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(DeckKeyButtonStyle())
        .onHover { hovered = $0 }
        .help(helpText)
        .accessibilityLabel(displayTitle)
        .accessibilityValue(visual.status ?? "")
        .accessibilityAddTraits(visual.mode == .active ? .isSelected : [])
        .animation(.easeOut(duration: 0.18), value: feedback)
        .animation(.easeOut(duration: 0.18), value: showsProgress)
        .animation(.easeInOut(duration: 0.2), value: visual.mode)
        .task(id: cacheKey) {
            icons.loadIfNeeded(for: button)
        }
        .onDisappear {
            feedbackTask?.cancel()
            feedback = .none
            showsProgress = false
        }
    }

    // MARK: - Inhalts-Varianten

    private var labelFontSize: CGFloat {
        13
    }

    private var statusFontSize: CGFloat {
        11
    }

    /// Durchmesser der runden Symbolfläche: 40 pt bei 80 pt Tastenhöhe, höchstens 64 pt.
    private var circleDiameter: CGFloat {
        let reserved: CGFloat = reservesStatus ? 34 : 20
        return min(64, max(34, min(size * 0.5, size - reserved - 8)))
    }

    private var isFavicon: Bool {
        if case .url = button.action, button.icon == nil { return true }
        return false
    }

    private func realIconContent(_ image: NSImage) -> some View {
        // Echte Icons randlos, etwas größer als die Symbolflächen, da App-Icons eigenen Innenrand haben.
        let iconDimension = min(82, size * 0.60)

        return Image(nsImage: image)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: iconDimension, height: iconDimension)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: isFavicon ? iconDimension * 0.22 : 0,
                    style: .continuous
                )
            )
            .opacity(showsProgress ? 0.55 : 1)
    }

    /// Runde Symbolfläche: aktiv kräftig gefüllt, inaktiv neutral, Einmalaktion dezent getönt.
    private func symbolCircle(_ visual: KeyVisual) -> some View {
        let diameter = circleDiameter
        let fill: Color
        let glyph: Color
        switch visual.mode {
        case .active:
            fill = visual.fill
            glyph = visual.prefersDarkGlyph ? Color.black.opacity(0.78) : .white
        case .inactive:
            fill = Color.white.opacity(0.13)
            glyph = Color.white.opacity(0.86)
        case .action:
            fill = visual.tint.opacity(0.22)
            glyph = visual.tint.mix(with: .white, by: 0.3)
        }

        return ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(Color.white.opacity(visual.mode == .active ? 0.22 : 0.08), lineWidth: 0.5)
            if showsProgress {
                ProgressView()
                    .controlSize(.small)
                    .tint(glyph)
                    .environment(\.colorScheme, .dark)
            } else {
                Image(systemName: visual.symbol)
                    .font(.system(size: diameter * 0.42, weight: .semibold))
                    .foregroundStyle(glyph)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: visual.mode == .active ? visual.fill.opacity(0.35) : .clear, radius: 8, y: 2)
    }

    private func timerContent(_ timer: ActiveDeckTimer, visual: KeyVisual) -> some View {
        let ringSize = circleDiameter
        let accent = visual.fill

        return TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = timer.remainingSeconds(at: context.date)
            let fraction = timer.remainingFraction(at: context.date)

            ZStack {
                Circle()
                    .stroke(accent.opacity(0.24), lineWidth: max(4, ringSize * 0.10))
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(accent, style: StrokeStyle(lineWidth: max(4, ringSize * 0.10), lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(DeckTimerFormat.remaining(remaining))
                    .font(.system(size: max(11, ringSize * 0.26), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
            }
            .frame(width: ringSize, height: ringSize)
        }
    }

    // MARK: - Live-Zustand & Farben

    /// Darstellung einer Taste: Symbol, Farbe, Modus und Statustext.
    private struct KeyVisual {
        enum Mode: Equatable {
            /// Einmalaktion ohne Zustand (z. B. Weiter, Bildschirmfoto).
            case action
            /// Zustand ist eingeschaltet bzw. trifft zu: kräftig gefüllt.
            case active
            /// Zustand ist ausgeschaltet: neutral und dezent.
            case inactive
        }

        var symbol: String
        /// Heller Ton für Symbol und dezente Flächen.
        var tint: Color
        /// Kräftige Füllung im aktiven Zustand.
        var fill: Color
        var mode: Mode = .action
        var status: String? = nil
        var prefersDarkGlyph = false
    }

    /// Ob die Taste einen dauerhaft angezeigten Live-Zustand hat (bestimmt nur das Layout, nicht den Wert).
    nonisolated static func hasLiveState(_ button: DeckButton) -> Bool {
        switch button.action {
        case .system(let value):
            let command = SystemCommand(parsing: value)
            return command == .micmute || command == .darkmode
        case .media(let value):
            let command = MediaCommand(parsing: value)
            return command == .playpause || command == .mute
        case .timer:
            return true
        case .govee(let value, _):
            switch GoveeCommand(parsing: value) {
            case .turn, .toggle: return true
            default: return false
            }
        case .app, .open, .url, .shortcut, .script, .keys:
            return false
        }
    }

    private func currentVisual(activeTimer: ActiveDeckTimer?) -> KeyVisual {
        switch button.action {
        case .system(let value):
            switch SystemCommand(parsing: value) {
            case .micmute:
                // Bezieht sich nur auf das macOS-Standardmikrofon.
                return liveState.isMicMuted
                    ? Self.makeVisual("mic.slash.fill", color: "red", mode: .active, status: "Stumm")
                    : Self.makeVisual("mic.fill", color: button.color ?? "green", mode: .inactive, status: liveState.inputMute == nil ? "Stummschalten" : "Offen")
            case .darkmode:
                return liveState.isDarkMode
                    ? Self.makeVisual("moon.fill", color: button.color ?? "indigo", mode: .active, status: "Dunkel")
                    : Self.makeVisual("sun.max.fill", color: button.color ?? "indigo", mode: .inactive, status: "Hell")
            case .lock:
                return Self.makeVisual(button.symbol ?? "lock.fill", color: button.color ?? "blue")
            case .displaysleep:
                return Self.makeVisual(button.symbol ?? "display", color: button.color ?? "gray")
            case .screenshot:
                return Self.makeVisual(button.symbol ?? "camera.viewfinder", color: button.color ?? "pink")
            case nil:
                return Self.makeVisual(button.symbol ?? "gearshape.fill", color: button.color)
            }

        case .media(let value):
            let color = button.color ?? "purple"
            switch MediaCommand(parsing: value) {
            case .playpause:
                if let spotify = liveState.spotify, spotify.isRunning {
                    return spotify.isPlaying
                        ? Self.makeVisual("pause.fill", color: button.color ?? "green", mode: .active, status: "Läuft")
                        : Self.makeVisual("play.fill", color: button.color ?? "green", mode: .inactive, status: "Pausiert")
                }
            case .mute:
                if let muted = liveState.isOutputMuted {
                    return muted
                        ? Self.makeVisual("speaker.slash.fill", color: "red", mode: .active, status: "Ton aus")
                        : Self.makeVisual("speaker.wave.2.fill", color: color, mode: .inactive, status: "Ton an")
                }
            default:
                break
            }
            return Self.makeVisual(button.symbol ?? Self.defaultMediaSymbol(value), color: color)

        case .url:
            return Self.makeVisual(button.symbol ?? "globe", color: button.color ?? "blue")

        case .open:
            return Self.makeVisual(button.symbol ?? "folder.fill", color: button.color ?? "teal")

        case .app:
            return Self.makeVisual(button.symbol ?? "app.fill", color: button.color ?? "blue")

        case .timer:
            let color = button.color ?? "orange"
            if activeTimer != nil {
                return Self.makeVisual(button.symbol ?? "timer", color: color, mode: .active, status: "Läuft")
            }
            return Self.makeVisual(button.symbol ?? "timer", color: color, mode: .inactive, status: "Bereit")

        case .govee(let value, _):
            let color = button.color ?? "yellow"
            let symbol = button.symbol ?? "lightbulb.fill"
            let power = liveState.lightPower(for: button)
            switch GoveeCommand(parsing: value) {
            case .turn(let on):
                // Die Taste, die dem aktuellen Lampenzustand entspricht, ist hervorgehoben.
                guard let power else {
                    return Self.makeVisual(on ? symbol : (button.symbol ?? "lightbulb.slash"), color: color,
                                           mode: .inactive, status: "Unbekannt")
                }
                let matches = power == on
                return Self.makeVisual(on ? symbol : (button.symbol ?? "lightbulb.slash"), color: color,
                                       mode: matches ? .active : .inactive,
                                       status: matches ? "Aktuell" : nil)
            case .toggle:
                guard let power else {
                    return Self.makeVisual(symbol, color: color, mode: .inactive, status: "Unbekannt")
                }
                return Self.makeVisual(symbol, color: color, mode: power ? .active : .inactive,
                                       status: power ? "An" : "Aus")
            default:
                return Self.makeVisual(symbol, color: color)
            }

        case .shortcut, .script, .keys:
            return Self.makeVisual(button.symbol ?? "square.grid.2x2.fill", color: button.color)
        }
    }

    private static func makeVisual(_ symbol: String, color: String?, mode: KeyVisual.Mode = .action,
                                   status: String? = nil) -> KeyVisual {
        let name = color?.lowercased()
        return KeyVisual(symbol: symbol, tint: symbolColor(for: name), fill: fillColor(for: name), mode: mode,
                         status: status, prefersDarkGlyph: name == "yellow" || name == "orange")
    }

    /// Die Standardbeschriftungen benennen das Gerät, der Zustand steht darunter.
    private var displayTitle: String {
        switch button.action {
        case .system(let value) where SystemCommand(parsing: value) == .micmute && button.title == "Mikro stumm":
            return "Mikrofon"
        case .media(let value) where MediaCommand(parsing: value) == .mute && button.title == "Stumm":
            return "Ausgabe"
        default: return button.title
        }
    }

    private var helpText: String {
        if case .system(let value) = button.action, SystemCommand(parsing: value) == .micmute {
            return "\(button.title): schaltet das macOS-Standardmikrofon stumm. Fehlt die Gerätesteuerung, "
                + "wechselt WingDeck auf das stumme interne Mikrofon und beim zweiten Tippen zurück. "
                + "Apps mit fest gewähltem Mikrofon sind davon nicht betroffen."
        }
        return button.title
    }

    /// Kleines Zeichen oben rechts am Symbol: kurzes Häkchen nach Einmalaktionen, Dreieck nach Fehlern.
    @ViewBuilder
    private var feedbackBadge: some View {
        switch feedback {
        case .success where !Self.hasLiveState(button):
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, WidgetPalette.green)
                .background(Circle().fill(Color.black.opacity(0.55)).padding(1))
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        case .failure:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, WidgetPalette.orange)
                .background(Circle().fill(Color.black.opacity(0.55)).padding(1))
                .transition(.opacity)
        default:
            EmptyView()
        }
    }

    // MARK: - Auslösen & Feedback

    /// Führt die Aktion sofort aus, ohne künstliche Verzögerung (wichtig für das Mikrofon).
    private func startTrigger() {
        guard feedback != .running else { return }
        feedbackTask?.cancel()
        feedback = .running
        feedbackTask = Task { await trigger() }
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    private func trigger() async {
        // Ladeanzeige erst, wenn die Aktion spürbar dauert, damit schnelle Tasten nicht flackern.
        let progressTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            showsProgress = true
        }
        defer {
            progressTask.cancel()
            showsProgress = false
        }
        do {
            try await runner.run(button)
            guard !Task.isCancelled else { return }
            progressTask.cancel()
            showsProgress = false
            feedback = .success
            try? await Task.sleep(for: .milliseconds(700))
        } catch {
            guard !Task.isCancelled else { return }
            progressTask.cancel()
            showsProgress = false
            onError("\(button.title): \(error.localizedDescription)")
            feedback = .failure
            try? await Task.sleep(for: .seconds(2))
        }
        guard !Task.isCancelled else { return }
        feedback = .none
    }

    // MARK: - Farbverläufe

    private static func defaultMediaSymbol(_ value: String) -> String {
        switch MediaCommand(parsing: value) {
        case .playpause: "playpause.fill"
        case .next: "forward.fill"
        case .previous: "backward.fill"
        case .volumeup: "speaker.wave.3.fill"
        case .volumedown: "speaker.wave.1.fill"
        case .mute: "speaker.slash.fill"
        case nil: "music.note"
        }
    }

    /// Kräftige Füllfarben für aktive Symbolflächen, angelehnt an das Kontrollzentrum.
    private static func fillColor(for name: String?) -> Color {
        switch name?.lowercased() {
        case "blue": WidgetPalette.blue
        case "green": WidgetPalette.green
        case "orange": WidgetPalette.orange
        case "yellow": .init(red: 1, green: 0.80, blue: 0.0)
        case "red": WidgetPalette.red
        case "pink": .init(red: 1, green: 0.22, blue: 0.37)
        case "purple": WidgetPalette.purple
        case "indigo": WidgetPalette.indigo
        case "teal": .init(red: 0.19, green: 0.69, blue: 0.78)
        default: .init(white: 0.45)
        }
    }

    /// Hellere Töne für Symbole und dezente Flächen von Einmalaktionen.
    private static func symbolColor(for name: String?) -> Color {
        switch name?.lowercased() {
        case "indigo": .init(red: 0.55, green: 0.54, blue: 1)
        case "blue": .init(red: 0.25, green: 0.61, blue: 1)
        case "green": .init(red: 0.30, green: 0.88, blue: 0.48)
        case "orange": .init(red: 1, green: 0.70, blue: 0.25)
        case "red": .init(red: 1, green: 0.41, blue: 0.38)
        case "purple": .init(red: 0.85, green: 0.56, blue: 1)
        case "pink": .init(red: 1, green: 0.39, blue: 0.51)
        case "teal": .init(red: 0.35, green: 0.78, blue: 0.98)
        case "yellow": .init(red: 0.96, green: 0.73, blue: 0.06)
        default: .gray
        }
    }
}

/// Drück-Feedback im Stream-Deck-Stil: kurzes Eindrücken auf 0,94 beim Berühren.
private struct DeckKeyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .brightness(configuration.isPressed ? 0.05 : 0)
            .animation(.easeOut(duration: 0.10), value: configuration.isPressed)
    }
}

// MARK: - Bedienungshilfen-Hinweis

/// Kompakter Hinweis im Apple-Stil, solange die Bedienungshilfen-Freigabe für Tasten- und Medientasten fehlt.
private struct AccessibilityHintCard: View {
    @Environment(AccessibilityPermission.self) private var accessibility
    @Environment(\.widgetGrid) private var grid

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: grid.cornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(WidgetPalette.orange)
                Text("Tastenkombinationen & Medientasten brauchen eine Freigabe")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("1. „Einstellungen öffnen“ tippen: Datenschutz & Sicherheit → Bedienungshilfen öffnet sich.")
                Text("2. Den Schalter bei **WingDeck** einschalten und mit Touch ID oder Passwort bestätigen.")
                Text("3. Fehlt WingDeck in der Liste: unten auf „+“ tippen und diese App wählen:")
                Text(accessibility.appPath)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(WidgetPalette.secondaryText)
                    .textSelection(.enabled)
                    .padding(.top, 2)
            }
            .font(.system(size: 13))
            .foregroundStyle(Color.white.opacity(0.88))
            .fixedSize(horizontal: false, vertical: true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    hintButtons
                }
                VStack(alignment: .leading, spacing: 8) {
                    hintButtons
                }
            }
            .padding(.top, 2)

            Text("Dieser Hinweis verschwindet automatisch, sobald die Freigabe aktiv ist.")
                .font(.system(size: 12))
                .foregroundStyle(WidgetPalette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(
            maxWidth: grid.contentWidth > 0 ? grid.contentWidth : .infinity,
            alignment: .leading
        )
        .background(
            ZStack {
                shape.fill(WidgetPalette.cardPlain)
                shape.fill(
                    LinearGradient(
                        colors: [WidgetPalette.orange.opacity(0.22), WidgetPalette.orange.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        )
        .overlay {
            shape.strokeBorder(WidgetPalette.orange.opacity(0.32), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var hintButtons: some View {
        CapsuleButton(
            title: "Einstellungen öffnen",
            symbol: "gearshape.fill",
            background: WidgetPalette.orange,
            foreground: .black
        ) {
            accessibility.openSettings()
        }
        CapsuleButton(
            title: "Im Finder zeigen",
            symbol: "folder",
            background: Color.white.opacity(0.14),
            foreground: .white
        ) {
            accessibility.revealAppInFinder()
        }
    }
}
