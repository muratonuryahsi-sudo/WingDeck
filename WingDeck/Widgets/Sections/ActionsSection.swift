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

/// Berechnet Spaltenzahl und Tastengröße für Stream-Deck-Gruppenkarten aus `WidgetGrid`.
/// Hochkant 4 Spalten, quer 6–8 Spalten, Tastengröße immer ≥ 76 pt für Touch-Bedienung.
nonisolated struct DeckKeyLayout: Equatable, Sendable {
    static let minKeySize: CGFloat = 76
    static let maxKeySize: CGFloat = 148
    static let keySpacing: CGFloat = 12
    static let cardPadding: CGFloat = 16

    let columns: Int
    let keySize: CGFloat

    init(grid: WidgetGrid) {
        let innerWidth = max(0, grid.contentWidth - 2 * Self.cardPadding)
        let desiredColumns: Int
        if grid.orientation == .portrait {
            desiredColumns = 4
        } else {
            let widthFor8 = (innerWidth - 7 * Self.keySpacing) / 8
            let widthFor7 = (innerWidth - 6 * Self.keySpacing) / 7
            if widthFor8 >= 96 {
                desiredColumns = 8
            } else if widthFor7 >= 88 {
                desiredColumns = 7
            } else {
                desiredColumns = 6
            }
        }

        let maxFitting = max(1, Int(floor((innerWidth + Self.keySpacing) / (Self.minKeySize + Self.keySpacing))))
        let cols = max(1, min(desiredColumns, maxFitting))
        let rawSize = (innerWidth - CGFloat(cols - 1) * Self.keySpacing) / CGFloat(cols)
        self.columns = cols
        self.keySize = max(Self.minKeySize, min(Self.maxKeySize, floor(rawSize)))
    }
}

/// Deck-Abschnitt im Stream-Deck-Stil mit Spotify Now-Playing-Karte und gruppierten Tasten-Karten.
struct ActionsSection: View {
    @Environment(DeckConfigStore.self) private var store
    @Environment(AccessibilityPermission.self) private var accessibility
    @Environment(DeckIconProvider.self) private var icons
    @Environment(DeckLiveState.self) private var liveState
    @Environment(\.widgetGrid) private var grid

    let runner: ActionRunner

    @State private var lastActionError: String?
    @State private var errorClearTask: Task<Void, Never>?

    var body: some View {
        let keyLayout = DeckKeyLayout(grid: grid)
        let groups = store.config.groupedButtons()

        VStack(alignment: .leading, spacing: grid.spacing) {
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

            AudioDeviceControls(isDemo: store.isDemoMode, onError: showActionError)

            if let spotify = liveState.spotify, spotify.isRunning {
                NowPlayingCard(
                    spotify: spotify,
                    artwork: liveState.spotifyArtwork,
                    runner: runner,
                    onError: showActionError
                )
            }

            if groups.isEmpty {
                WidgetCard(size: .medium) {
                    WidgetPlaceholder(
                        title: "Deck",
                        symbol: "square.grid.2x2.fill",
                        reason: "Keine Tasten in deck.json definiert."
                    )
                }
            } else {
                // Gruppen nur so breit wie ihre Tasten, nebeneinander umbrechend wie Kacheln.
                DeckFlowLayout(spacing: grid.spacing, maxWidth: grid.contentWidth) {
                    ForEach(groups) { group in
                        DeckGroupCard(
                            group: group,
                            layout: keyLayout,
                            runner: runner,
                            onError: showActionError
                        )
                    }
                }
            }

            footerControls
        }
        .onDisappear {
            errorClearTask?.cancel()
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
            title: "deck.json bearbeiten",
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
        let shape = RoundedRectangle(cornerRadius: grid.cornerRadius, style: .continuous)

        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                artworkView
                trackMetadata
                Spacer(minLength: 12)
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
        .frame(maxWidth: grid.contentWidth > 0 ? grid.contentWidth : .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(WidgetPalette.cardPlain)
                shape.fill(
                    LinearGradient(
                        colors: [WidgetPalette.green.opacity(0.18), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75))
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
        .frame(width: 66, height: 66)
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
            transportButton(symbol: "backward.fill", label: "Zurück", size: 48, primary: false, command: "previous")
            transportButton(
                symbol: spotify.isPlaying ? "pause.fill" : "play.fill",
                label: spotify.isPlaying ? "Pause" : "Wiedergabe",
                size: 54,
                primary: true,
                command: "playpause"
            )
            transportButton(symbol: "forward.fill", label: "Weiter", size: 48, primary: false, command: "next")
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
        let shape = RoundedRectangle(cornerRadius: grid.cornerRadius, style: .continuous)
        let columnCount = max(1, min(layout.columns, group.buttons.count))
        let columns = Array(
            repeating: GridItem(.fixed(layout.keySize), spacing: DeckKeyLayout.keySpacing),
            count: columnCount
        )
        let contentWidth = CGFloat(columnCount) * layout.keySize + CGFloat(columnCount - 1) * DeckKeyLayout.keySpacing

        VStack(alignment: .leading, spacing: 12) {
            WidgetLabel(
                title: group.name,
                symbol: Self.symbol(for: group.name),
                color: Self.accent(for: group.name)
            )

            LazyVGrid(columns: columns, alignment: .leading, spacing: DeckKeyLayout.keySpacing) {
                ForEach(Array(group.buttons.enumerated()), id: \.offset) { _, button in
                    DeckKey(
                        button: button,
                        size: layout.keySize,
                        runner: runner,
                        onError: onError
                    )
                }
            }
        }
        .frame(width: max(contentWidth, 120), alignment: .leading)
        .padding(DeckKeyLayout.cardPadding)
        .background(WidgetPalette.cardPlain, in: shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5))
    }

    private static func symbol(for groupName: String) -> String {
        switch groupName.lowercased() {
        case "apps": "app.dashed"
        case "medien": "play.rectangle.fill"
        case "system": "slider.horizontal.3"
        case "fokus": "timer"
        case "links": "globe"
        case "ordner": "folder.fill"
        case "licht": "lightbulb.fill"
        default: "square.grid.2x2.fill"
        }
    }

    private static func accent(for groupName: String) -> Color {
        switch groupName.lowercased() {
        case "apps": WidgetPalette.blue
        case "medien": WidgetPalette.green
        case "system": WidgetPalette.purple
        case "fokus": WidgetPalette.orange
        case "links": WidgetPalette.cyan
        case "ordner": WidgetPalette.cyan
        case "licht": WidgetPalette.orange
        default: WidgetPalette.secondaryText
        }
    }
}

// MARK: - Stream-Deck-Taste

/// Einzelne quadratische Taste im Stream-Deck-Stil mit echtem Icon oder System-Symbol,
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

    @State private var feedback: Feedback = .none
    @State private var errorPulse = false
    @State private var pressFlash = false
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        let radius = (size * 0.22).rounded()
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let activeTimer = liveState.timer(for: button)
        let loadedIcon = icons.image(for: button)
        let cacheKey = DeckIconLookup.cacheKey(for: button)

        Button {
            startTrigger()
        } label: {
            ZStack {
                // Fast schwarze Hardware-Tastenfläche mit leichtem Verlauf.
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 29 / 255, green: 29 / 255, blue: 34 / 255),
                            Color(red: 14 / 255, green: 14 / 255, blue: 17 / 255),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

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
                    Spacer(minLength: 2)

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
                        .padding(.bottom, max(5, size * 0.07))
                }
                .frame(width: size, height: size)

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
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(borderStyle(activeTimer: activeTimer), lineWidth: borderWidth(activeTimer: activeTimer))
            }
            .shadow(color: .black.opacity(0.45), radius: 5, y: 3)
            .contentShape(shape)
        }
        .buttonStyle(DeckKeyButtonStyle())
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
        max(10, min(12.5, size * 0.12))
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
        let badgeSize = size * 0.56
        let visual = resolvedSymbolAndGradient
        let badgeShape = RoundedRectangle(cornerRadius: badgeSize * 0.26, style: .continuous)

        return ZStack {
            badgeShape.fill(
                LinearGradient(
                    colors: [visual.top, visual.bottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            Image(systemName: visual.symbol)
                .font(.system(size: badgeSize * 0.48, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: badgeSize, height: badgeSize)
    }

    private func timerContent(_ timer: ActiveDeckTimer) -> some View {
        let ringSize = size * 0.58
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

    private var resolvedSymbolAndGradient: (symbol: String, top: Color, bottom: Color) {
        switch button.action {
        case .system(let value):
            switch SystemCommand(parsing: value) {
            case .micmute:
                if liveState.isMicMuted {
                    let g = Self.gradientColors(for: "red")
                    return ("mic.slash.fill", g.top, g.bottom)
                } else {
                    let g = Self.gradientColors(for: "green")
                    return ("mic.fill", g.top, g.bottom)
                }
            case .darkmode:
                if liveState.isDarkMode {
                    let g = Self.gradientColors(for: "purple")
                    return ("moon.fill", g.top, g.bottom)
                } else {
                    let g = Self.gradientColors(for: "orange")
                    return ("sun.max.fill", g.top, g.bottom)
                }
            case .lock:
                let g = Self.gradientColors(for: button.color ?? "blue")
                return (button.symbol ?? "lock.fill", g.top, g.bottom)
            case .displaysleep:
                let g = Self.gradientColors(for: button.color ?? "gray")
                return (button.symbol ?? "display", g.top, g.bottom)
            case .screenshot:
                let g = Self.gradientColors(for: button.color ?? "pink")
                return (button.symbol ?? "camera.viewfinder", g.top, g.bottom)
            case nil:
                let g = Self.gradientColors(for: button.color)
                return (button.symbol ?? "gearshape.fill", g.top, g.bottom)
            }

        case .media(let value):
            let g = Self.gradientColors(for: button.color ?? "purple")
            if MediaCommand(parsing: value) == .playpause, let spotify = liveState.spotify, spotify.isRunning {
                return (spotify.isPlaying ? "pause.fill" : "play.fill", g.top, g.bottom)
            }
            return (button.symbol ?? Self.defaultMediaSymbol(value), g.top, g.bottom)

        case .url:
            let g = Self.gradientColors(for: button.color ?? "blue")
            return (button.symbol ?? "globe", g.top, g.bottom)

        case .open:
            let g = Self.gradientColors(for: button.color ?? "teal")
            return (button.symbol ?? "folder.fill", g.top, g.bottom)

        case .app:
            let g = Self.gradientColors(for: button.color ?? "blue")
            return (button.symbol ?? "app.fill", g.top, g.bottom)

        case .timer:
            let g = Self.gradientColors(for: button.color ?? "orange")
            return (button.symbol ?? "timer", g.top, g.bottom)

        case .govee:
            let g = Self.gradientColors(for: button.color ?? "yellow")
            return (button.symbol ?? "lightbulb.fill", g.top, g.bottom)

        case .shortcut, .script, .keys:
            let g = Self.gradientColors(for: button.color)
            return (button.symbol ?? "square.grid.2x2.fill", g.top, g.bottom)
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
                    colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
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

    private static func gradientColors(for name: String?) -> (top: Color, bottom: Color) {
        switch name?.lowercased() {
        case "blue":
            (
                Color(red: 64 / 255, green: 156 / 255, blue: 255 / 255),
                Color(red: 10 / 255, green: 100 / 255, blue: 216 / 255)
            )
        case "green":
            (
                Color(red: 76 / 255, green: 224 / 255, blue: 122 / 255),
                Color(red: 32 / 255, green: 168 / 255, blue: 72 / 255)
            )
        case "orange":
            (
                Color(red: 255 / 255, green: 179 / 255, blue: 64 / 255),
                Color(red: 232 / 255, green: 118 / 255, blue: 0 / 255)
            )
        case "red":
            (
                Color(red: 255 / 255, green: 105 / 255, blue: 97 / 255),
                Color(red: 215 / 255, green: 43 / 255, blue: 63 / 255)
            )
        case "purple":
            (
                Color(red: 218 / 255, green: 143 / 255, blue: 255 / 255),
                Color(red: 162 / 255, green: 63 / 255, blue: 216 / 255)
            )
        case "pink":
            (
                Color(red: 255 / 255, green: 100 / 255, blue: 130 / 255),
                Color(red: 224 / 255, green: 46 / 255, blue: 92 / 255)
            )
        case "teal":
            (
                Color(red: 90 / 255, green: 200 / 255, blue: 250 / 255),
                Color(red: 30 / 255, green: 144 / 255, blue: 208 / 255)
            )
        case "yellow":
            (
                Color(red: 245 / 255, green: 185 / 255, blue: 15 / 255),
                Color(red: 204 / 255, green: 126 / 255, blue: 0 / 255)
            )
        default:
            (
                Color(red: 124 / 255, green: 124 / 255, blue: 132 / 255),
                Color(red: 66 / 255, green: 66 / 255, blue: 72 / 255)
            )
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


/// Einfacher Fließ-Layout: legt Kinder zeilenweise nebeneinander und bricht um, wenn die Breite voll ist.
struct DeckFlowLayout: Layout {
    let spacing: CGFloat
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? maxWidth
        let rows = arrange(subviews: subviews, width: width)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(subviews: Subviews, width: CGFloat) -> [(indices: [Int], height: CGFloat)] {
        var rows: [(indices: [Int], height: CGFloat)] = []
        var current: [Int] = []
        var x: CGFloat = 0
        var height: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.isEmpty, x + size.width > width {
                rows.append((current, height))
                current = []
                x = 0
                height = 0
            }
            current.append(index)
            x += size.width + spacing
            height = max(height, size.height)
        }
        if !current.isEmpty { rows.append((current, height)) }
        return rows
    }
}
