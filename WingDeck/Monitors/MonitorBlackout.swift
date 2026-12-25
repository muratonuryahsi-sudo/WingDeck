import AppKit

/// Schwarze Fenster über ausgeschalteten Monitoren. Ein Klick darauf schaltet den Monitor wieder an,
/// damit er auch ohne erreichbares Deck zurückkommt.
@MainActor
final class MonitorBlackout {
    var onClick: (String) -> Void = { _ in }
    private var ids: Set<String> = []
    private var windows: [NSWindow] = []
    private var observer: NSObjectProtocol?

    func show(_ ids: Set<String>) {
        self.ids = ids
        if observer == nil, !ids.isEmpty {
            // Nach Aufwachen, Anstecken oder Drehen neu auf den Monitor legen.
            observer = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.place() }
            }
        }
        place()
    }

    private func place() {
        let old = windows
        windows = NSScreen.screens.compactMap { screen in
            guard let id = screen.monitorUUID, ids.contains(id) else { return nil }
            let window = BlackoutWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.backgroundColor = .black
            window.hasShadow = false
            window.animationBehavior = .none
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            window.contentView = BlackoutView { [weak self] in self?.onClick(id) }
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            return window
        }
        old.forEach { $0.orderOut(nil) }
    }
}

private final class BlackoutWindow: NSPanel {
    /// Auch Menüleiste und Dock abdecken.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class BlackoutView: NSView {
    private let onClick: () -> Void

    init(onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) wird nicht verwendet") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }
}
