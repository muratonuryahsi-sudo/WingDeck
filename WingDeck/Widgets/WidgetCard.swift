//
//  WidgetCard.swift
//  WingDeck
//
//  Gemeinsame Widget-Karte und wiederverwendbare Bausteine im Stil von Apple-Widgets.
//

import CoreGraphics
import Foundation
import SwiftUI

/// Systemfarben nach Apple HIG (Dunkelmodus) und Mockup-Referenz.
enum WidgetPalette {
    static let blue = Color(red: 10 / 255, green: 132 / 255, blue: 255 / 255)
    static let purple = Color(red: 191 / 255, green: 90 / 255, blue: 242 / 255)
    static let orange = Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255)
    static let green = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
    static let cyan = Color(red: 100 / 255, green: 210 / 255, blue: 255 / 255)
    static let red = Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)
    static let indigo = Color(red: 94 / 255, green: 92 / 255, blue: 230 / 255)

    /// Deckende Fläche für Blätter und Hinweise.
    static let cardPlain = Color(red: 24 / 255, green: 26 / 255, blue: 34 / 255)
    /// Halbtransparente Grundfläche der Karten, lässt den Seitenverlauf durchscheinen.
    static let cardBase = Color(red: 16 / 255, green: 18 / 255, blue: 26 / 255).opacity(0.62)
    static let cardLight = Color(red: 245 / 255, green: 245 / 255, blue: 247 / 255).opacity(0.95)
    static let lightPrimary = Color(red: 29 / 255, green: 29 / 255, blue: 31 / 255)
    static let lightSecondary = Color(red: 110 / 255, green: 110 / 255, blue: 115 / 255)

    static let secondaryText = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.64)
    static let separator = Color.white.opacity(0.09)
}

/// Hintergrund-Stil einer Widget-Karte.
enum WidgetCardStyle: Equatable {
    /// Halbtransparente dunkle Glasfläche.
    case plain
    /// Glasfläche mit Akzentschimmer (z. B. Roborock-Status).
    case elevated
    /// Farbiger Verlauf (z. B. grünes Strom-Widget „Jetzt“).
    case tinted(Color)
    /// Helle Karte mit dunkler Schrift (z. B. eingeschaltete Lampe wie in Apple Home).
    case light
    /// Transparenter Container ohne eigenen Hintergrund (z. B. Kurzbefehle-Raster).
    case clear
}

/// Einheitliche Widget-Karte mit kontinuierlichen Ecken, festem Seitenverhältnis und optionaler Tipp-Aktion.
struct WidgetCard<Content: View>: View {
    @Environment(\.widgetGrid) private var grid
    @State private var hovered = false

    let size: WidgetSize
    let style: WidgetCardStyle
    let innerPadding: CGFloat
    let onTap: (() -> Void)?
    @ViewBuilder let content: Content

    init(
        size: WidgetSize,
        style: WidgetCardStyle = .plain,
        padding: CGFloat = 18,
        onTap: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.size = size
        self.style = style
        self.innerPadding = padding
        self.onTap = onTap
        self.content = content()
    }

    var body: some View {
        let frame = grid.frame(for: size)
        let shape = RoundedRectangle(cornerRadius: grid.cornerRadius, style: .continuous)

        content
        .padding(innerPadding)
        .frame(width: frame.width, height: frame.height, alignment: .topLeading)
        .foregroundStyle(foregroundColor)
        .clipShape(shape)
        .modifier(CardBackground(style: style, radius: grid.cornerRadius))
        .brightness(hovered && onTap != nil ? 0.025 : 0)
        .animation(.easeOut(duration: 0.18), value: hovered)
        .animation(DeckMotion.snappy, value: style)
        .onHover { hovered = $0 }
        .contentShape(shape)
        .modifier(OptionalTapModifier(onTap: onTap))
    }

    private var foregroundColor: Color {
        if case .light = style { return WidgetPalette.lightPrimary }
        return .white
    }
}

/// Fläche je Kartenstil. Farbige und helle Karten tragen dieselbe Lichtkante wie die Glasflächen.
private struct CardBackground: ViewModifier {
    let style: WidgetCardStyle
    let radius: CGFloat

    func body(content: Content) -> some View {
        switch style {
        case .plain:
            content.cardSurface(radius: radius)
        case .elevated:
            content.cardSurface(radius: radius, tint: WidgetPalette.cyan)
        case .tinted(let color):
            content.background { filled([color.mix(with: .black, by: 0.12), color.mix(with: .black, by: 0.62)], glow: color) }
        case .light:
            content.background { filled([Color(red: 1, green: 0.97, blue: 0.90), Color(red: 1, green: 0.86, blue: 0.64)], glow: WidgetPalette.orange) }
        case .clear:
            content
        }
    }

    private func filled(_ colors: [Color], glow: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75))
            .shadow(color: glow.opacity(0.22), radius: 18, y: 8)
    }
}

/// Karten enthalten eigene Tasten, deshalb eine Tipp-Geste statt eines umschließenden Buttons.
private struct OptionalTapModifier: ViewModifier {
    let onTap: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var taps = 0

    func body(content: Content) -> some View {
        if let onTap {
            content
                .keyframeAnimator(initialValue: 1.0, trigger: taps) { view, scale in
                    view.scaleEffect(scale)
                } keyframes: { _ in
                    CubicKeyframe(reduceMotion ? 1 : 0.97, duration: 0.09)
                    SpringKeyframe(1, duration: 0.35, spring: .snappy)
                }
                .onTapGesture {
                    taps += 1
                    onTap()
                }
        } else {
            content
        }
    }
}

// MARK: - Beschriftung & große Kennzahlen

/// Kleine Widget-Überschrift (13 pt semibold) mit optionalem Symbol und rechtem Zusatztext.
struct WidgetLabel: View {
    let title: String
    var symbol: String? = nil
    var color: Color = WidgetPalette.secondaryText
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            if let trailing {
                Spacer(minLength: 4)
                Text(trailing)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .foregroundStyle(color)
    }
}

/// Große Kennzahl in SF Rounded (44 pt semibold) mit Einheit (20 pt).
struct BigValue: View {
    let value: String
    var unit: String? = nil
    var size: CGFloat = 44
    var unitColor: Color = WidgetPalette.secondaryText

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value)
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .tracking(-0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            if let unit {
                Text(unit)
                    .font(.system(size: max(14, size * 0.45), weight: .semibold, design: .rounded))
                    .foregroundStyle(unitColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }
}

// MARK: - Ringanzeige

/// Ringanzeige im Stil des Apple-Batterien-Widgets.
struct RingGauge: View {
    /// Fortschritt 0…1.
    let fraction: Double
    let color: Color
    var centerText: String? = nil
    var centerSymbol: String? = nil
    var title: String? = nil
    var subtitle: String? = nil
    var diameter: CGFloat = 76
    var lineWidth: CGFloat = 7

    private var clamped: Double { min(max(fraction, 0), 1) }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(color.opacity(0.16), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        LinearGradient(colors: [color.mix(with: .white, by: 0.28), color],
                                       startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: color.opacity(0.35), radius: 5)
                    .animation(DeckMotion.value, value: DeckMotion.step(clamped))
                if let centerSymbol {
                    Image(systemName: centerSymbol)
                        .font(.system(size: diameter * 0.30, weight: .semibold))
                        .foregroundStyle(color)
                } else if let centerText {
                    Text(centerText)
                        .font(.system(size: diameter * 0.27, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
            }
            .frame(width: diameter, height: diameter)

            if title != nil || subtitle != nil {
                VStack(spacing: 1) {
                    if let title {
                        Text(title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Diagramme

/// Flächen-Linienchart im Stil des Apple-Aktien-Widgets.
struct AreaLineChart: View {
    let values: [Double]
    var color: Color = WidgetPalette.cyan

    var body: some View {
        GeometryReader { proxy in
            let points = normalizedPoints(in: proxy.size)
            ZStack {
                if points.count >= 2 {
                    areaPath(points: points, height: proxy.size.height)
                        .fill(
                            LinearGradient(
                                colors: [color.opacity(0.45), color.opacity(0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    linePath(points: points)
                        .stroke(color, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                } else {
                    // Grundlinie solange weniger als zwei Messpunkte vorliegen.
                    Path { path in
                        let y = proxy.size.height - 2
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                    }
                    .stroke(color.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
            }
        }
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard values.count >= 2, size.width > 0, size.height > 0 else { return [] }
        let maxVal = max(values.max() ?? 0, 1e-6)
        let topInset: CGFloat = 4
        let bottomInset: CGFloat = 2
        let usableHeight = max(1, size.height - topInset - bottomInset)
        let stepX = size.width / CGFloat(values.count - 1)
        return values.enumerated().map { index, value in
            let ratio = min(max(value / maxVal, 0), 1)
            let x = CGFloat(index) * stepX
            let y = topInset + usableHeight * (1 - CGFloat(ratio))
            return CGPoint(x: x, y: y)
        }
    }

    private func linePath(points: [CGPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: first)
            Self.addCurve(to: &path, points: points)
        }
    }

    /// Weiche Kurve durch alle Messpunkte; waagerechte Stützpunkte verhindern Überschwinger.
    private static func addCurve(to path: inout Path, points: [CGPoint]) {
        for (previous, point) in zip(points, points.dropFirst()) {
            let middle = (previous.x + point.x) / 2
            path.addCurve(to: point, control1: CGPoint(x: middle, y: previous.y),
                          control2: CGPoint(x: middle, y: point.y))
        }
    }

    private func areaPath(points: [CGPoint], height: CGFloat) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: first)
            Self.addCurve(to: &path, points: points)
            path.addLine(to: CGPoint(x: last.x, y: height))
            path.addLine(to: CGPoint(x: first.x, y: height))
            path.closeSubpath()
        }
    }
}

/// Einzelner Balken im `WidgetBarChart`.
nonisolated struct WidgetBarItem: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let value: Double
    /// Ausgeschriebener Wert über dem Balken, ersetzt die y-Achse.
    let valueLabel: String
    /// Gedimmt für laufende bzw. unvollständige Zeiträume (z. B. heute).
    var isDimmed: Bool = false
}

/// Balkendiagramm im Stil von Apple Bildschirmzeit.
struct WidgetBarChart: View {
    let items: [WidgetBarItem]
    var color: Color = WidgetPalette.green

    var body: some View {
        let maxValue = max(items.map(\.value).max() ?? 0, 1e-6)

        GeometryReader { proxy in
            let labelHeight: CGFloat = 18
            let valueHeight: CGFloat = 18
            let barAreaHeight = max(16, proxy.size.height - labelHeight - valueHeight - 10)

            HStack(alignment: .bottom, spacing: 10) {
                ForEach(items) { item in
                    let ratio = max(0, min(1, item.value / maxValue))
                    // Höhe maßstäblich ab null; leere Tage behalten einen dünnen Strich als Grundlinie.
                    let barHeight = max(3, barAreaHeight * CGFloat(ratio))
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        Text(item.valueLabel)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(item.value > 0 ? .white : WidgetPalette.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(height: valueHeight)
                            .padding(.bottom, 4)
                        RoundedRectangle(cornerRadius: min(7, barHeight / 2), style: .continuous)
                            .fill(LinearGradient(colors: [color.mix(with: .white, by: 0.18), color.opacity(0.55)],
                                                 startPoint: .top, endPoint: .bottom))
                            .opacity(item.isDimmed ? 0.5 : 1)
                            .frame(maxWidth: 46)
                            .frame(height: barHeight)
                            .animation(DeckMotion.value, value: ratio)
                        Text(item.label)
                            .font(.system(size: 12))
                            .foregroundStyle(WidgetPalette.secondaryText)
                            .lineLimit(1)
                            .frame(height: labelHeight)
                            .padding(.top, 6)
                    }
                    .accessibilityElement(children: .combine)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Listen, Buttons, Chips, Regler, Platzhalter

/// Kompakte Listenzeile mit linker Beschriftung, rechtem Wert und optionaler Trennlinie.
struct WidgetListRow: View {
    let title: String
    let value: String
    var valueColor: Color = WidgetPalette.secondaryText
    var showDivider: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Text(value)
                    .font(.system(size: 13.5, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .padding(.vertical, 6)

            if showDivider {
                Rectangle()
                    .fill(WidgetPalette.separator)
                    .frame(height: 0.5)
            }
        }
    }
}

/// Kapselförmiger Aktions-Button (z. B. Starten, Pause, Station).
struct CapsuleButton: View {
    let title: String
    var symbol: String? = nil
    var background: Color = Color.white.opacity(0.14)
    var foreground: Color = .white
    var isLoading: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isLoading {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(foreground)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 9)
            .background(background, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 0.75))
            .foregroundStyle(foreground)
        }
        .buttonStyle(.pressable(scale: 0.95))
        .disabled(isDisabled || isLoading)
    }
}

/// Auswahl-Chip im Kapselstil (z. B. Roborock-Räume).
struct Chip: View {
    let title: String
    let selected: Bool
    var accent: Color = WidgetPalette.cyan
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(
                    selected ? accent.opacity(0.25) : Color.white.opacity(0.1),
                    in: Capsule()
                )
                .overlay(Capsule().strokeBorder(selected ? accent.opacity(0.6) : .white.opacity(0.08), lineWidth: 0.75))
                .foregroundStyle(selected ? accent : .white)
                .animation(DeckMotion.snappy, value: selected)
        }
        .buttonStyle(.pressable(scale: 0.95))
    }
}

/// Vertikaler Schieberegler im Stil des iOS-Kontrollzentrums.
struct VerticalLevelSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    var label: String
    /// Ausgeschaltet: neutraler, gedimmter Füllstand statt leuchtender Fläche.
    var isOn = true
    var tint: Color = .white
    var onCommit: () -> Void

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    var body: some View {
        GeometryReader { proxy in
            let height = max(1, proxy.size.height)
            let fillHeight = height * CGFloat(fraction)
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

            ZStack(alignment: .bottomLeading) {
                shape.fill(Color.white.opacity(0.08))

                Rectangle()
                    .fill(LinearGradient(
                        colors: isOn ? [tint.mix(with: .white, by: 0.55), tint]
                                     : [.white.opacity(0.20), .white.opacity(0.12)],
                        startPoint: .top, endPoint: .bottom))
                    .overlay(alignment: .top) {
                        Capsule().fill(.white.opacity(isOn ? 0.75 : 0.3))
                            .frame(width: 34, height: 4).padding(.top, 8)
                    }
                    .frame(height: fillHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                Text(label)
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isOn && fillHeight > 26 ? .black.opacity(0.8) : .white)
                    .contentTransition(.numericText())
                    .padding(.leading, 12)
                    .padding(.bottom, 10)
            }
            .clipShape(shape)
            .contentShape(shape)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let ratio = 1 - min(max(drag.location.y / height, 0), 1)
                        let span = range.upperBound - range.lowerBound
                        value = (range.lowerBound + Double(ratio) * span).rounded()
                    }
                    .onEnded { _ in
                        onCommit()
                    }
            )
        }
    }
}

/// Platzhalter, wenn Daten fehlen oder ein Helfer nicht eingerichtet ist.
struct WidgetPlaceholder: View {
    let title: String
    var symbol: String? = nil
    var reason: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetLabel(title: title, symbol: symbol)
            BigValue(value: "–")
            Spacer(minLength: 4)
            Text(reason)
                .font(.system(size: 13))
                .foregroundStyle(WidgetPalette.secondaryText)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Schmale Hinweis- oder Fehlerzeile unter einem Abschnittstitel.
struct WidgetSectionNotice: View {
    let symbol: String
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
            Text(text)
                .font(.system(size: 13))
                .lineLimit(2)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
