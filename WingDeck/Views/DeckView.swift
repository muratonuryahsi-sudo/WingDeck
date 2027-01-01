//
//  DeckView.swift
//  WingDeck
//
//  Hauptansicht: zwei Widget-Feeds und ein festes Deck, schwebender Glas-Leiste oben, Wischgeste und seitenspezifischer Tönung.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Hauptansicht des Dashboards: zwei vertikale Feeds (Mac, Zuhause) und ein festes Deck,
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
    @Environment(DeckLiveState.self) private var liveState
    @Environment(StudyStore.self) private var study
    @Environment(SleepTimer.self) private var sleepTimer
    @State private var localSites = LocalSiteStore()
    @State private var showsSettings = false
    /// Die Warnung der letzten Minute je Countdown nur einmal zeigen.
    @State private var sleepWarningShown = false
    let runner: ActionRunner

    private let navigation = DeckNavigation.shared

    @State private var modals = ModalPresenter()
    @Environment(MonitorStore.self) private var monitorStore
    @State private var newPresetName = ""
    /// Geöffnetes Detailblatt.
    @State private var activeDetail: ActiveDetail?
    @State private var plugTab = PlugTab.costs
    @State private var newPlugName = ""
    /// Fehlermeldung der letzten PR-Aktion im geöffneten Detailblatt.
    @State private var prActionError: String?
    @Namespace private var barSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Zuletzt gezeigte Seite, bestimmt die Richtung des Seitenwechsels.
    @State private var previousPage: DeckPage?

    /// Neue Seite gleitet aus der Richtung herein, in der ihr Eintrag in der Leiste liegt.
    private var pageTransition: AnyTransition {
        let pages = DeckPage.allCases
        let from = pages.firstIndex(of: previousPage ?? navigation.activePage) ?? 0
        let to = pages.firstIndex(of: navigation.activePage) ?? 0
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: reduceMotion || from == to ? 0 : (to > from ? 70 : -70))),
            removal: .opacity
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let orientation = Orientation(size: proxy.size)
            let grid = WidgetGrid(containerWidth: proxy.size.width, orientation: orientation)

            let clock = ClockLayout(contentWidth: grid.contentWidth)

            ZStack(alignment: .top) {
                DeckBackground(page: navigation.activePage)

                ZStack {
                    Group {
                        if navigation.activePage == .deck {
                            SinglePageDeck(runner: runner)
                                .padding(.horizontal, grid.margin)
                                .padding(.top, 76)
                                .padding(.bottom, grid.spacing)
                        } else {
                            PageFeedView(
                                page: navigation.activePage,
                                grid: grid,
                                navigation: navigation,
                                subtitle: { subtitle(for: $0) }
                            ) { section in
                                sectionContent(section)
                            }
                        }
                    }
                    .id(navigation.activePage)
                    .transition(pageTransition)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .animation(DeckMotion.present, value: navigation.activePage)
                .simultaneousGesture(pageSwipeGesture)

                floatingBar
                    .padding(.trailing, clock.barInset(
                        onDeck: navigation.activePage == .deck,
                        sleepWidth: sleepTimer.countdown == nil ? 38 : SleepTimerBarButton.activeWidth
                    ))
                    .padding(.top, 14)
                    .padding(.horizontal, grid.margin)

                if let detail = activeDetail {
                    detailOverlay(for: detail, orientation: orientation)
                        .transition(.opacity)
                        .zIndex(10)
                }

                modalOverlays
                    .zIndex(20)

                if showsSettings {
                    SettingsView(tab: navigation.activePage == .deck ? 1 : 0) {
                        withAnimation(DeckMotion.snappy) { showsSettings = false }
                    }
                        .transition(.opacity)
                        .zIndex(25)
                }

                DeckClock(layout: clock)
                    .padding(.top, 14)
                    .padding(.trailing, grid.margin)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .zIndex(30)
            }
            .environment(\.widgetGrid, grid)
            .environment(modals)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        // Hintergrund und Abdunklungen reichen bis neben die Kerbe, der Inhalt beginnt darunter.
        .safeAreaPadding(.top, displays.contentTopInset)
        .foregroundStyle(.white)
        .onTrackpadSwipe { handleSwipe($0) }
        .onReceive(NotificationCenter.default.publisher(for: .wingDeckSettings)) { _ in
            withAnimation(DeckMotion.snappy) { showsSettings = true }
        }
        .onChange(of: navigation.scrollRequest) { _, request in
            guard request != nil else { return }
            dismissOverlays()
        }
        .onAppear {
            liveState.setActive(navigation.activePage == .deck)
            previousPage = navigation.activePage
        }
        .onChange(of: navigation.activePage) { _, page in
            liveState.setActive(page == .deck)
            previousPage = page
        }
        // In der letzten Minute von selbst erscheinen, damit ein Tipp zum Verlängern reicht.
        // Ist gerade ein anderer Dialog offen, folgt sie nach dessen Schließen.
        .onChange(of: sleepTimer.isWarning) { sleepWarningShown = modals.showSleepTimer }
        .onChange(of: sleepTimer.isWarning && !modals.hasActiveModal && !showsSettings) { _, free in
            guard free, !sleepWarningShown else { return }
            sleepWarningShown = true
            withAnimation(DeckMotion.present) { modals.showSleepTimer = true }
        }
        .onChange(of: sleepTimer.isFallingAsleep) { _, falling in
            // Nach dem Aufwachen soll kein alter Dialog stehen, außer es ging etwas schief.
            withAnimation(DeckMotion.present) {
                if falling { modals.dismissAll() }
                modals.showSleepTimer = falling || sleepTimer.error != nil
            }
        }
        .onDisappear {
            liveState.setActive(false)
        }
    }

    // MARK: - Seitenwechsel & Gesten

    private var pageSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 28, coordinateSpace: .local)
            .onEnded { handleSwipe($0.translation) }
    }

    /// Gemeinsam für Ziehen (Touch, Maus) und Zwei-Finger-Wischen (Trackpad).
    private func handleSwipe(_ translation: CGSize) {
        guard activeDetail == nil, !modals.hasActiveModal, !showsSettings,
              let target = PageSwipeDetector.targetPage(from: navigation.activePage, translation: translation)
        else { return }
        switchPage(to: target)
    }

    private func switchPage(to page: DeckPage) {
        dismissOverlays()
        withAnimation(DeckMotion.present) {
            navigation.selectPage(page)
        }
    }

    private func dismissOverlays() {
        if activeDetail != nil || modals.hasActiveModal {
            withAnimation(DeckMotion.snappy) {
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

            pageSwitcherPill(fontSize: fontSize, horizontalPadding: horizontalPadding, compact: compactSwitcher, naturalWidth: scrollableChips)

            // Das Deck ist eine feste Seite ohne Abschnitte: dort keine Chip-Leiste.
            if navigation.activePage != .deck {
                let sectionChips = HStack(spacing: 2) {
                    ForEach(navigation.activePage.sections) { section in
                        barChip(section.title, selected: navigation.activeSection == section,
                                fontSize: fontSize, padding: navigation.activePage == .mac ? horizontalPadding - 4 : horizontalPadding) {
                            navigation.select(section)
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
                .clipShape(Capsule())
                .floatingGlass(in: Capsule())
                .animation(DeckMotion.snappy, value: navigation.activeSection)
            }

            SleepTimerBarButton(size: buttonSize) {
                withAnimation(DeckMotion.snappy) { modals.showSleepTimer = true }
            }

            Button {
                withAnimation(DeckMotion.snappy) { showsSettings = true }
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: buttonSize, height: buttonSize)
                    .contentShape(Circle())
                    .floatingGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Einstellungen")

            Spacer(minLength: 0)
        }
    }

    /// Helle Auswahlkapsel, die zwischen den Einträgen gleitet.
    private func selectionPill(id: String) -> some View {
        Capsule()
            .fill(LinearGradient(colors: [.white, .white.opacity(0.86)], startPoint: .top, endPoint: .bottom))
            .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
            .matchedGeometryEffect(id: id, in: barSelection)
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
                .background { if selected { selectionPill(id: "abschnitt") } }
                .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pageSwitcherPill(fontSize: CGFloat, horizontalPadding: CGFloat, compact: Bool, naturalWidth: Bool) -> some View {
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
                    .frame(width: navigation.activePage == .deck && !naturalWidth ? (compact ? 110 : ClockLayout.deckTabWidth) : nil)
                    .background {
                        if isSelected {
                            selectionPill(id: "seite")
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
            }
        }
        .padding(5)
        .floatingGlass(in: Capsule())
        .animation(DeckMotion.snappy, value: navigation.activePage)
    }

    // MARK: - Modale Overlays (über dem gesamten Fenster)

    @ViewBuilder
    private var modalOverlays: some View {
        if modals.showMonitors {
            MonitorPanel(store: monitorStore) {
                withAnimation(DeckMotion.snappy) { modals.showMonitors = false }
            }
            .transition(.opacity)
        }
        if modals.showSleepTimer {
            SleepTimerPanel {
                withAnimation(DeckMotion.snappy) { modals.showSleepTimer = false }
            }
            .transition(.opacity)
        }
        if let request = modals.siteStop {
            AlertConfirmOverlay(
                title: request.force ? "Beenden erzwingen?" : "„\(request.site.name)“ stoppen?",
                message: request.force ? "Ungespeicherte Daten können verloren gehen." : "Der lokale Server wird beendet.",
                detail: "\(request.site.folder) · \(request.listener.name) · Port \(request.listener.port)",
                symbol: "stop.circle.fill", symbolColor: WidgetPalette.red,
                confirmTitle: request.force ? "Beenden erzwingen" : "Stoppen", confirmStyle: .destructive,
                onCancel: { modals.siteStop = nil },
                onConfirm: {
                    modals.siteStop = nil
                    localSites.stop(request)
                }
            )
        }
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
                    withAnimation(DeckMotion.snappy) { modals.plugConfirmation = nil }
                },
                onConfirm: {
                    let request = confirmation
                    withAnimation(DeckMotion.snappy) { modals.plugConfirmation = nil }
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
                    withAnimation(DeckMotion.snappy) { modals.robotStartConfirmation = false }
                },
                onConfirm: {
                    withAnimation(DeckMotion.snappy) { modals.robotStartConfirmation = false }
                    let plan = robot.plan
                    Task { await robot.clean(plan) }
                }
            )
            .transition(.opacity)
        }

        if modals.saveLightPreset {
            NameInputOverlay(
                title: "Voreinstellung speichern",
                name: $newPresetName,
                summary: "Speichert \(Int(light.kelvin.rounded())) K und \(Int(light.brightness.rounded())) %.",
                onCancel: {
                    withAnimation(DeckMotion.snappy) { modals.saveLightPreset = false }
                },
                onSave: {
                    light.savePreset(named: newPresetName)
                    newPresetName = ""
                    withAnimation(DeckMotion.snappy) { modals.saveLightPreset = false }
                }
            )
            .transition(.opacity)
            .onAppear { newPresetName = "" }
        }

        if let plug = modals.plugRename {
            NameInputOverlay(
                title: "Steckdose umbenennen",
                accent: WidgetPalette.green,
                allowsEmpty: true,
                name: $newPlugName,
                summary: "In Smart Life: „\(plug.name.trimmingCharacters(in: .whitespaces))“. Leer lassen, um diesen Namen zu zeigen.",
                onCancel: {
                    withAnimation(DeckMotion.snappy) { modals.plugRename = nil }
                },
                onSave: {
                    plugs.rename(plug.id, to: newPlugName)
                    withAnimation(DeckMotion.snappy) { modals.plugRename = nil }
                }
            )
            .transition(.opacity)
            .onAppear { newPlugName = plug.title }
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
                    withAnimation(DeckMotion.snappy) { modals.prMergeConfirmation = nil }
                },
                onConfirm: {
                    let request = modals.prMergeConfirmation ?? mergeRequest
                    withAnimation(DeckMotion.snappy) { modals.prMergeConfirmation = nil }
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
                    withAnimation(DeckMotion.snappy) { modals.prApproveConfirmation = nil }
                },
                onConfirm: {
                    let target = approvePR
                    withAnimation(DeckMotion.snappy) { modals.prApproveConfirmation = nil }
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
        case .localSites:
            LocalSitesSection(store: localSites, active: navigation.activePage == .mac && activeDetail == nil && !showsSettings)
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
            PowerSection { tab in
                plugTab = tab
                openDetail(.power)
            }
        case .robot:
            RobotSection(
                onOpenDetail: { openDetail(.robot) },
                onRequestStart: {
                    withAnimation(DeckMotion.snappy) { modals.robotStartConfirmation = true }
                }
            )
        case .light:
            LightSection { openDetail(.light) }
        case .usage:
            UsageSection { openDetail(.usage) }
        case .actions:
            ActionsSection(runner: runner)
        case .studyToday:
            StudyTodaySection()
        case .studyPlan:
            StudyPlanSection()
        case .studyProgress:
            StudyProgressSection()
        }
    }

    private func openDetail(_ section: DeckSection) {
        withAnimation(DeckMotion.present) {
            activeDetail = .section(section)
        }
    }

    private func openAgentDetail(_ session: AgentSession) {
        withAnimation(DeckMotion.present) {
            activeDetail = .agentSession(session)
        }
    }

    private func openPullRequestDetail(_ pr: PullRequest) {
        prActionError = nil
        withAnimation(DeckMotion.present) {
            activeDetail = .pullRequest(pr)
        }
    }

    private func closeDetail() {
        withAnimation(DeckMotion.present) {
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
                case .agents, .localSites:
                    EmptyView()
                case .pulls:
                    PullRequestsPageView(orientation: orientation) { pr in
                        openPullRequestDetail(pr)
                    }
                case .system:
                    SystemPageView(orientation: orientation)
                case .power:
                    PlugsPageView(orientation: orientation, tab: $plugTab)
                case .robot:
                    RobotPageView(orientation: orientation)
                case .light:
                    LightPageView(orientation: orientation, isActive: true)
                case .usage:
                    UsagePageView(orientation: orientation, isActive: true)
                case .actions:
                    ActionsSection(runner: runner)
                case .studyToday, .studyPlan, .studyProgress:
                    EmptyView()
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
                            withAnimation(DeckMotion.snappy) {
                                modals.prMergeConfirmation = ModalPresenter.PRMergeConfirmation(
                                    pr: current,
                                    method: method,
                                    deleteBranch: true
                                )
                            }
                        }
                    },
                    onRequestApprove: {
                        withAnimation(DeckMotion.snappy) {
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
        case .localSites: WidgetPalette.cyan
        case .agents: WidgetPalette.orange
        case .pulls: WidgetPalette.green
        case .system: WidgetPalette.blue
        case .power: WidgetPalette.green
        case .robot: WidgetPalette.cyan
        case .light: WidgetPalette.orange
        case .usage: WidgetPalette.indigo
        case .actions: WidgetPalette.purple
        case .studyToday, .studyPlan, .studyProgress: WidgetPalette.indigo
        }
    }

    private func subtitle(for section: DeckSection) -> String {
        switch section {
        case .localSites:
            "localhost"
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
        case .studyToday:
            study.isOffline ? "Lernserver aus, letzter Stand" : ""
        case .studyPlan:
            "bis zu den Klausuren"
        case .studyProgress:
            "Stand je Thema"
        }
    }
}

// MARK: - Eigenständiger Seiten-Feed

/// Vertikal scrollender Feed für genau eine `DeckPage` mit eigener Scroll-Nachverfolgung.
private struct PageFeedView<SectionContent: View>: View {
    let page: DeckPage
    let grid: WidgetGrid
    let navigation: DeckNavigation
    let subtitle: (DeckSection) -> String
    @ViewBuilder let sectionContent: (DeckSection) -> SectionContent

    @Environment(DisplayManager.self) private var displays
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
                VStack(alignment: .leading, spacing: 34) {
                    ForEach(page.sections) { section in
                        VStack(alignment: .leading, spacing: 12) {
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

                            sectionContent(section)
                        }
                        .frame(width: grid.contentWidth, alignment: .leading)
                        .id(section)
                    }
                }
                .padding(.horizontal, grid.margin)
            }
            .coordinateSpace(name: coordinateSpaceName)
            // Inhalte lösen sich unter der schwebenden Leiste weich auf.
            .mask {
                VStack(spacing: 0) {
                    Color.clear.frame(height: displays.contentTopInset)
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 66)
                    Color.black
                }
                .ignoresSafeArea()
            }
            .safeAreaPadding(.top, 76)
            .safeAreaPadding(.bottom, 40)
            .onScrollGeometryChange(for: Bool.self) { geo in
                let scrollable = geo.contentSize.height > geo.visibleRect.height + 20
                return scrollable && geo.visibleRect.maxY >= geo.contentSize.height - 20
            } action: { _, bottom in
                isAtBottom = bottom
                updateActiveSectionFromScroll()
            }
            .onChange(of: navigation.scrollRequest) { _, request in
                guard let request, request.section.page == page else { return }
                suppressScrollSyncUntil = Date().addingTimeInterval(0.45)
                withAnimation(DeckMotion.present) {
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

/// Einheitliche Abschnitts-Überschrift: 27 pt fett + 15 pt grauer Untertitel.
struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 27, weight: .bold))
                .tracking(-0.4)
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

/// Weicher Farbverlauf je Seite: Mac blau/violett, Studium violett/beere, Zuhause grün/warm, Deck indigo/türkis.
/// Ruht im Betrieb und blendet nur beim Seitenwechsel über, damit das Dauer-Dashboard keine Leistung kostet.
struct DeckBackground: View {
    var page: DeckPage = .mac

    var body: some View {
        ZStack {
            Color.black
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.55, 0], [1, 0],
                    [0, 0.45], [0.42, 0.55], [1, 0.4],
                    [0, 1], [0.6, 1], [1, 1],
                ],
                colors: colors
            )
            .id(page)
            .transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.6), value: page)
        .ignoresSafeArea()
    }

    private var colors: [Color] {
        let hex: [Int] = switch page {
        case .mac: [0x1E3F7A, 0x1B2350, 0x3A1D5C, 0x101B3C, 0x0B0F1F, 0x2B1444, 0x0B2F3A, 0x0A1220, 0x140E28]
        case .study: [0x43246F, 0x2A1B55, 0x1D2C66, 0x24143F, 0x0F0C1E, 0x17203F, 0x4A1B47, 0x1A1230, 0x0F1024]
        case .home: [0x17594A, 0x0F3B3C, 0x0F4656, 0x0E2C28, 0x0A1615, 0x0C2F3A, 0x4A3214, 0x15201A, 0x0A1A1E]
        case .deck: [0x2F2A78, 0x1B1F52, 0x0E3F58, 0x171640, 0x0B0D1E, 0x0B2A3E, 0x2A1746, 0x0F1230, 0x08161F]
        }
        return hex.map {
            Color(red: Double($0 >> 16) / 255, green: Double(($0 >> 8) & 255) / 255, blue: Double($0 & 255) / 255)
        }
    }
}
