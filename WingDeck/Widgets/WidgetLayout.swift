//
//  WidgetLayout.swift
//  WingDeck
//
//  Rasterberechnung für Apple-ähnliche Widgets (quer 4 Spalten, hochkant 2 Spalten).
//

import CoreGraphics
import SwiftUI

/// Widget-Größen analog zu iOS/iPadOS.
nonisolated enum WidgetSize: Equatable, Hashable, Sendable {
    /// 1×1.
    case small
    /// 2×1 quer; im Hochformat volle Breite.
    case medium
    /// 2×2.
    case large
}

/// Berechnet Spaltenzahl, Abstände, Spaltenbreite, Kartenmaße und Eckenradius aus der Fensterbreite.
nonisolated struct WidgetGrid: Equatable, Sendable {
    let containerWidth: CGFloat
    let orientation: Orientation
    let columns: Int
    let margin: CGFloat
    let spacing: CGFloat
    let columnWidth: CGFloat
    let cornerRadius: CGFloat
    /// Zeilenhöhe einer 1×1-Karte.
    let rowHeight: CGFloat

    init(containerWidth: CGFloat, orientation: Orientation) {
        self.containerWidth = max(0, containerWidth)
        self.orientation = orientation
        self.columns = orientation == .portrait ? 2 : 4
        self.margin = orientation == .portrait ? 24 : 40
        self.spacing = orientation == .portrait ? 16 : 20

        let totalSpacing = CGFloat(columns - 1) * spacing
        let available = max(0, self.containerWidth - 2 * margin - totalSpacing)
        self.columnWidth = available / CGFloat(columns)
        // Eckenradius proportional zur Spaltenbreite (≈ 11 %, entspricht 24 pt bei 215 pt), höchstens 30 pt.
        self.cornerRadius = min(30, (self.columnWidth * 0.1116).rounded())
        // Breite Spalten ergeben flachere Karten, damit Inhalte nicht in leeren Quadraten stehen.
        self.rowHeight = min(self.columnWidth, min(232, max(215, self.columnWidth * 0.78)))
    }

    /// Nutzbare Inhaltsbreite ohne Außenränder.
    var contentWidth: CGFloat {
        max(0, containerWidth - 2 * margin)
    }

    /// Spaltenanzahl je Widget-Größe. Im Hochformat entspricht 2 der vollen Breite.
    func columnSpan(for size: WidgetSize) -> Int {
        switch size {
        case .small: 1
        case .medium, .large: 2
        }
    }

    /// Zeilenanzahl je Widget-Größe.
    func rowSpan(for size: WidgetSize) -> Int {
        switch size {
        case .small, .medium: 1
        case .large: 2
        }
    }

    /// Exakte Kartengröße in Punkten.
    func frame(for size: WidgetSize) -> CGSize {
        let cols = CGFloat(columnSpan(for: size))
        let rows = CGFloat(rowSpan(for: size))
        let width = cols * columnWidth + (cols - 1) * spacing
        let height = rows * rowHeight + (rows - 1) * spacing
        return CGSize(width: max(0, width), height: max(0, height))
    }

    /// Standard-Raster als Fallback für die SwiftUI-Environment.
    static let `default` = WidgetGrid(containerWidth: 1000, orientation: .landscape)
}

// MARK: - SwiftUI-Environment

private struct WidgetGridKey: EnvironmentKey {
    static let defaultValue: WidgetGrid = .default
}

extension EnvironmentValues {
    var widgetGrid: WidgetGrid {
        get { self[WidgetGridKey.self] }
        set { self[WidgetGridKey.self] = newValue }
    }
}
