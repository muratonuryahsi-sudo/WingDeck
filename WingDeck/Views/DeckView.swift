//
//  DeckView.swift
//  WingDeck
//
//  Hauptansicht: drei Seiten (Mac · Zuhause · Deck) mit je eigenem vertikal scrollendem
//  Widget-Feed, schwebender Glas-Leiste oben, Wischgeste und seitenspezifischer Tönung.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Hauptansicht des Dashboards: drei Seiten (Mac, Zuhause und Deck), pro Seite ein vertikaler Feed,
/// schwebende Kapsel-Leiste mit Segmentschalter und Abschnitts-Chips der aktiven Seite.
struct DeckView: View {
    private enum ActiveDetail: Equatable {
        case section(DeckSection)
        case agentSession(AgentSession)
        case pullRequest(PullRequest)
    }

    @Environment(DisplayManager.self) private var displays
    @Environment(AgentStore.self) private var agents
    @Environment(PullRequestStore.self) private var pullRequests
    @Environment(SystemStatsProvider.self) private var systemStats
    @Environment(PlugStore.self) private var plugs
    @Environment(RobotStore.self) private var robot
    @Environment(LightController.self) private var light
    @Environment(DeckConfigStore.self) private var deckStore
    @State private var selectedArea = DeckArea.audio
    @State private var deckJump: DeckJump?
    @State private var followsDeckScroll = true
    @Environment(DeckLiveState.self) private var liveState
    @Environment(\.openSettings) private var openSettings
    let runner: ActionRunner

    private let navigation = DeckNavigation.shared

    @State private var modals = ModalPresenter()
    @State private var newPresetName = ""
    /// Geöffnetes Detailblatt.
    @State private var activeDetail: ActiveDetail?
    /// Fehlermeldung der letzten PR-Aktion im geöffneten Detailblatt.
    @State private var prActionError: String?

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)
            let grid = WidgetGrid(containerWidth: proxy.size.width, orientation: orientation)

            ZStack(alignment: .top) {
                DeckBackground(page: navigation.activePage)

                ZStack {
                    PageFeedView(
                        page: navigation.activePage,
                        grid: grid,
                        navigation: navigation,
                        deckJump: deckJump,
                        followsDeckScroll: $followsDeckScroll,
                        subtitle: { subtitle(for: $0) }
                    ) { section in
                        sectionContent(section)
                    }
                    .id(navigation.activePage)
                    .onPreferenceChange(DeckAreaPositions.self) { positions in
                        guard navigation.activePage == .deck, !positions.isEmpty else { return }
                        guard followsDeckScroll || positions[selectedArea] == nil else { return }
                        let current = DeckArea.allCases.last { (positions[$0] ?? .infinity) <= 150 } ?? .audio
                        if selectedArea != current { selectedArea = current }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .animation(.easeInOut(duration: 0.3), value: navigation.activePage)
                .simultaneousGesture(pageSwipeGesture)

                floatingBar
                    .padding(.top, 14)
                    .padding(.horizontal, grid.margin)

                if let detail = activeDetail {
                    detailOverlay(for: detail, orientation: orientation)
                        .transition(.opacity)
                        .zIndex(10)
                }

                modalOverlays
                    .zIndex(20)
            }
            .environment(\.widgetGrid, grid)
            .environment(modals)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .foregroundStyle(.white)
        .onChange(of: navigation.scrollRequest) { _, request in
            guard request != nil else { return }
            dismissOverlays()
        }
        .onAppear {
            liveState.setActive(navigation.activePage == .deck)
        }
        .onChange(of: navigation.activePage) { _, page in
            selectedArea = .audio
            followsDeckScroll = true
            liveState.setActive(page == .deck)
        }
        .onDisappear {
            liveState.setActive(false)
        }
    }

    // MARK: - Seitenwechsel & Gesten

    private var pageSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 28, coordinateSpace: .local)
            .onEnded { value in
                guard activeDetail == nil, !modals.hasActiveModal else { return }
                guard let target = PageSwipeDetector.targetPage(
                    from: navigation.activePage,
                    translation: value.translation
                ) else { return }
                switchPage(to: target)
            }
    }

    private func switchPage(to page: DeckPage) {
        dismissOverlays()
        withAnimation(.easeInOut(duration: 0.3)) {
            navigation.selectPage(page)
        }
    }

    private func dismissOverlays() {
        if activeDetail != nil || modals.hasActiveModal {
            withAnimation(.easeOut(duration: 0.16)) {
                modals.dismissAll()
                activeDetail = nil
                prActionError = nil
            }
        }
    }

    // MARK: - Schwebende Kapsel-Leiste

    private var floatingBar: some View {
        ViewThatFits(in: .horizontal) {
            floatingBarRow(fontSize: 14, horizontalPadding: 13, buttonSize: 38, compactSwitcher: false, scrollableChips: false)
            floatingBarRow(fontSize: 13, horizontalPadding: 9, buttonSize: 34, compactSwitcher: true, scrollableChips: false)
            floatingBarRow(fontSize: 13, horizontalPadding: 9, buttonSize: 34, compactSwitcher: true, scrollableChips: true)
        }
    }

    private func floatingBarRow(
        fontSize: CGFloat,
        horizontalPadding: CGFloat,
        buttonSize: CGFloat,
        compactSwitcher: Bool,
        scrollableChips: Bool
    ) -> some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            pageSwitcherPill(fontSize: fontSize, horizontalPadding: horizontalPadding, compact: compactSwitcher)

            let sectionChips = HStack(spacing: 2) {
                if navigation.activePage == .deck {
                    ForEach(DeckArea.visible(in: deckStore.config.groupedButtons()), id: \.self) { area in
                        barChip(area.rawValue, selected: selectedArea == area, fontSize: fontSize, padding: horizontalPadding) {
                            followsDeckScroll = false
                            selectedArea = area
                            deckJump = DeckJump(area: area)
                        }
                    }
                } else {
                    ForEach(navigation.activePage.sections) { section in
                        barChip(section.title, selected: navigation.activeSection == section, fontSize: fontSize, padding: horizontalPadding) {
                            navigation.select(section)
                        }
                    }
                }
            }
            .padding(5)
            .frame(width: scrollableChips ? nil : (compactSwitcher ? 310 : 360))

            Group {
                if scrollableChips {
                    ScrollView(.horizontal, showsIndicators: false) {
                        sectionChips
                    }
                } else {
                    sectionChips
                }
            }
            .background(.ultraThinMaterial, in: Capsule())
            .background(Color(red: 40 / 255, green: 40 / 255, blue: 48 / 255).opacity(0.35), in: Capsule())
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            .animation(.easeOut(duration: 0.2), value: navigation.activeSection)

            Button {
                // Nicht aktivierendes Panel: App erst nach vorne holen, damit die Einstellungen sichtbar werden.
                NSApp.activate()
                openSettings()
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: buttonSize, height: buttonSize)
                    .background(.ultraThinMaterial, in: Circle())
                    .background(Color(red: 40 / 255, green: 40 / 255, blue: 48 / 255).opacity(0.35), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Einstellungen")

            Spacer(minLength: 0)
        }
    }

    private func barChip(_ title: String, selected: Bool, fontSize: CGFloat, padding: CGFloat,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? .black : Color.white.opacity(0.8))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, padding)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(selected ? Color.white.opacity(0.92) : .clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pageSwitcherPill(fontSize: CGFloat, horizontalPadding: CGFloat, compact: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(DeckPage.allCases) { page in
                let isSelected = navigation.activePage == page
                Button {
                    switchPage(to: page)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: page.symbol)
                            .font(.system(size: max(11, fontSize - 1), weight: .semibold))
                        Text(page.title)
                            .font(.system(size: fontSize, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? .black : Color.white.opacity(0.82))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, compact ? max(8, horizontalPadding - 1) : horizontalPadding)
                    .padding(.vertical, 7)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.white.opacity(0.92))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color(red: 40 / 255, green: 40 / 255, blue: 48 / 255).opacity(0.35), in: Capsule())
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
        .animation(.easeOut(duration: 0.2), value: navigation.activePage)
    }

    // MARK: - Modale Overlays (über dem gesamten Fenster)

    @ViewBuilder
    private var modalOverlays: some View {
        if let confirmation = modals.plugConfirmation {
            let kind = confirmation.plug.kind
            let isSevere = !confirmation.on && kind != .normal
            let affected = !confirmation.on && !confirmation.plug.devices.isEmpty
                ? "Betroffen: " + confirmation.plug.devices.joined(separator: ", ")
                : nil
            AlertConfirmOverlay(
                title: "„\(confirmation.plug.title)“ \(confirmation.on ? "einschalten" : "ausschalten")?",
                message: confirmation.on ? "Die Steckdose bekommt wieder Strom." : kind.offWarning,
                detail: affected,
                symbol: isSevere ? "exclamationmark.triangle.fill" : "power",
                symbolColor: isSevere ? WidgetPalette.red : (confirmation.on ? WidgetPalette.green : WidgetPalette.orange),
                confirmTitle: confirmation.on ? "Einschalten" : "Ausschalten",
                confirmStyle: confirmation.on ? .accent(WidgetPalette.green) : .destructive,
                onCancel: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.plugConfirmation = nil }
                },
                onConfirm: {
                    let request = confirmation
                    withAnimation(.easeOut(duration: 0.16)) { modals.plugConfirmation = nil }
                    Task { await plugs.setPower(request.plug, on: request.on) }
                }
            )
            .transition(.opacity)
        }

        if modals.robotStartConfirmation {
            AlertConfirmOverlay(
                title: "Reinigung starten?",
                message: robot.describePlan(),
                symbol: "robotic.vacuum.fill",
                symbolColor: WidgetPalette.green,
                confirmTitle: "Starten",
                confirmStyle: .accent(WidgetPalette.green),
                onCancel: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.robotStartConfirmation = false }
                },
                onConfirm: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.robotStartConfirmation = false }
                    let plan = robot.plan
                    Task { await robot.clean(plan) }
                }
            )
            .transition(.opacity)
        }

        if modals.saveLightPreset {
            SavePresetOverlay(
                name: $newPresetName,
                summary: "Speichert \(Int(light.kelvin.rounded())) K und \(Int(light.brightness.rounded())) %.",
                onCancel: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.saveLightPreset = false }
                },
                onSave: {
                    light.savePreset(named: newPresetName)
                    newPresetName = ""
                    withAnimation(.easeOut(duration: 0.16)) { modals.saveLightPreset = false }
                }
            )
            .transition(.opacity)
            .onAppear { newPresetName = "" }
        }

        if let mergeRequest = modals.prMergeConfirmation {
            let repoName = PullRequestParser.displayRepo(mergeRequest.pr.repo, viewer: pullRequests.viewer)
            PRMergeConfirmOverlay(
                pr: mergeRequest.pr,
                displayRepo: repoName,
                method: Binding(
                    get: { modals.prMergeConfirmation?.method ?? mergeRequest.method },
                    set: { modals.prMergeConfirmation?.method = $0 }
                ),
                deleteBranch: Binding(
                    get: { modals.prMergeConfirmation?.deleteBranch ?? mergeRequest.deleteBranch },
                    set: { modals.prMergeConfirmation?.deleteBranch = $0 }
                ),
                onCancel: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.prMergeConfirmation = nil }
                },
                onConfirm: {
                    let request = modals.prMergeConfirmation ?? mergeRequest
                    withAnimation(.easeOut(duration: 0.16)) { modals.prMergeConfirmation = nil }
                    prActionError = nil
                    Task {
                        do {
                            try await pullRequests.merge(
                                request.pr,
                                method: request.method,
                                deleteBranch: request.deleteBranch
                            )
                            if case .pullRequest(let openPR) = activeDetail, openPR.id == request.pr.id {
                                closeDetail()
                            }
                        } catch {
                            prActionError = error.localizedDescription
                        }
                    }
                }
            )
            .transition(.opacity)
        }

        if let approvePR = modals.prApproveConfirmation {
            let repoName = PullRequestParser.displayRepo(approvePR.repo, viewer: pullRequests.viewer)
            AlertConfirmOverlay(
                title: "\(repoName) #\(approvePR.number) approven?",
                message: approvePR.title,
                detail: "Von \(approvePR.author) · \(approvePR.headRef) → \(approvePR.baseRef)",
                symbol: "checkmark.seal.fill",
                symbolColor: WidgetPalette.green,
                confirmTitle: "Approven",
                confirmStyle: .accent(WidgetPalette.green),
                onCancel: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.prApproveConfirmation = nil }
                },
                onConfirm: {
                    let target = approvePR
                    withAnimation(.easeOut(duration: 0.16)) { modals.prApproveConfirmation = nil }
                    prActionError = nil
                    Task {
                        do {
                            try await pullRequests.approve(target)
                        } catch {
                            prActionError = error.localizedDescription
                        }
                    }
                }
            )
            .transition(.opacity)
        }
    }

    // MARK: - Abschnitte

    @ViewBuilder
    private func sectionContent(_ section: DeckSection) -> some View {
        switch section {
        case .agents:
            AgentsSection { session in
                openAgentDetail(session)
            }
        case .pulls:
            PullRequestsSection(
                onSelectPR: { pr in
                    openPullRequestDetail(pr)
                },
                onShowAll: {
                    openDetail(.pulls)
                }
            )
        case .system:
            SystemSection { openDetail(.system) }
        case .power:
            PowerSection { openDetail(.power) }
        case .robot:
            RobotSection(
                onOpenDetail: { openDetail(.robot) },
                onRequestStart: {
                    withAnimation(.easeOut(duration: 0.16)) { modals.robotStartConfirmation = true }
                }
            )
        case .light:
            LightSection { openDetail(.light) }
        case .usage:
            UsageSection { openDetail(.usage) }
        case .actions:
            ActionsSection(runner: runner)
        }
    }

    private func openDetail(_ section: DeckSection) {
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = .section(section)
        }
    }

    private func openAgentDetail(_ session: AgentSession) {
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = .agentSession(session)
        }
    }

    private func openPullRequestDetail(_ pr: PullRequest) {
        prActionError = nil
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = .pullRequest(pr)
        }
    }

    private func closeDetail() {
        withAnimation(.easeOut(duration: 0.18)) {
            activeDetail = nil
            prActionError = nil
        }
    }

    @ViewBuilder
    private func detailOverlay(for detail: ActiveDetail, orientation: Orientation) -> some View {
        switch detail {
        case .section(let section):
            DetailSheet(
                title: section.heading,
                subtitle: subtitle(for: section),
                symbol: section.symbol,
                accent: accentColor(for: section),
                isBlockedByModal: modals.hasActiveModal,
                onClose: closeDetail
            ) {
                switch section {
                case .agents:
                    EmptyView()
                case .pulls:
                    PullRequestsPageView(orientation: orientation) { pr in
                        openPullRequestDetail(pr)
                    }
                case .system:
                    SystemPageView(orientation: orientation)
                case .power:
                    PlugsPageView(orientation: orientation)
                case .robot:
                    RobotPageView(orientation: orientation)
                case .light:
                    LightPageView(orientation: orientation, isActive: true)
                case .usage:
                    UsagePageView(orientation: orientation, isActive: true)
                case .actions:
                    ActionsSection(runner: runner)
                }
            }

        case .agentSession(let tapped):
            let current = agents.session(withID: tapped.id) ?? tapped
            DetailSheet(
                title: current.displayTitle,
                subtitle: agentDetailSubtitle(for: current),
                symbol: current.tool.symbol,
                iconImage: AgentEmblem.image(named: current.tool.emblemName),
                accent: current.tool.color,
                isBlockedByModal: modals.hasActiveModal,
                onClose: closeDetail
            ) {
                AgentSessionDetailView(session: current, now: agents.referenceDate())
            }

        case .pullRequest(let tapped):
            let current = pullRequests.pullRequest(withID: tapped.id) ?? tapped
            let repoName = PullRequestParser.displayRepo(current.repo, viewer: pullRequests.viewer)
            DetailSheet(
                title: "\(repoName) #\(current.number)",
                subtitle: "\(current.author) · \(current.headRef) → \(current.baseRef)",
                symbol: DeckSection.pulls.symbol,
                accent: current.status.color,
                isBlockedByModal: modals.hasActiveModal,
                onClose: closeDetail
            ) {
                PullRequestDetailView(
                    pr: current,
                    viewer: pullRequests.viewer,
                    now: pullRequests.referenceDate(),
                    isBusy: pullRequests.busyIDs.contains(current.id),
                    actionError: prActionError,
                    comments: pullRequests.comments[current.id],
                    commentsError: pullRequests.commentErrors[current.id],
                    onRequestMerge: {
                        if let method = current.preferredMergeMethod {
                            withAnimation(.easeOut(duration: 0.16)) {
                                modals.prMergeConfirmation = ModalPresenter.PRMergeConfirmation(
                                    pr: current,
                                    method: method,
                                    deleteBranch: true
                                )
                            }
                        }
                    },
                    onRequestApprove: {
                        withAnimation(.easeOut(duration: 0.16)) {
                            modals.prApproveConfirmation = current
                        }
                    }
                )
                // Geöffnet heißt gelesen, auch was währenddessen dazukommt.
                .onChange(of: current, initial: true) { _, shown in
                    pullRequests.markRead(shown)
                }
                // Unterhaltung beim Öffnen und nach jeder Aktualisierung des PRs (neue Kommentare) laden.
                .task(id: "\(current.id)|\(current.updatedAt.timeIntervalSince1970)") {
                    await pullRequests.loadComments(for: current)
                }
            }
        }
    }

    private func agentDetailSubtitle(for session: AgentSession) -> String {
        var parts = [session.tool.title]
        if !session.metadataLine.isEmpty {
            parts.append(session.metadataLine)
        }
        return parts.joined(separator: " · ")
    }

    private func accentColor(for section: DeckSection) -> Color {
        switch section {
        case .agents: WidgetPalette.orange
        case .pulls: WidgetPalette.green
        case .system: WidgetPalette.blue
        case .power: WidgetPalette.green
        case .robot: WidgetPalette.cyan
        case .light: WidgetPalette.orange
        case .usage: WidgetPalette.indigo
        case .actions: WidgetPalette.purple
        }
    }

    private func subtitle(for section: DeckSection) -> String {
        switch section {
        case .agents:
            agents.overview().subtitle
        case .pulls:
            pullRequests.subtitle
        case .system:
            systemStats.machineSubtitle
        case .power:
            if let count = plugs.snapshot?.plugs.count, count > 0 {
                "\(count) \(count == 1 ? "Steckdose" : "Steckdosen")"
            } else {
                "Steckdosen"
            }
        case .robot:
            robot.snapshot?.name ?? "Saugroboter"
        case .light:
            light.device?.name ?? "Govee"
        case .usage:
            "verbleibend"
        case .actions:
            "Schnellzugriff"
        }
    }
}

// MARK: - Eigenständiger Seiten-Feed

/// Vertikal scrollender Feed für genau eine `DeckPage` mit eigener Scroll-Nachverfolgung.
private struct DeckJump: Equatable {
    let area: DeckArea
    let token = UUID()
}

private struct PageFeedView<SectionContent: View>: View {
    let page: DeckPage
    let grid: WidgetGrid
    let navigation: DeckNavigation
    let deckJump: DeckJump?
    @Binding var followsDeckScroll: Bool
    let subtitle: (DeckSection) -> String
    @ViewBuilder let sectionContent: (DeckSection) -> SectionContent

    @State private var sectionOffsets: [DeckSection: CGFloat] = [:]
    @State private var isAtBottom = false
    @State private var suppressScrollSyncUntil = Date.distantPast
    @State private var didRestoreInitialSection = false

    private var coordinateSpaceName: String {
        "deckFeed-\(page.rawValue)"
    }

    var body: some View {
        ScrollViewReader { scrollProxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(page.sections) { section in
                        VStack(alignment: .leading, spacing: 12) {
                            if section != .actions {
                                HStack(alignment: .center, spacing: 10) {
                                    SectionHeader(title: section.heading, subtitle: subtitle(section))
                                    if section == .pulls {
                                        PRUnreadBadge()
                                    }
                                }
                                .onGeometryChange(for: CGFloat.self) { proxy in
                                    proxy.frame(in: .named(coordinateSpaceName)).minY
                                } action: { minY in
                                    sectionOffsets[section] = minY
                                    updateActiveSectionFromScroll()
                                }
                            }

                            sectionContent(section)
                        }
                        .frame(width: grid.contentWidth, alignment: .leading)
                        .id(section)
                    }
                }
                .padding(.horizontal, grid.margin)
            }
            .coordinateSpace(name: coordinateSpaceName)
            .safeAreaPadding(.top, 76)
            .safeAreaPadding(.bottom, 40)
            .onScrollGeometryChange(for: Bool.self) { geo in
                let scrollable = geo.contentSize.height > geo.visibleRect.height + 20
                return scrollable && geo.visibleRect.maxY >= geo.contentSize.height - 20
            } action: { _, bottom in
                isAtBottom = bottom
                updateActiveSectionFromScroll()
            }
            .onScrollPhaseChange { _, phase in
                if page == .deck, phase == .interacting || phase == .tracking {
                    followsDeckScroll = true
                }
            }
            .onChange(of: deckJump) { _, jump in
                guard page == .deck, let jump else { return }
                withAnimation(.easeInOut(duration: 0.3)) {
                    scrollProxy.scrollTo(jump.area, anchor: .top)
                }
            }
            .onChange(of: navigation.scrollRequest) { _, request in
                guard let request, request.section.page == page else { return }
                if page == .deck { followsDeckScroll = true }
                suppressScrollSyncUntil = Date().addingTimeInterval(0.45)
                withAnimation(.easeInOut(duration: 0.35)) {
                    scrollProxy.scrollTo(request.section, anchor: .top)
                }
            }
            .onAppear {
                guard !didRestoreInitialSection else { return }
                didRestoreInitialSection = true
                let target: DeckSection? = if let request = navigation.scrollRequest, request.section.page == page {
                    request.section
                } else if navigation.activeSection.page == page {
                    navigation.activeSection
                } else {
                    nil
                }
                if let target, target != page.sections.first {
                    // Direkt in onAppear ist das Layout noch nicht fertig und scrollTo verpufft;
                    // bis dahin darf die Scroll-Synchronisation den gemerkten Abschnitt nicht überschreiben.
                    suppressScrollSyncUntil = Date().addingTimeInterval(3)
                    Task { @MainActor in
                        // Wiederholen, bis der Abschnittstitel oben angekommen ist (max. ~2,5 s).
                        for _ in 0..<12 {
                            try? await Task.sleep(for: .milliseconds(200))
                            scrollProxy.scrollTo(target, anchor: .top)
                            if let y = sectionOffsets[target], abs(y) < 60 { break }
                        }
                        suppressScrollSyncUntil = Date().addingTimeInterval(0.3)
                    }
                }
            }
        }
    }

    private func updateActiveSectionFromScroll() {
        // Vor der Wiederherstellung meldet das erste Layout immer den obersten Abschnitt; das darf die
        // gemerkte Auswahl nicht überschreiben.
        guard didRestoreInitialSection, navigation.activePage == page, Date() >= suppressScrollSyncUntil else { return }
        let active = DeckSection.activeSection(
            positions: sectionOffsets,
            in: page.sections,
            threshold: 200,
            isAtBottom: isAtBottom
        )
        navigation.updateFromScroll(active)
    }
}

/// Einheitliche Abschnitts-Überschrift: 24 pt fett + 15 pt grauer Untertitel.
struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 24, weight: .bold))
                .tracking(0.2)
                .foregroundStyle(.white)
                .lineLimit(1)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 15))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Hintergrund-Verlauf mit leichter seitenspezifischer Tönung:
/// Mac in Blau/Violett wie bisher, Zuhause wärmer in Grün/Türkis.
struct DeckBackground: View {
    var page: DeckPage = .mac

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let colors = palette(for: page)

            ZStack {
                colors.base

                RadialGradient(
                    colors: [colors.topLeft, .clear],
                    center: UnitPoint(x: 0.15, y: -0.05),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.65
                )
                RadialGradient(
                    colors: [colors.right, .clear],
                    center: UnitPoint(x: 1.05, y: 0.40),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.60
                )
                RadialGradient(
                    colors: [colors.bottom, .clear],
                    center: UnitPoint(x: 0.30, y: 1.10),
                    startRadius: 0,
                    endRadius: max(w, h) * 0.55
                )
            }
            .animation(.easeInOut(duration: 0.35), value: page)
        }
        .ignoresSafeArea()
    }

    private func palette(for page: DeckPage) -> (base: Color, topLeft: Color, right: Color, bottom: Color) {
        switch page {
        case .mac:
            (
                base: Color(red: 7 / 255, green: 8 / 255, blue: 15 / 255),
                topLeft: Color(red: 31 / 255, green: 58 / 255, blue: 107 / 255),
                right: Color(red: 75 / 255, green: 31 / 255, blue: 94 / 255),
                bottom: Color(red: 15 / 255, green: 74 / 255, blue: 74 / 255)
            )
        case .deck:
            (
                base: Color(red: 0.035, green: 0.042, blue: 0.073),
                topLeft: Color(red: 0.16, green: 0.14, blue: 0.34),
                right: Color(red: 0.04, green: 0.20, blue: 0.27),
                bottom: Color(red: 0.12, green: 0.10, blue: 0.22)
            )
        case .home:
            (
                base: Color(red: 7 / 255, green: 13 / 255, blue: 12 / 255),
                topLeft: Color(red: 22 / 255, green: 84 / 255, blue: 64 / 255),
                right: Color(red: 18 / 255, green: 82 / 255, blue: 92 / 255),
                bottom: Color(red: 86 / 255, green: 58 / 255, blue: 24 / 255)
            )
        }
    }
}

