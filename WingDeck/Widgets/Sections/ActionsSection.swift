//
//  ActionsSection.swift
//  WingDeck
//
//  Abschnitt „Aktionen“: Kurzbefehle-Kacheln in 2×2-Medium-Widgets aus deck.json.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Aktionen-Abschnitt im Widget-Feed mit bunten 2×2-Kurzbefehle-Karten aus `deck.json`.
struct ActionsSection: View {
    @Environment(DeckConfigStore.self) private var store
    @Environment(AccessibilityPermission.self) private var accessibility
    @Environment(\.widgetGrid) private var grid

    let runner: ActionRunner

    var body: some View {
        VStack(alignment: .leading, spacing: grid.spacing) {
            if let error = store.error {
                WidgetSectionNotice(
                    symbol: "exclamationmark.triangle.fill",
                    color: WidgetPalette.orange,
                    text: error
                )
            }

            if store.config.needsAccessibility && !accessibility.isTrusted {
                AccessibilityHintCard()
            }

            if store.config.buttons.isEmpty {
                WidgetCard(size: .medium) {
                    WidgetPlaceholder(
                        title: "Aktionen",
                        symbol: "square.grid.2x2.fill",
                        reason: "Keine Buttons in deck.json definiert."
                    )
                }
            } else if grid.orientation == .landscape {
                VStack(alignment: .leading, spacing: grid.spacing) {
                    ForEach(landscapeRows) { row in
                        HStack(alignment: .top, spacing: grid.spacing) {
                            ForEach(row.groups) { group in
                                ShortcutGroupCard(group: group, runner: runner)
                            }
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: grid.spacing) {
                    ForEach(buttonGroups) { group in
                        ShortcutGroupCard(group: group, runner: runner)
                    }
                }
            }

            footerControls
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

    private var buttonGroups: [ButtonGroup] {
        let buttons = store.config.buttons
        return stride(from: 0, to: buttons.count, by: 4).map { start in
            let end = min(start + 4, buttons.count)
            return ButtonGroup(id: start, buttons: Array(buttons[start..<end]))
        }
    }

    private var landscapeRows: [GroupRow] {
        let groups = buttonGroups
        return stride(from: 0, to: groups.count, by: 2).map { start in
            let end = min(start + 2, groups.count)
            return GroupRow(id: start, groups: Array(groups[start..<end]))
        }
    }
}

// MARK: - Hilfsmodelle

private struct ButtonGroup: Identifiable {
    let id: Int
    let buttons: [DeckButton]
}

private struct GroupRow: Identifiable {
    let id: Int
    let groups: [ButtonGroup]
}

// MARK: - 2×2-Kurzbefehle-Karte

/// Eine Medium-Widget-Karte mit 2×2-Raster aus Kurzbefehle-Kacheln.
private struct ShortcutGroupCard: View {
    @Environment(\.widgetGrid) private var grid

    let group: ButtonGroup
    let runner: ActionRunner

    private let tileSpacing: CGFloat = 8

    var body: some View {
        let cardSize = grid.frame(for: .medium)
        let tileWidth = max(0, (cardSize.width - tileSpacing) / 2)
        let tileHeight = max(0, (cardSize.height - tileSpacing) / 2)

        WidgetCard(size: .medium, style: .clear, padding: 0) {
            VStack(spacing: tileSpacing) {
                HStack(spacing: tileSpacing) {
                    slot(at: 0, width: tileWidth, height: tileHeight)
                    slot(at: 1, width: tileWidth, height: tileHeight)
                }
                HStack(spacing: tileSpacing) {
                    slot(at: 2, width: tileWidth, height: tileHeight)
                    slot(at: 3, width: tileWidth, height: tileHeight)
                }
            }
        }
    }

    @ViewBuilder
    private func slot(at index: Int, width: CGFloat, height: CGFloat) -> some View {
        if index < group.buttons.count {
            ShortcutTile(button: group.buttons[index], runner: runner)
                .frame(width: width, height: height)
        } else {
            Color.clear
                .frame(width: width, height: height)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Einzelne Kurzbefehle-Kachel

/// Einzelne Kachel im Stil von Apple Kurzbefehle mit Farbverlauf und Ausführungs-Feedback.
private struct ShortcutTile: View {
    let button: DeckButton
    let runner: ActionRunner

    private enum Feedback: Equatable {
        case none
        case running
        case success
        case failure(String)
    }

    @State private var feedback: Feedback = .none
    @State private var feedbackTask: Task<Void, Never>?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let gradient = Self.gradientColors(for: button.color)

        Button {
            startTrigger()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: button.symbol ?? "square.grid.2x2")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer(minLength: 4)
                    statusIndicator
                }

                Spacer(minLength: 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(button.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(isFailure ? 1 : 2)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)

                    if case .failure(let message) = feedback {
                        Text(message)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.92))
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                shape.fill(
                    LinearGradient(
                        colors: [gradient.top, gradient.bottom],
                        startPoint: UnitPoint(x: 0.33, y: 0),
                        endPoint: UnitPoint(x: 0.67, y: 1)
                    )
                )
            )
            .overlay {
                if feedback == .running {
                    shape.fill(Color.white.opacity(0.12))
                }
            }
            .overlay {
                if borderColor != .clear {
                    shape.strokeBorder(borderColor, lineWidth: 2.5)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(feedback == .running)
        .animation(.easeOut(duration: 0.2), value: feedback)
        .onDisappear {
            feedbackTask?.cancel()
        }
    }

    private var isFailure: Bool {
        if case .failure = feedback { return true }
        return false
    }

    private var borderColor: Color {
        switch feedback {
        case .none: .clear
        case .running: Color.white.opacity(0.9)
        case .success: WidgetPalette.green
        case .failure: WidgetPalette.red
        }
    }

    @ViewBuilder
    private var statusIndicator: some View {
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
        case .failure:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    private func startTrigger() {
        feedbackTask?.cancel()
        feedbackTask = Task {
            await trigger()
        }
    }

    private func trigger() async {
        feedback = .running
        do {
            try await runner.run(button.action)
            guard !Task.isCancelled else { return }
            feedback = .success
            try? await Task.sleep(for: .seconds(0.8))
        } catch {
            guard !Task.isCancelled else { return }
            feedback = .failure(error.localizedDescription)
            try? await Task.sleep(for: .seconds(4))
        }
        guard !Task.isCancelled else { return }
        feedback = .none
    }

    /// Satte Apple-Kurzbefehle-Verläufe je Farbname aus `deck.json`.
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
                Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255),
                Color(red: 72 / 255, green: 72 / 255, blue: 74 / 255)
            )
        }
    }
}

// MARK: - Bedienungshilfen-Hinweis

/// Kompakter Hinweis im Apple-Stil, solange die Bedienungshilfen-Freigabe für Tastenkombinationen fehlt.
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
                Text("Tastenkombinationen brauchen eine Freigabe")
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
