//
//  ActionsSection.swift
//  WingDeck
//
//  Abschnitt „Deck“: Now-Playing-Karte für Spotify und Gruppenkarten mit
//  quadratischen Stream-Deck-Tasten, echten App-/Favicon-Logos und Live-Zuständen.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Die Sprungziele der Deck-Seite richten sich nach den tatsächlich belegten Gruppen.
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

struct DeckAreaPositions: PreferenceKey {
    static let defaultValue: [DeckArea: CGFloat] = [:]
    static func reduce(value: inout [DeckArea: CGFloat], nextValue: () -> [DeckArea: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Gruppen teilen sich eine Zeile, solange für jede Taste mindestens 76 pt bleiben.
nonisolated struct DeckKeyLayout {
    static let spacing: CGFloat = 8
    static let minKeySize: CGFloat = 76
    static let padding: CGFloat = 16
    let grid: WidgetGrid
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

    @State private var lastActionError: String?
    @State private var errorClearTask: Task<Void, Never>?

    var body: some View {
        let keyLayout = DeckKeyLayout(grid: grid)
        let groups = store.config.groupedButtons()

        VStack(alignment: .leading, spacing: 28) {
            if let error = store.error {
                WidgetSectionNotice(
                    symbol: "exclamationmark.triangle.fill",
                    color: WidgetPalette.orange,
                    text: error
                )
            }

            if let actionError = lastActionError {
                WidgetSectionNotice(
                    symbol: "exclamationmark.triangle.fill",
                    color: WidgetPalette.red,
                    text: actionError
                )
            }

            if !store.isDemoMode && store.config.needsAccessibility && !accessibility.isTrusted {
                AccessibilityHintCard()
            }

            ForEach(DeckArea.visible(in: groups), id: \.self) { area in
                let subset = groups.filter { DeckArea.area(for: $0) == area }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: area == .shortcuts ? "Schnellzugriff" : area.rawValue,
                                  subtitle: subtitle(for: area, groups: subset))
                    if area == .audio {
                        audio
                    } else {
                        VStack(alignment: .leading, spacing: grid.spacing) {
                            ForEach(keyLayout.rows(subset), id: \.first?.id) { row in
                                HStack(alignment: .top, spacing: grid.spacing) {
                                    ForEach(row) { group in
                                        DeckGroupCard(group: group, layout: keyLayout, runner: runner, onError: showActionError)
                                            .frame(width: keyLayout.groupWidth(group, in: row))
                                    }
                                }
                            }
                        }
                    }
                }
                .id(area)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: DeckAreaPositions.self,
                            value: [area: proxy.frame(in: .scrollView).minY])
                    }
                }
            }

            if groups.isEmpty {
                WidgetSectionNotice(symbol: "square.grid.2x2", color: WidgetPalette.secondaryText,
                                    text: "Keine Tasten in deck.json definiert.")
            }

            footerControls
        }
        .onDisappear {
            errorClearTask?.cancel()
        }
    }

    private func subtitle(for area: DeckArea, groups: [DeckButtonGroup]) -> String? {
        let count = groups.reduce(0) { $0 + $1.buttons.count }
        switch area {
        case .audio: return "Ein- und Ausgabe"
        case .apps: return "\(count)"
        default: return count == 1 ? "1 Taste" : "\(count) Tasten"
        }
    }

    @ViewBuilder private var audio: some View {
        if let spotify = liveState.spotify, spotify.isRunning {
            let wide = grid.contentWidth >= 960 && grid.orientation == .landscape
            let layout = wide ? AnyLayout(HStackLayout(spacing: grid.spacing)) : AnyLayout(VStackLayout(spacing: grid.spacing))
            layout {
                AudioDeviceControls(isDemo: store.isDemoMode, onError: showActionError)
                NowPlayingCard(spotify: spotify, artwork: liveState.spotifyArtwork,
                               runner: runner, onError: showActionError)
                    .frame(width: wide ? grid.frame(for: .medium).width : nil)
            }
        } else {
            AudioDeviceControls(isDemo: store.isDemoMode, onError: showActionError)
        }
    }

    private func showActionError(_ message: String) {
        lastActionError = message
        errorClearTask?.cancel()
        errorClearTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            lastActionError = nil
        }
    }

    @ViewBuilder
    private var footerControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                footerButtons
            }
            VStack(alignment: .leading, spacing: 8) {
                footerButtons
            }
        }
    }

    @ViewBuilder
    private var footerButtons: some View {
        CapsuleButton(
            title: "Deck bearbeiten",
            symbol: "square.and.pencil",
            background: Color.white.opacity(0.10),
            foreground: Color.white.opacity(0.82),
            isDisabled: store.isDemoMode
        ) {
            guard !store.isDemoMode else { return }
            NSWorkspace.shared.open(store.fileURL)
        }

        CapsuleButton(
            title: "Neu laden",
            symbol: "arrow.clockwise",
            background: Color.white.opacity(0.10),
            foreground: Color.white.opacity(0.82)
        ) {
            store.load()
        }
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

    let group: DeckButtonGroup
    let layout: DeckKeyLayout
    let runner: ActionRunner
    let onError: (String) -> Void

    var body: some View {
        let count = group.buttons.count
        let rows = max(1, (count + layout.columns - 1) / layout.columns)
        let columnCount = (count + rows - 1) / rows
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: DeckKeyLayout.spacing), count: columnCount)
        VStack(alignment: .leading, spacing: 10) {
            if DeckArea.area(for: group) != .apps {
                WidgetLabel(title: group.name, symbol: Self.symbol(for: group.name))
            }

            LazyVGrid(columns: columns, spacing: DeckKeyLayout.spacing) {
                ForEach(Array(group.buttons.enumerated()), id: \.offset) { _, button in
                    DeckKey(button: button, size: keyHeight,
                            runner: runner, onError: onError)
                }
            }
        }
        .padding(DeckKeyLayout.padding)
        .deckSurface(grid)
    }

    private var keyHeight: CGFloat {
        min(108, max(80, grid.columnWidth * 0.32))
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

/// Einzelne Taste im Stream-Deck-Stil mit echtem Icon oder System-Symbol,
/// Live-Zustand (Dunkelmodus, Mikro stumm, Timer, Spotify Play/Pause) und Ausführungs-Feedback.
struct DeckKey: View {
    @Environment(DeckIconProvider.self) private var icons
    @Environment(DeckLiveState.self) private var liveState

    let button: DeckButton
    let size: CGFloat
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
    @State private var errorPulse = false
    @State private var pressFlash = false
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        let radius = (size * 0.18).rounded()
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let activeTimer = liveState.timer(for: button)
        let loadedIcon = icons.image(for: button)
        let cacheKey = DeckIconLookup.cacheKey(for: button)

        Button {
            startTrigger()
        } label: {
            ZStack {
                shape.fill(Color.white.opacity(hovered ? 0.12 : (loadedIcon == nil ? 0.055 : 0)))
                if loadedIcon == nil {
                    shape.fill(LinearGradient(colors: [symbolAppearance.tint.opacity(0.055), .clear],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }

                // Dezente Hervorhebung bei aktivem Live-Zustand (z. B. Mikro stumm oder laufender Timer).
                if let activeTint = liveHighlightColor(activeTimer: activeTimer) {
                    shape.fill(activeTint.opacity(0.16))
                }

                // Kurzer weißer Blitz beim Antippen.
                if pressFlash {
                    shape.fill(Color.white.opacity(0.14))
                }

                // Rotes Pulsieren bei Fehler.
                if feedback == .failure {
                    shape.fill(WidgetPalette.red.opacity(errorPulse ? 0.34 : 0.14))
                }

                // Tasteninhalt: Icon/Ring in der Mitte + kleine Beschriftung darunter.
                VStack(spacing: max(3, size * 0.04)) {
                    Spacer(minLength: 0)
                    if let activeTimer {
                        timerContent(activeTimer)
                    } else if let loadedIcon {
                        realIconContent(loadedIcon)
                    } else {
                        symbolBadgeContent
                    }

                    Text(button.title)
                        .font(.system(size: labelFontSize, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .truncationMode(.tail)
                        .padding(.horizontal, 6)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .frame(height: size)

                // Status-Indikator oben rechts (Spinner, grünes Häkchen, Fehler-Dreieck).
                VStack {
                    HStack {
                        Spacer()
                        statusBadge
                    }
                    Spacer()
                }
                .padding(max(6, size * 0.08))
            }
            .frame(maxWidth: .infinity)
            .frame(height: size)
            .clipShape(shape)
            .overlay {
                if loadedIcon == nil || feedback != .none || activeTimer != nil {
                    shape.strokeBorder(borderStyle(activeTimer: activeTimer), lineWidth: borderWidth(activeTimer: activeTimer))
                }
            }
            .brightness(hovered ? 0.055 : 0)
            .contentShape(shape)
        }
        .buttonStyle(DeckKeyButtonStyle())
        .onHover { hovered = $0 }
        .help(button.title)
        .disabled(feedback == .running)
        .animation(.easeOut(duration: 0.18), value: feedback)
        .animation(.easeInOut(duration: 0.22), value: errorPulse)
        .animation(.easeOut(duration: 0.14), value: pressFlash)
        .task(id: cacheKey) {
            icons.loadIfNeeded(for: button)
        }
        .onDisappear {
            feedbackTask?.cancel()
        }
    }

    // MARK: - Inhalts-Varianten

    private var labelFontSize: CGFloat {
        13
    }

    private var isFavicon: Bool {
        if case .url = button.action, button.icon == nil { return true }
        return false
    }

    private func realIconContent(_ image: NSImage) -> some View {
        // Randlos auf die Taste gesetzt (~60 % der Kantenlänge, abzüglich Platz für die Beschriftung).
        let iconDimension = size * 0.60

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
    }

    private var symbolBadgeContent: some View {
        let visual = symbolAppearance
        return Image(systemName: visual.symbol)
            .font(.system(size: size * 0.31, weight: .medium))
            .foregroundStyle(visual.tint.mix(with: .white, by: 0.28))
            .frame(height: size * 0.45)
    }

    private func timerContent(_ timer: ActiveDeckTimer) -> some View {
        let ringSize = size * 0.54
        let accent = Self.accentColor(for: button.color)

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

    private var symbolAppearance: (symbol: String, tint: Color) {
        switch button.action {
        case .system(let value):
            switch SystemCommand(parsing: value) {
            case .micmute:
                if liveState.isMicMuted {
                    let tint = Self.symbolColor(for: "red")
                    return ("mic.slash.fill", tint)
                } else {
                    let tint = Self.symbolColor(for: "green")
                    return ("mic.fill", tint)
                }
            case .darkmode:
                if liveState.isDarkMode {
                    let tint = Self.symbolColor(for: "purple")
                    return ("moon.fill", tint)
                } else {
                    let tint = Self.symbolColor(for: "orange")
                    return ("sun.max.fill", tint)
                }
            case .lock:
                let tint = Self.symbolColor(for: button.color ?? "blue")
                return (button.symbol ?? "lock.fill", tint)
            case .displaysleep:
                let tint = Self.symbolColor(for: button.color ?? "gray")
                return (button.symbol ?? "display", tint)
            case .screenshot:
                let tint = Self.symbolColor(for: button.color ?? "pink")
                return (button.symbol ?? "camera.viewfinder", tint)
            case nil:
                let tint = Self.symbolColor(for: button.color)
                return (button.symbol ?? "gearshape.fill", tint)
            }

        case .media(let value):
            let tint = Self.symbolColor(for: button.color ?? "purple")
            if MediaCommand(parsing: value) == .playpause, let spotify = liveState.spotify, spotify.isRunning {
                return (spotify.isPlaying ? "pause.fill" : "play.fill", tint)
            }
            return (button.symbol ?? Self.defaultMediaSymbol(value), tint)

        case .url:
            let tint = Self.symbolColor(for: button.color ?? "blue")
            return (button.symbol ?? "globe", tint)

        case .open:
            let tint = Self.symbolColor(for: button.color ?? "teal")
            return (button.symbol ?? "folder.fill", tint)

        case .app:
            let tint = Self.symbolColor(for: button.color ?? "blue")
            return (button.symbol ?? "app.fill", tint)

        case .timer:
            let tint = Self.symbolColor(for: button.color ?? "orange")
            return (button.symbol ?? "timer", tint)

        case .govee:
            let tint = Self.symbolColor(for: button.color ?? "yellow")
            return (button.symbol ?? "lightbulb.fill", tint)

        case .shortcut, .script, .keys:
            let tint = Self.symbolColor(for: button.color)
            return (button.symbol ?? "square.grid.2x2.fill", tint)
        }
    }

    private func liveHighlightColor(activeTimer: ActiveDeckTimer?) -> Color? {
        if activeTimer != nil {
            return Self.accentColor(for: button.color)
        }
        if case .system(let value) = button.action, SystemCommand(parsing: value) == .micmute, liveState.isMicMuted {
            return WidgetPalette.red
        }
        return nil
    }

    private func borderStyle(activeTimer: ActiveDeckTimer?) -> AnyShapeStyle {
        switch feedback {
        case .failure:
            return AnyShapeStyle(WidgetPalette.red.opacity(errorPulse ? 0.95 : 0.45))
        case .success:
            return AnyShapeStyle(WidgetPalette.green.opacity(0.85))
        case .running:
            return AnyShapeStyle(Color.white.opacity(0.55))
        case .none:
            if let highlight = liveHighlightColor(activeTimer: activeTimer) {
                return AnyShapeStyle(highlight.opacity(0.65))
            }
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.white.opacity(0.055), Color.white.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private func borderWidth(activeTimer: ActiveDeckTimer?) -> CGFloat {
        if feedback == .failure || feedback == .success { return 2 }
        if liveHighlightColor(activeTimer: activeTimer) != nil { return 1.5 }
        return 1
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch feedback {
        case .none:
            EmptyView()
        case .running:
            ProgressView()
                .controlSize(.mini)
                .tint(.white)
                .environment(\.colorScheme, .dark)
        case .success:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(WidgetPalette.green)
                .background(Color.black.opacity(0.65), in: Circle())
        case .failure:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(WidgetPalette.red)
                .background(Color.black.opacity(0.65), in: Circle())
        }
    }

    // MARK: - Auslösen & Feedback

    private func startTrigger() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        pressFlash = true
        feedbackTask?.cancel()
        feedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled else { return }
            pressFlash = false
            await trigger()
        }
    }

    private func trigger() async {
        feedback = .running
        do {
            try await runner.run(button)
            guard !Task.isCancelled else { return }
            feedback = .success
            try? await Task.sleep(for: .milliseconds(850))
        } catch {
            guard !Task.isCancelled else { return }
            onError("\(button.title): \(error.localizedDescription)")
            feedback = .failure
            for pulse in 0..<4 {
                errorPulse = (pulse % 2 == 0)
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled else { return }
            }
            errorPulse = false
            try? await Task.sleep(for: .seconds(1.5))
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

    private static func accentColor(for name: String?) -> Color {
        switch name?.lowercased() {
        case "blue": WidgetPalette.blue
        case "green": WidgetPalette.green
        case "orange", "yellow": WidgetPalette.orange
        case "red", "pink": WidgetPalette.red
        case "purple": WidgetPalette.purple
        case "teal": WidgetPalette.cyan
        default: WidgetPalette.orange
        }
    }

    private static func symbolColor(for name: String?) -> Color {
        switch name?.lowercased() {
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
