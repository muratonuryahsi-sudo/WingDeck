//
//  TrackpadSwipe.swift
//  WingDeck
//
//  Zwei-Finger-Wischen auf dem Trackpad als Seitenwechsel.
//

import AppKit
import SwiftUI

/// Sammelt die Scroll-Ereignisse einer Zwei-Finger-Geste und meldet höchstens eine Wischbewegung je Geste.
nonisolated struct TrackpadSwipeTracker {
    enum Phase {
        case began
        case changed
        case ended
    }

    private var translation = CGSize.zero
    private var isTracking = false

    /// Gibt die bisherige Bewegung zurück, sobald sie klar waagerecht über der Schwelle liegt.
    mutating func feed(_ phase: Phase, delta: CGSize) -> CGSize? {
        if phase == .began {
            translation = .zero
            isTracking = true
        }
        guard isTracking else { return nil }
        translation.width += delta.width
        translation.height += delta.height

        if PageSwipeDetector.isHorizontalSwipe(translation) {
            isTracking = false
            return translation
        }
        // Wer senkrecht scrollt, soll in derselben Geste nicht versehentlich die Seite wechseln.
        if phase == .ended || abs(translation.height) >= PageSwipeDetector.horizontalThreshold {
            isTracking = false
        }
        return nil
    }
}

extension View {
    /// Meldet waagerechtes Zwei-Finger-Wischen im Fenster dieser Ansicht.
    func onTrackpadSwipe(perform action: @escaping (CGSize) -> Void) -> some View {
        background(TrackpadSwipeReader(action: action))
    }
}

/// Liest Scroll-Ereignisse nur mit, damit senkrechtes Scrollen unverändert bei den Feeds ankommt.
private struct TrackpadSwipeReader: NSViewRepresentable {
    let action: (CGSize) -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) { view.action = action }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) { view.stop() }

    final class MonitorView: NSView {
        var action: ((CGSize) -> Void)?
        private var tracker = TrackpadSwipeTracker()
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                self?.handle(event)
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func handle(_ event: NSEvent) {
            // Mausrad (ohne Phase) und Nachlauf nach dem Loslassen (nur momentumPhase) zählen nicht.
            guard event.window === window, let phase = Self.phase(of: event) else { return }
            let delta = CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY)
            if let swipe = tracker.feed(phase, delta: delta) { action?(swipe) }
        }

        private static func phase(of event: NSEvent) -> TrackpadSwipeTracker.Phase? {
            if event.phase.contains(.began) { return .began }
            if event.phase.contains(.changed) { return .changed }
            if !event.phase.isDisjoint(with: [.ended, .cancelled]) { return .ended }
            return nil
        }
    }
}
