//
//  DeckStyle.swift
//  WingDeck
//
//  Gemeinsame Designsprache: Bewegungen, Kartenfläche und Druck-Feedback.
//

import SwiftUI

/// Einheitliche Bewegungskurven. Alles, was der Nutzer auslöst, federt; Messwerte gleiten.
enum DeckMotion {
    /// Auswahl, Seitenwechsel und Schalter.
    static let snappy = Animation.spring(response: 0.36, dampingFraction: 0.82)
    /// Einblenden von Blättern und Dialogen.
    static let present = Animation.spring(response: 0.42, dampingFraction: 0.86)
    /// Direktes Druck-Feedback.
    static let press = Animation.spring(response: 0.22, dampingFraction: 0.68)
    /// Ringe, Balken und Zahlen bei neuen Messwerten.
    static let value = Animation.smooth(duration: 0.7)

    /// Animiert Messwerte erst ab 5-%-Schritten. Sonst liefe alle zwei Sekunden für jedes Zittern eine volle Animation.
    static func step(_ fraction: Double) -> Int { Int((fraction * 20).rounded()) }
}

/// Halbtransparente Kartenfläche: Der Seitenverlauf scheint durch, eine Lichtkante oben gibt Tiefe.
/// Bewusst ohne Material-Unschärfe, damit das Dashboard auch über Sidecar flüssig bleibt.
struct CardSurface: ViewModifier {
    let radius: CGFloat
    var tint: Color? = nil
    /// Hervorgehobene Karten (z. B. „wartet“) bekommen eine farbige Kante.
    var isHighlighted = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(WidgetPalette.cardBase)
                    shape.fill(
                        LinearGradient(colors: [.white.opacity(0.085), .white.opacity(0.03)],
                                       startPoint: .top, endPoint: .bottom)
                    )
                    if let tint {
                        shape.fill(
                            LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0.04)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                    }
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.22), radius: 14, y: 7)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: isHighlighted
                            ? [(tint ?? .white).opacity(0.85), (tint ?? .white).opacity(0.25)]
                            : [.white.opacity(0.20), .white.opacity(0.05)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: isHighlighted ? 1.2 : 0.75
                )
                .allowsHitTesting(false)
            }
    }
}

extension View {
    /// Standardfläche für Karten mit eigenem Eckenradius.
    func cardSurface(radius: CGFloat, tint: Color? = nil, isHighlighted: Bool = false) -> some View {
        modifier(CardSurface(radius: radius, tint: tint, isHighlighted: isHighlighted))
    }

    /// Karten mit inhaltsabhängiger Höhe im selben Raster wie die übrigen Widgets.
    func deckSurface(_ grid: WidgetGrid) -> some View {
        clipShape(RoundedRectangle(cornerRadius: grid.cornerRadius, style: .continuous))
            .cardSurface(radius: grid.cornerRadius)
    }

    /// Schwebende Glasfläche für Leiste, Uhr und Hinweise.
    func floatingGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        glassEffect(.regular.tint(Color.black.opacity(0.28)).interactive(interactive), in: shape)
            .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
    }

}

/// Druck- und Zeiger-Feedback für Karten und Tasten.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration, scale: scale)
    }

    private struct PressableBody: View {
        let configuration: Configuration
        let scale: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false

        var body: some View {
            configuration.label
                .opacity(isEnabled ? 1 : 0.5)
                .brightness(configuration.isPressed ? 0.05 : (hovered ? 0.025 : 0))
                .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
                .animation(DeckMotion.press, value: configuration.isPressed)
                .animation(.easeOut(duration: 0.18), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
    static func pressable(scale: CGFloat) -> PressableStyle { PressableStyle(scale: scale) }
}

/// Beschriftete Taste in Dialogen, unabhängig von der Akzentfarbe des Systems.
struct DialogButtonStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        PressableStyle().makeBody(configuration: configuration)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(isProminent ? WidgetPalette.indigo.opacity(0.75) : .white.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
            .modifier(DimWhenDisabled())
    }

    private struct DimWhenDisabled: ViewModifier {
        @Environment(\.isEnabled) private var isEnabled
        func body(content: Content) -> some View { content.opacity(isEnabled ? 1 : 0.5) }
    }
}

extension ButtonStyle where Self == DialogButtonStyle {
    static var dialog: DialogButtonStyle { DialogButtonStyle() }
    static var dialogProminent: DialogButtonStyle { DialogButtonStyle(isProminent: true) }
}

/// Atmender Punkt für laufende Arbeit. Steht bei „Bewegung reduzieren“ still.
struct PulsingDot: View {
    let color: Color
    var size: CGFloat = 7
    var isActive = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if isActive && !reduceMotion {
            PulseLayer(color: NSColor(color)).frame(width: size, height: size)
        } else {
            Circle().fill(color).frame(width: size, height: size)
        }
    }
}

/// Core Animation pulsiert im Render-Server. SwiftUI würde dafür in jedem Bild den View-Graphen neu berechnen.
private struct PulseLayer: NSViewRepresentable {
    let color: NSColor

    func makeNSView(context: Context) -> DotView { DotView() }
    func updateNSView(_ view: DotView, context: Context) { view.color = color.cgColor }

    final class DotView: NSView {
        private let dot = CALayer()
        var color: CGColor? {
            didSet { dot.backgroundColor = color; dot.shadowColor = color }
        }

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = false
            dot.shadowOpacity = 0.7
            dot.shadowRadius = 4
            dot.shadowOffset = .zero
            layer?.addSublayer(dot)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("Nicht unterstützt") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            dot.frame = bounds
            dot.cornerRadius = bounds.height / 2
            CATransaction.commit()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.35
            pulse.duration = 1.1
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            dot.add(pulse, forKey: "pulse")
        }
    }
}

// MARK: - Dialoge und Detailblätter

/// Abdunklung hinter Blättern; Tippen daneben schließt.
struct DialogScrim: View {
    let onTap: () -> Void

    var body: some View {
        Color.black.opacity(0.6)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
    }
}

/// Einheitliche Blattfläche mit Akzentschimmer im Kopf und federndem Auftritt.
private struct DialogPanel: ViewModifier {
    let radius: CGFloat
    let accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(WidgetPalette.cardPlain)
                    shape.fill(LinearGradient(colors: [.white.opacity(0.05), .clear], startPoint: .top, endPoint: .center))
                    shape.fill(RadialGradient(colors: [accent.opacity(0.20), .clear],
                                              center: .topLeading, startRadius: 0, endRadius: 420))
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0.07)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.5), radius: 40, y: 20)
            .scaleEffect(isShown || reduceMotion ? 1 : 0.93)
            .offset(y: isShown || reduceMotion ? 0 : 18)
            .onAppear {
                withAnimation(DeckMotion.present) { isShown = true }
            }
    }
}

extension View {
    func dialogPanel(radius: CGFloat = 28, accent: Color = WidgetPalette.blue) -> some View {
        modifier(DialogPanel(radius: radius, accent: accent))
    }
}

/// Breite Dialog-Taste mit gut treffbarer Fläche.
struct DialogButton: View {
    let title: String
    var symbol: String? = nil
    var fill: Color = .white.opacity(0.10)
    var foreground: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .bold)) }
                Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(fill, in: .rect(cornerRadius: 15, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }
}

/// Runde Symboltaste in Kopfzeilen.
struct RoundIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 40
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: size, height: size)
                .background(.white.opacity(0.10), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.pressable(scale: 0.9))
        .accessibilityLabel(label)
    }
}

/// Meldet dem Detailblatt die Inhaltshöhe, damit kurze Inhalte kein leeres Blatt erzeugen.
struct DetailHeightKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// Scrollbereich für Detailblätter.
struct DetailScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat?

    var body: some View {
        ScrollView(showsIndicators: false) {
            content
                .padding(.horizontal, 22)
                .padding(.top, 4)
                .padding(.bottom, 22)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .preference(key: DetailHeightKey.self, value: height)
    }
}

// MARK: - Balken und Regler

/// Waagerechter Füllstand, gleitet bei neuen Werten.
struct MeterBar: View {
    let fraction: Double
    var tint: Color = WidgetPalette.blue
    var height: CGFloat = 8

    var body: some View {
        let clamped = min(max(fraction, 0), 1)
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.09))
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.75), tint.mix(with: .white, by: 0.2)],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: clamped > 0 ? max(height, proxy.size.width * clamped) : 0)
            }
        }
        .frame(height: height)
        .animation(DeckMotion.value, value: DeckMotion.step(clamped))
    }
}

/// Kräftiger waagerechter Regler für Finger und Zeiger.
struct DeckSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let label: String
    var tint: Color = .white
    /// Eigener Verlauf (z. B. Farbtemperatur); sonst Füllung bis zum Griff.
    var track: LinearGradient? = nil
    var height: CGFloat = 34
    var onCommit: () -> Void = {}
    @Environment(\.isEnabled) private var isEnabled
    @State private var isDragging = false

    private var fraction: Double {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? min(max((value - range.lowerBound) / span, 0), 1) : 0
    }

    var body: some View {
        GeometryReader { proxy in
            let travel = max(1, proxy.size.width - height)
            let x = travel * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.09))
                if let track {
                    Capsule().fill(track).opacity(0.85)
                } else {
                    Capsule()
                        .fill(LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.85)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: x + height)
                }
                Circle().fill(.white)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                    .padding(isDragging ? 1.5 : 3.5)
                    .frame(width: height, height: height)
                    .offset(x: x)
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        let ratio = min(max((drag.location.x - height / 2) / travel, 0), 1)
                        value = (range.lowerBound + ratio * (range.upperBound - range.lowerBound)).rounded()
                    }
                    .onEnded { _ in
                        isDragging = false
                        onCommit()
                    }
            )
        }
        .frame(height: height)
        .opacity(isEnabled ? 1 : 0.4)
        .animation(DeckMotion.press, value: isDragging)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value.rounded()))")
        .accessibilityAdjustableAction { direction in
            let step = max(1, (range.upperBound - range.lowerBound) / 20)
            let next = value + (direction == .increment ? step : -step)
            value = min(max(next, range.lowerBound), range.upperBound).rounded()
            onCommit()
        }
    }
}
