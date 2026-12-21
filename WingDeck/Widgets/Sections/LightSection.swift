//
//  LightSection.swift
//  WingDeck
//
//  Licht-Abschnitt im Widget-Feed: Lampe (Ein/Aus), Szenen-/Preset-Kacheln und Helligkeitsregler.
//

import CoreGraphics
import Foundation
import SwiftUI

/// Widget-Abschnitt für die Govee-Beleuchtung.
struct LightSection: View {
    @Environment(LightController.self) private var light
    @Environment(\.widgetGrid) private var grid

    var onOpenDetail: () -> Void

    @State private var lastLoadedAt: Date?

    private static let loadCooldown: TimeInterval = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = light.error {
                WidgetSectionNotice(
                    symbol: "exclamationmark.triangle.fill",
                    color: WidgetPalette.orange,
                    text: error
                )
            }

            if grid.orientation == .landscape {
                HStack(alignment: .top, spacing: grid.spacing) {
                    lampCard
                    scenesCard
                    brightnessCard
                }
            } else {
                VStack(alignment: .leading, spacing: grid.spacing) {
                    HStack(alignment: .top, spacing: grid.spacing) {
                        lampCard
                        brightnessCard
                    }
                    scenesCard
                }
            }
        }
        .onScrollVisibilityChange(threshold: 0.1) { visible in
            if visible {
                triggerLoadIfNeeded()
            }
        }
    }

    // MARK: - Lampe (Small)

    private var lampName: String {
        if let name = light.device?.name, !name.isEmpty {
            return name
        }
        return "Stehlampe"
    }

    private var lampCard: some View {
        let isOn = light.isOn
        let statusText = isOn ? "An · \(Int(light.brightness.rounded())) %" : "Aus"

        return WidgetCard(
            size: .small,
            style: isOn ? .light : .plain,
            onTap: { light.setPower(!light.isOn) }
        ) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(isOn ? WidgetPalette.orange : Color.white.opacity(0.12))
                            .frame(width: 52, height: 52)
                            .shadow(color: isOn ? WidgetPalette.orange.opacity(0.5) : .clear, radius: 10)
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(.white)
                            .symbolEffect(.bounce, value: isOn)
                    }

                    Spacer(minLength: 4)

                    Button(action: onOpenDetail) {
                        Image(systemName: "ellipsis.circle.fill")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(isOn ? WidgetPalette.lightSecondary : WidgetPalette.secondaryText)
                            .frame(width: 38, height: 38, alignment: .topTrailing)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.pressable)
                    .help("Farbe, Weißton und Segmente öffnen")
                    .accessibilityLabel("Licht-Details öffnen")
                }

                Spacer(minLength: 8)

                VStack(alignment: .leading, spacing: 2) {
                    Text(lampName)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Text(statusText)
                        .font(.system(size: 13))
                        .monospacedDigit()
                        .foregroundStyle(isOn ? WidgetPalette.lightSecondary : WidgetPalette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
        }
    }

    // MARK: - Szenen (Medium)

    private var scenesCard: some View {
        let tiles = quickTiles

        return WidgetCard(size: .medium, style: .plain, onTap: onOpenDetail) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    WidgetLabel(title: "Szenen")
                    Spacer(minLength: 4)
                    Text("Alle ›")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WidgetPalette.secondaryText)
                }

                if tiles.isEmpty {
                    Spacer(minLength: 4)
                    Text("Keine Szenen oder Voreinstellungen")
                        .font(.system(size: 13))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(tiles.enumerated()), id: \.element.id) { index, tile in
                            sceneTileButton(tile, index: index)
                        }
                        if tiles.count < 4 {
                            ForEach(tiles.count..<4, id: \.self) { _ in
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }

    private func sceneTileButton(_ tile: QuickTile, index: Int) -> some View {
        let active = isActive(tile)
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return Button {
            apply(tile)
        } label: {
            shape
                .fill(gradient(for: tile, index: index))
                .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.18), .clear, .black.opacity(0.35)],
                                                   startPoint: .top, endPoint: .bottom)))
                .overlay(alignment: .topTrailing) {
                    if active {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(9)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    Text(tile.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 3)
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.leading)
                        .padding(11)
                }
                .overlay(shape.strokeBorder(.white.opacity(active ? 0.95 : 0.16), lineWidth: active ? 2.5 : 0.75))
                .opacity(light.isOn ? 1 : 0.62)
                .contentShape(shape)
                .animation(DeckMotion.snappy, value: active)
                .animation(DeckMotion.snappy, value: light.isOn)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pressable)
    }

    // MARK: - Helligkeit (Small)

    private var brightnessCard: some View {
        @Bindable var light = light

        return WidgetCard(size: .small, style: .plain) {
            VStack(alignment: .leading, spacing: 10) {
                WidgetLabel(title: "Helligkeit")
                VerticalLevelSlider(
                    value: $light.brightness,
                    range: 1...100,
                    label: "\(Int(light.brightness.rounded())) %",
                    isOn: light.isOn,
                    tint: Color(red: 1, green: 0.76, blue: 0.36)
                ) {
                    light.commitBrightness()
                }
            }
        }
    }

    // MARK: - Daten & Aktionen

    /// Bis zu 4 direkt ausführbare Kacheln: favorisierte Szenen, dann eigene Presets, dann weitere Szenen.
    private var quickTiles: [QuickTile] {
        var result: [QuickTile] = []
        let favoriteScenes = light.scenes.filter { light.favorites.contains($0.name) }
        for scene in favoriteScenes {
            guard result.count < 4 else { return result }
            result.append(.scene(scene))
        }
        for preset in light.presets {
            guard result.count < 4 else { return result }
            result.append(.preset(preset))
        }
        for scene in light.scenes where !light.favorites.contains(scene.name) {
            guard result.count < 4 else { return result }
            result.append(.scene(scene))
        }
        return result
    }

    private func isActive(_ tile: QuickTile) -> Bool {
        guard light.isOn else { return false }
        switch tile {
        case .preset(let preset):
            return light.activeScene == nil && light.activePreset == preset.name
        case .scene(let scene):
            return light.activeScene == scene.name
        }
    }

    private func apply(_ tile: QuickTile) {
        switch tile {
        case .preset(let preset):
            light.applyPreset(preset)
        case .scene(let scene):
            light.applyScene(scene)
        }
    }

    private func gradient(for tile: QuickTile, index: Int) -> LinearGradient {
        let colors: [Color]
        switch tile {
        case .preset(let preset):
            colors = Self.presetColors(for: preset.kelvin)
        case .scene:
            colors = Self.scenePalettes[index % Self.scenePalettes.count]
        }
        return LinearGradient(
            colors: colors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func triggerLoadIfNeeded() {
        guard !light.isLoading else { return }
        let now = Date()
        if let lastLoadedAt, now.timeIntervalSince(lastLoadedAt) < Self.loadCooldown {
            return
        }
        lastLoadedAt = now
        Task { await light.load() }
    }

    // MARK: - Farbpaletten

    /// Vier Mockup-Verläufe: Warm-Orange, Indigo, Pink-Rot und Grün-Cyan.
    private static let scenePalettes: [[Color]] = [
        [
            Color(red: 255 / 255, green: 179 / 255, blue: 71 / 255),
            Color(red: 255 / 255, green: 122 / 255, blue: 0 / 255),
        ],
        [
            Color(red: 127 / 255, green: 127 / 255, blue: 213 / 255),
            Color(red: 58 / 255, green: 58 / 255, blue: 176 / 255),
        ],
        [
            Color(red: 255 / 255, green: 95 / 255, blue: 109 / 255),
            Color(red: 194 / 255, green: 24 / 255, blue: 91 / 255),
        ],
        [
            Color(red: 67 / 255, green: 233 / 255, blue: 123 / 255),
            Color(red: 56 / 255, green: 168 / 255, blue: 249 / 255),
        ],
    ]

    /// Farbverlauf passend zur Farbtemperatur (Kelvin) einer Voreinstellung.
    private static func presetColors(for kelvin: Int) -> [Color] {
        switch kelvin {
        case ...3000:
            return scenePalettes[0]
        case 3001...4200:
            return [
                Color(red: 255 / 255, green: 224 / 255, blue: 130 / 255),
                Color(red: 232 / 255, green: 146 / 255, blue: 58 / 255),
            ]
        default:
            return scenePalettes[1]
        }
    }
}

private nonisolated enum QuickTile: Identifiable, Sendable {
    case preset(LightPreset)
    case scene(LightScene)

    var id: String {
        switch self {
        case .preset(let preset): "preset:\(preset.name)"
        case .scene(let scene): "scene:\(scene.name)"
        }
    }

    var title: String {
        switch self {
        case .preset(let preset): preset.name
        case .scene(let scene): scene.name
        }
    }
}
