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

    var siteStop: LocalSiteStore.StopRequest?
    var plugConfirmation: PlugConfirmation?
    var robotStartConfirmation = false
    var showMonitors = false
    var showSleepTimer = false
    var saveLightPreset = false
    var plugRename: PlugReading?
    var prMergeConfirmation: PRMergeConfirmation?
    var prApproveConfirmation: PullRequest?

    var hasActiveModal: Bool {
        siteStop != nil
            || plugConfirmation != nil
            || robotStartConfirmation
            || showMonitors
            || showSleepTimer
            || saveLightPreset
            || plugRename != nil
            || prMergeConfirmation != nil
            || prApproveConfirmation != nil
    }

    func dismissAll() {
        siteStop = nil
        plugConfirmation = nil
        robotStartConfirmation = false
        showMonitors = false
        showSleepTimer = false
        saveLightPreset = false
        plugRename = nil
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

    @State private var contentHeight: CGFloat?
    private static var headerHeight: CGFloat { 78 }

    var body: some View {
        GeometryReader { proxy in
            let panelWidth = min(max(320, proxy.size.width - 48), 940)
            // Auf niedrigen Displays bleibt die Schließen-Taste unterhalb der Uhr.
            let maxPanelHeight = min(900, max(0, proxy.size.height - 100))
            // Kurze Inhalte bekommen ein passendes, kein halbleeres Blatt.
            let panelHeight = min(maxPanelHeight, contentHeight.map { $0 + Self.headerHeight } ?? maxPanelHeight)
            let offset = max(0, 68 - (proxy.size.height - panelHeight) / 2)

            ZStack {
                DialogScrim {
                    if !isBlockedByModal { onClose() }
                }

                VStack(spacing: 0) {
                    header
                        .frame(height: Self.headerHeight)
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: panelWidth, height: panelHeight, alignment: .topLeading)
                .onPreferenceChange(DetailHeightKey.self) { height in
                    guard let height else { return }
                    if contentHeight == nil {
                        contentHeight = height
                    } else {
                        withAnimation(DeckMotion.present) { contentHeight = height }
                    }
                }
                .dialogPanel(radius: 30, accent: accent)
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
                    .frame(width: 42, height: 42)
            } else if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(accent.mix(with: .white, by: 0.25))
                    .frame(width: 42, height: 42)
                    .background(accent.opacity(0.20), in: .rect(cornerRadius: 13, style: .continuous))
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
            RoundIconButton(symbol: "xmark", label: "Schließen", action: onClose)
        }
        .padding(.horizontal, 22)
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
        ZStack {
            DialogScrim(onTap: onCancel)

            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(symbolColor)
                            .frame(width: 66, height: 66)
                            .background(symbolColor.opacity(0.16), in: Circle())
                            .padding(.bottom, 6)
                    }
                    Text(title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                    Text(message)
                        .font(.system(size: 14))
                        .foregroundStyle(isDestructive ? Color.white.opacity(0.9) : WidgetPalette.secondaryText)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.top, 2)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)

                HStack(spacing: 10) {
                    DialogButton(title: cancelTitle, action: onCancel)
                    DialogButton(title: confirmTitle, fill: confirmFill,
                                 foreground: isDestructive ? .white : .black, action: onConfirm)
                }
            }
            .padding(22)
            .frame(width: 380)
            .dialogPanel(accent: symbolColor)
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

    private var confirmFill: Color {
        switch confirmStyle {
        case .accent(let color): color
        case .destructive: WidgetPalette.red
        }
    }
}

/// iOS-Alert-artiges Eingabe-Overlay für einen Namen (Licht-Voreinstellung, Steckdose) über dem gesamten Fenster.
struct NameInputOverlay: View {
    let title: String
    var accent: Color = WidgetPalette.orange
    var allowsEmpty = false
    @Binding var name: String
    let summary: String
    let onCancel: () -> Void
    let onSave: () -> Void

    var body: some View {
        let isValid = allowsEmpty || !name.trimmingCharacters(in: .whitespaces).isEmpty

        ZStack {
            DialogScrim(onTap: onCancel)

            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                    Text(summary)
                        .font(.system(size: 14))
                        .foregroundStyle(WidgetPalette.secondaryText)
                        .multilineTextAlignment(.center)
                }
                TextField("Name", text: $name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(.white.opacity(0.08), in: .rect(cornerRadius: 14, style: .continuous))
                    .onSubmit { if isValid { onSave() } }
                HStack(spacing: 10) {
                    DialogButton(title: "Abbrechen", action: onCancel)
                    DialogButton(title: "Speichern", fill: WidgetPalette.green, foreground: .black, action: onSave)
                        .disabled(!isValid)
                }
            }
            .padding(22)
            .frame(width: 380)
            .dialogPanel(accent: accent)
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
        ZStack {
            DialogScrim(onTap: onCancel)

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
            .dialogPanel(accent: GitHubColors.open)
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
                .buttonStyle(.pressable)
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
        .buttonStyle(.pressable)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            DialogButton(title: "Abbrechen", action: onCancel)
            DialogButton(title: method.actionTitle, symbol: method.symbol,
                         fill: Color(red: 0.137, green: 0.525, blue: 0.212), action: onConfirm) // #238636
        }
    }
}
