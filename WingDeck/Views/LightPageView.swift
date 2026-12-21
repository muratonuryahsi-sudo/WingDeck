//
//  LightPageView.swift
//  WingDeck
//
//  Licht-Detailansicht: Ein/Aus, Helligkeit, Weißton, Farbe, Segmentring, Voreinstellungen und alle Szenen.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

struct LightPageView: View {
    @Environment(LightController.self) private var light
    @Environment(ModalPresenter.self) private var modals
    let orientation: Orientation
    /// Lädt beim Öffnen des Detailblatts.
    var isActive = true

    @State private var search = ""
    @State private var showScenes = false

    var body: some View {
        DetailScroll {
            VStack(alignment: .leading, spacing: 18) {
                if let error = light.error {
                    WidgetSectionNotice(symbol: "exclamationmark.triangle.fill", color: WidgetPalette.orange, text: error)
                }

                powerCard

                if orientation == .portrait || light.segmentCount == 0 {
                    presetCard(columns: orientation == .portrait ? 2 : 4)
                    colorCard
                    if light.segmentCount > 0 { segmentCard }
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        VStack(spacing: 18) {
                            presetCard(columns: 2)
                            colorCard
                        }
                        segmentCard
                    }
                }

                if !light.hasKey {
                    keyHint
                } else if !light.scenes.isEmpty {
                    sceneCard
                }
            }
        }
        .task(id: isActive) {
            if isActive { await light.load() }
        }
    }

    // MARK: - Ein/Aus, Helligkeit, Weißton

    private var powerCard: some View {
        @Bindable var light = light
        return DetailLightCard {
            HStack(spacing: 16) {
                Button {
                    light.setPower(!light.isOn)
                } label: {
                    Image(systemName: light.isOn ? "lightbulb.max.fill" : "lightbulb.slash")
                        .font(.system(size: 32))
                        .frame(width: 92, height: 92)
                        .background(
                            light.isOn ? AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.78, blue: 0.35), WidgetPalette.orange],
                                                                      startPoint: .top, endPoint: .bottom))
                                       : AnyShapeStyle(Color.white.opacity(0.08)),
                            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                        )
                        .shadow(color: light.isOn ? WidgetPalette.orange.opacity(0.45) : .clear, radius: 16)
                        .contentTransition(.symbolEffect(.replace))
                        .animation(DeckMotion.snappy, value: light.isOn)
                        .foregroundStyle(light.isOn ? .white : Color.white.opacity(0.8))
                }
                .buttonStyle(.pressable)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(light.device?.name ?? "Govee")
                            .font(.system(size: 18, weight: .semibold))
                        if light.isBusy || light.isLoading { ProgressView().controlSize(.small) }
                        Spacer()
                        Button { Task { await light.load() } } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 14, weight: .semibold))
                                .padding(8)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Aktualisieren")
                    }
                    LabeledSlider(
                        symbol: "sun.max.fill",
                        name: "Helligkeit",
                        value: $light.brightness,
                        range: 1...100,
                        text: "\(Int(light.brightness.rounded())) %"
                    ) { light.commitBrightness() }
                    LabeledSlider(
                        symbol: "thermometer.medium",
                        name: "Weißton",
                        value: $light.kelvin,
                        range: light.temperatureRange,
                        text: "\(Int(light.kelvin.rounded())) K",
                        track: warmColdGradient
                    ) { light.commitKelvin() }
                }
            }
        }
    }

    private var warmColdGradient: LinearGradient {
        LinearGradient(
            colors: [Color(red: 1, green: 0.6, blue: 0.25), .white, Color(red: 0.7, green: 0.85, blue: 1)],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    // MARK: - Farbe

    private static let swatches: [RGBColor] = [
        RGBColor(packed: 0xFF0000), RGBColor(packed: 0xFF6A00), RGBColor(packed: 0xFFC800),
        RGBColor(packed: 0x00E05A), RGBColor(packed: 0x00D5FF), RGBColor(packed: 0x0050FF),
        RGBColor(packed: 0x8A2BE2), RGBColor(packed: 0xFF2D95), RGBColor(packed: 0xFFFFFF),
    ]

    private var colorTitle: String {
        guard light.hasSelection else { return "Farbe (ganze Lampe)" }
        var parts: [String] = []
        if light.centerSelected { parts.append("Mitte") }
        if !light.selectedSegments.isEmpty { parts.append("\(light.selectedSegments.count) Ring-Segment(e)") }
        return "Farbe für " + parts.joined(separator: " + ")
    }

    private var colorCard: some View {
        let colorBinding = Binding<Color>(
            get: { light.color.swiftUI },
            set: { light.pickColor(RGBColor($0)) }
        )
        return DetailLightCard(title: colorTitle) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                ForEach(Self.swatches, id: \.self) { swatch in
                    Button { light.setColor(swatch) } label: {
                        Circle()
                            .fill(swatch.swiftUI)
                            .frame(height: 44)
                            .padding(swatch == light.color ? 5 : 0)
                            .overlay(Circle().strokeBorder(.white, lineWidth: swatch == light.color ? 2.5 : 0))
                            .animation(DeckMotion.snappy, value: light.color)
                    }
                    .buttonStyle(.pressable)
                }
                ColorPicker("", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .frame(height: 44)
            }
        }
    }

    // MARK: - Segmente

    private var segmentCard: some View {
        @Bindable var light = light
        return DetailLightCard(title: "Segmente") {
            VStack(spacing: 14) {
                SegmentRing(
                    colors: light.segmentColors,
                    centerColor: light.centerColor,
                    whiteMode: light.isWhiteMode,
                    kelvin: light.kelvin,
                    selection: $light.selectedSegments,
                    centerSelected: $light.centerSelected
                )
                .frame(width: 220, height: 220)
                .frame(maxWidth: .infinity)
                Text(light.isWhiteMode
                     ? "Weißmodus: nur die Mitte leuchtet. Farbe wählen schaltet den Ring wieder an."
                     : "Mitte oder Ring-Segmente antippen, dann Farbe wählen. Ohne Auswahl: ganze Lampe.")
                    .font(.footnote)
                    .foregroundStyle(WidgetPalette.secondaryText)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        segmentSelectionButtons
                        Spacer(minLength: 8)
                        segmentEffectButtons
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) { segmentSelectionButtons }
                        HStack(spacing: 8) { segmentEffectButtons }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var segmentSelectionButtons: some View {
        CapsuleButton(title: "Mitte") { light.centerSelected = true; light.selectedSegments = [] }
        CapsuleButton(title: "Ring") { light.centerSelected = false; light.selectedSegments = Set(0..<light.segmentCount) }
        CapsuleButton(title: "Keine") { light.centerSelected = false; light.selectedSegments = [] }
    }

    @ViewBuilder
    private var segmentEffectButtons: some View {
        CapsuleButton(title: "Regenbogen", symbol: "rainbow") { light.applyRainbow() }
        CapsuleButton(title: "Verlauf", symbol: "circle.lefthalf.filled") { light.applyGradient() }
    }

    // MARK: - Eigene Voreinstellungen

    private func presetCard(columns: Int) -> some View {
        DetailLightCard(title: "Voreinstellungen") {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                               count: columns),
                spacing: 12
            ) {
                ForEach(light.presets) { preset in
                    PresetTile(preset: preset, isActive: light.activePreset == preset.name) {
                        light.applyPreset(preset)
                    }
                    .contextMenu {
                        Button("Mit aktuellem Licht überschreiben") { light.savePreset(named: preset.name) }
                        Button("Löschen", role: .destructive) { light.deletePreset(preset) }
                    }
                }
                Button {
                    withAnimation(DeckMotion.snappy) { modals.saveLightPreset = true }
                } label: {
                    Label("Aktuelles speichern", systemImage: "plus")
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 10)
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [5]))
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.pressable)
            }
        }
    }

    // MARK: - Szenen

    private var sceneCard: some View {
        DetailLightCard {
            DisclosureGroup(isExpanded: $showScenes) {
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Suchen", text: $search)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .padding(.horizontal, 14)
                        .frame(height: 42)
                        .background(.white.opacity(0.07), in: .rect(cornerRadius: 13, style: .continuous))
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                       count: orientation == .portrait ? 2 : 4),
                        spacing: 10
                    ) {
                        ForEach(light.filteredScenes(matching: search)) { scene in
                            SceneTile(
                                scene: scene,
                                isActive: light.activeScene == scene.name,
                                isFavorite: light.favorites.contains(scene.name),
                                apply: { light.applyScene(scene) },
                                toggleFavorite: { light.toggleFavorite(scene) }
                            )
                        }
                    }
                }
                .padding(.top, 8)
            } label: {
                Text("Govee-Szenen (\(light.scenes.count))")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(WidgetPalette.secondaryText)
            }
        }
    }

    private var keyHint: some View {
        DetailLightCard(title: "Szenen und Segmente") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Dafür braucht WingDeck deinen Govee-API-Key im Schlüsselbund. Im Terminal ausführen und den Key einfügen:")
                Text(GoveeKeychain.setupCommand)
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                CapsuleButton(title: "Erneut prüfen", symbol: "arrow.clockwise") {
                    Task { await light.load() }
                }
            }
            .font(.callout)
        }
    }
}

// MARK: - Bausteine

private struct DetailLightCard<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                WidgetLabel(title: title)
            }
            content
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 22)
    }
}

/// Slider, der erst beim Loslassen sendet, damit die Lampe nicht mit Befehlen geflutet wird.
private struct LabeledSlider: View {
    let symbol: String
    let name: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let text: String
    var track: LinearGradient? = nil
    let commit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 22)
            DeckSlider(value: $value, range: range, label: name, tint: WidgetPalette.orange,
                       track: track, onCommit: commit)
            Text(text)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(width: 66, alignment: .trailing)
        }
    }
}

/// Ring aus Segmenten; Antippen wählt ein Segment an oder ab.
private struct SegmentRing: View {
    let colors: [RGBColor]
    let centerColor: RGBColor
    let whiteMode: Bool
    let kelvin: Double
    @Binding var selection: Set<Int>
    @Binding var centerSelected: Bool

    private var centerFill: Color {
        guard whiteMode else { return centerColor.swiftUI }
        let t = min(max((kelvin - 2200) / 4300, 0), 1)
        return Color(red: 1, green: 0.8 + 0.15 * t, blue: 0.55 + 0.45 * t)
    }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let count = max(colors.count, 1)
            ZStack {
                Circle()
                    .fill(centerFill)
                    .overlay(Circle().stroke(.white, lineWidth: centerSelected ? 4 : 0))
                    .overlay(Text("Mitte").font(.caption.bold()).foregroundStyle(.black.opacity(0.55)))
                    .frame(width: size * 0.48, height: size * 0.48)
                    .contentShape(Circle())
                    .onTapGesture { centerSelected.toggle() }
                ForEach(colors.indices, id: \.self) { index in
                    let gap = 2.0
                    let start = Angle.degrees(Double(index) / Double(count) * 360 - 90 + gap)
                    let end = Angle.degrees(Double(index + 1) / Double(count) * 360 - 90 - gap)
                    SegmentShape(start: start, end: end, thickness: size * 0.2)
                        .fill(whiteMode ? Color.white.opacity(0.08) : colors[index].swiftUI)
                        .overlay(
                            SegmentShape(start: start, end: end, thickness: size * 0.2)
                                .stroke(.white, lineWidth: selection.contains(index) ? 4 : 0)
                        )
                        .contentShape(SegmentShape(start: start, end: end, thickness: size * 0.2))
                        .onTapGesture {
                            if selection.contains(index) { selection.remove(index) } else { selection.insert(index) }
                        }
                }
            }
            .frame(width: size, height: size)
        }
    }
}

private struct SegmentShape: Shape {
    let start: Angle
    let end: Angle
    let thickness: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: outer - thickness, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

private struct PresetTile: View {
    let preset: LightPreset
    let isActive: Bool
    let apply: () -> Void

    var body: some View {
        Button(action: apply) {
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.name)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("\(preset.kelvin) K · \(preset.brightness) %")
                    .font(.caption.monospacedDigit())
                    .opacity(0.75)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(
                Self.tint(preset.kelvin).opacity(isActive ? 0.92 : 0.25),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .foregroundStyle(isActive ? .black : .white)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
    }

    private static func tint(_ kelvin: Int) -> Color {
        let t = min(max(Double(kelvin - 2200) / 4300, 0), 1)
        return Color(red: 1 - 0.3 * t, green: 0.65 + 0.2 * t, blue: 0.3 + 0.7 * t)
    }
}

private struct SceneTile: View {
    let scene: LightScene
    let isActive: Bool
    let isFavorite: Bool
    let apply: () -> Void
    let toggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: apply) {
                Text(scene.name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .padding(.leading, 12)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)

            Button(action: toggleFavorite) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? WidgetPalette.orange : WidgetPalette.secondaryText)
                    .frame(width: 34, height: 46)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(isFavorite ? "Aus Favoriten entfernen" : "Als Favorit markieren")
        }
        .background(
            isActive ? WidgetPalette.blue.opacity(0.55) : Color.white.opacity(0.08),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }
}

// MARK: - Farbumrechnung

extension RGBColor {
    var swiftUI: Color {
        Color(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }

    init(_ color: Color) {
        let resolved = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(
            red: Int((resolved.redComponent * 255).rounded()),
            green: Int((resolved.greenComponent * 255).rounded()),
            blue: Int((resolved.blueComponent * 255).rounded())
        )
    }
}
