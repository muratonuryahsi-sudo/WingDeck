//
//  DetailSheet.swift
//  WingDeck
//
//  Eigenes Glas-Detailblatt und iOS-Alert-artige Bestätigungs-/Eingabe-Overlays
//  für das nicht aktivierende Deck-Fenster.
//

import CoreGraphics
import Observation
import AppKit
import SwiftUI

/// Zentraler Zustand für modale Bestätigungen und Eingaben über dem gesamten Fenster (auch über Detailblättern).
@Observable
final class ModalPresenter {
    struct PlugConfirmation: Equatable {
        let plug: PlugReading
        let on: Bool
    }

    struct PRMergeConfirmation: Equatable {
        let pr: PullRequest
        var method: MergeMethod
        var deleteBranch: Bool
    }

    var plugConfirmation: PlugConfirmation?
    var robotStartConfirmation = false
    var showMonitors = false
    var saveLightPreset = false
    var prMergeConfirmation: PRMergeConfirmation?
    var prApproveConfirmation: PullRequest?

    var hasActiveModal: Bool {
        plugConfirmation != nil
            || robotStartConfirmation
            || showMonitors
            || saveLightPreset
            || prMergeConfirmation != nil
            || prApproveConfirmation != nil
    }

    func dismissAll() {
        plugConfirmation = nil
        robotStartConfirmation = false
        showMonitors = false
        saveLightPreset = false
        prMergeConfirmation = nil
        prApproveConfirmation = nil
    }
}

/// Schwebendes Glas-Detailblatt für einen Abschnitt. Schließt per X-Button, Tippen daneben oder Escape.
struct DetailSheet<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil
    /// Optionales Bild statt SF-Symbol (z. B. Emblem eines KI-Tools).
    var iconImage: NSImage? = nil
    var accent: Color = WidgetPalette.blue
    var isBlockedByModal: Bool = false
    let onClose: () -> Void
    @ViewBuilder let content: Content

    init(
        title: String,
        subtitle: String? = nil,
        symbol: String? = nil,
        iconImage: NSImage? = nil,
        accent: Color = WidgetPalette.blue,
        isBlockedByModal: Bool = false,
        onClose: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.iconImage = iconImage
        self.accent = accent
        self.isBlockedByModal = isBlockedByModal
        self.onClose = onClose
        self.content = content()
    }

    var body: some View {
        GeometryReader { proxy in
            let maxPanelWidth = min(max(320, proxy.size.width - 48), 900)
            // Auf niedrigen Displays bleibt die Schließen-Taste unterhalb der Uhr.
            let maxPanelHeight = min(820, max(0, proxy.size.height - 100))
            let offset = max(0, 68 - (proxy.size.height - maxPanelHeight) / 2)
            let panelShape = RoundedRectangle(cornerRadius: 28, style: .continuous)

            ZStack {
                Color.black.opacity(0.62)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !isBlockedByModal { onClose() }
                    }

                VStack(spacing: 0) {
                    header
                    Rectangle()
                        .fill(WidgetPalette.separator)
                        .frame(height: 0.5)
                    content
                        .padding(22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: maxPanelWidth, height: maxPanelHeight, alignment: .topLeading)
                .background(.ultraThinMaterial, in: panelShape)
                .background(WidgetPalette.cardPlain.opacity(0.78), in: panelShape)
                .clipShape(panelShape)
                .overlay(panelShape.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.55), radius: 36, y: 18)
                .offset(y: offset)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .onKeyPress(.escape) {
            guard !isBlockedByModal else { return .ignored }
            onClose()
            return .handled
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let iconImage {
                Image(nsImage: iconImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 34, height: 34)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.18), in: Circle())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.85))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.12), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Schließen")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
    }
}

/// iOS-Alert-artiges Bestätigungs-Overlay für kritische Aktionen (Steckdose schalten, Reinigung starten).
struct AlertConfirmOverlay: View {
    enum ConfirmStyle: Equatable {
        case accent(Color)
        case destructive
    }

    let title: String
    let message: String
    var detail: String? = nil
    var symbol: String? = nil
    var symbolColor: Color = WidgetPalette.blue
    let confirmTitle: String
    var cancelTitle: String = "Abbrechen"
    var confirmStyle: ConfirmStyle = .accent(WidgetPalette.green)
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onCancel)

            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(symbolColor)
                            .padding(.bottom, 2)
                    }
                    Text(title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(message)
                        .font(.system(size: 13.5))
                        .foregroundStyle(isDestructive ? Color.white.opacity(0.9) : WidgetPalette.secondaryText)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 22)

                Rectangle()
                    .fill(WidgetPalette.separator)
                    .frame(height: 0.5)

                HStack(spacing: 0) {
                    Button(action: onCancel) {
                        Text(cancelTitle)
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(WidgetPalette.blue)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Rectangle()
                        .fill(WidgetPalette.separator)
                        .frame(width: 0.5, height: 48)

                    Button(action: onConfirm) {
                        Text(confirmTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(confirmForeground)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 340)
            .background(.ultraThinMaterial, in: shape)
            .background(Color(red: 36 / 255, green: 36 / 255, blue: 38 / 255).opacity(0.84), in: shape)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(
                    isDestructive ? WidgetPalette.red.opacity(0.45) : Color.white.opacity(0.16),
                    lineWidth: 0.75
                )
            )
            .shadow(color: .black.opacity(0.55), radius: 30, y: 14)
            .padding(24)
        }
        .onKeyPress(.escape) {
            onCancel()
            return .handled
        }
    }

    private var isDestructive: Bool {
        if case .destructive = confirmStyle { return true }
        return false
    }

    private var confirmForeground: Color {
        switch confirmStyle {
        case .accent(let color): color
        case .destructive: WidgetPalette.red
        }
    }
}

/// iOS-Alert-artiges Eingabe-Overlay zum Speichern einer Licht-Voreinstellung über dem gesamten Fenster.
struct SavePresetOverlay: View {
    @Binding var name: String
    let summary: String
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let isValid = !name.trimmingCharacters(in: .whitespaces).isEmpty

        ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onCancel)

            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Text("Voreinstellung speichern")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(summary)
                        .font(.system(size: 13))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .multilineTextAlignment(.center)
                    TextField("Name", text: $name)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { if isValid { onSave() } }
                }
                .padding(20)

                Rectangle().fill(WidgetPalette.separator).frame(height: 0.5)

                HStack(spacing: 0) {
                    Button(action: onCancel) {
                        Text("Abbrechen")
                            .font(.system(size: 16))
                            .foregroundStyle(WidgetPalette.blue)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Rectangle().fill(WidgetPalette.separator).frame(width: 0.5, height: 48)

                    Button(action: onSave) {
                        Text("Speichern")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isValid ? WidgetPalette.green : WidgetPalette.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isValid)
                }
            }
            .frame(maxWidth: 340)
            .background(.ultraThinMaterial, in: shape)
            .background(Color(red: 36 / 255, green: 36 / 255, blue: 38 / 255).opacity(0.84), in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.55), radius: 30, y: 14)
            .padding(24)
        }
        .onKeyPress(.escape) {
            onCancel()
            return .handled
        }
    }
}

/// iOS-Alert-artiges Bestätigungs-Overlay zum Mergen eines Pull Requests mit Methodenwahl und Branch-Option.
struct PRMergeConfirmOverlay: View {
    let pr: PullRequest
    let displayRepo: String
    @Binding var method: MergeMethod
    @Binding var deleteBranch: Bool
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        ZStack {
            Color.black.opacity(0.58)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onCancel)

            VStack(alignment: .leading, spacing: 18) {
                header
                if pr.mergeMethods.count > 1 {
                    methodList
                }
                deleteBranchRow
                buttons
            }
            .padding(22)
            .frame(width: 440)
            .background(Color(red: 0.086, green: 0.106, blue: 0.133), in: shape)   // GitHub dunkel #161b22
            .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.55), radius: 30, y: 14)
            .padding(24)
        }
        .onKeyPress(.escape) {
            onCancel()
            return .handled
        }
    }

    /// Kopf wie auf GitHub: PR-Symbol, Repo #Nummer, Titel, Branches.
    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "arrow.triangle.merge")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(GitHubColors.open, in: Circle())

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(displayRepo)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(GitHubColors.link)
                    Text("#\(pr.number)")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                Text(pr.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    branchChip(pr.headRef)
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(WidgetPalette.secondaryText)
                    branchChip(pr.baseRef)
                }
                .padding(.top, 2)
            }
        }
    }

    private func branchChip(_ name: String) -> some View {
        Text(name)
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .foregroundStyle(GitHubColors.link)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(GitHubColors.link.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    /// Methodenwahl als Liste mit Auswahlpunkt und Erklärung (wie das Merge-Menü auf GitHub).
    private var methodList: some View {
        VStack(spacing: 0) {
            ForEach(Array(pr.mergeMethods.enumerated()), id: \.element) { index, option in
                if index > 0 {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                }
                Button { method = option } label: {
                    HStack(spacing: 12) {
                        Image(systemName: method == option ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 17))
                            .foregroundStyle(method == option ? GitHubColors.open : WidgetPalette.secondaryText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(option.title)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(option.detail)
                                .font(.system(size: 12))
                                .foregroundStyle(WidgetPalette.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(method == option ? GitHubColors.open.opacity(0.10) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
    }

    private var deleteBranchRow: some View {
        Button { deleteBranch.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: deleteBranch ? "checkmark.square.fill" : "square")
                    .font(.system(size: 18))
                    .foregroundStyle(deleteBranch ? GitHubColors.open : WidgetPalette.secondaryText)
                Text("Branch ")
                    .foregroundStyle(.white)
                + Text(pr.headRef).font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundStyle(GitHubColors.link)
                + Text(" danach löschen").foregroundStyle(.white)
                Spacer(minLength: 0)
            }
            .font(.system(size: 14))
            .lineLimit(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Text("Abbrechen")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: onConfirm) {
                HStack(spacing: 7) {
                    Image(systemName: method.symbol)
                        .font(.system(size: 14, weight: .bold))
                    Text(method.actionTitle)
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(Color(red: 0.137, green: 0.525, blue: 0.212), in: RoundedRectangle(cornerRadius: 12, style: .continuous)) // #238636
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}
