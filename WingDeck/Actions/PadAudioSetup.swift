import AppKit
import ApplicationServices
import os

/// macOS bietet die Freigabe für iPad-Audio in Audio-MIDI-Setup an.
enum PadAudioSetup {
    static let bundleID = "com.apple.audio.AudioMIDISetup"
    static var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }

    static func open() {
        if let url { NSWorkspace.shared.open(url) }
    }

    static func application() async -> NSRunningApplication? {
        if let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            let root = AXUIElementCreateApplication(existing.processIdentifier)
            if let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement], !windows.isEmpty {
                return existing
            }
        }
        guard let url else { return nil }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        return try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    static func isEnable(_ title: String) -> Bool {
        ["Aktivieren", "Enable", "Etkinleştir"].contains(title)
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success else { return nil }
        return result
    }

    private static func string(_ element: AXUIElement, _ key: String) -> String {
        attribute(element, key) as? String ?? ""
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func rows(_ element: AXUIElement, depth: Int) -> [AXUIElement] {
        guard depth > 0 else { return [] }
        let role = string(element, kAXRoleAttribute)
        if role == kAXOutlineRole || role == kAXTableRole {
            return attribute(element, kAXRowsAttribute) as? [AXUIElement] ?? []
        }
        return children(element).flatMap { rows($0, depth: depth - 1) }
    }

    private static func contents(_ element: AXUIElement, depth: Int) -> [AXUIElement] {
        guard depth > 0 else { return [element] }
        return [element] + children(element).flatMap { contents($0, depth: depth - 1) }
    }

    // Audio-MIDI-Setup legt Symbol, Namen und Taste in getrennte Zellen derselben Zeile.
    static func matches(labels: [String], descriptions: [String]) -> Bool {
        labels.contains { $0.localizedCaseInsensitiveContains("iPad") }
            && descriptions.contains { $0.contains("iOS") }
    }

    static func activate(in app: NSRunningApplication) -> Bool {
        guard app.bundleIdentifier == bundleID, !app.isTerminated else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.4)
        let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
        let candidates = windows.flatMap { rows($0, depth: 6) }.compactMap { row -> AXUIElement? in
            let nodes = contents(row, depth: 3)
            guard let button = nodes.first(where: {
                string($0, kAXRoleAttribute) == kAXButtonRole && isEnable(string($0, kAXTitleAttribute))
            }), matches(labels: nodes.map { string($0, kAXValueAttribute) },
                        descriptions: nodes.map { string($0, kAXDescriptionAttribute) }) else { return nil }
            return button
        }
        guard candidates.count == 1, let control = candidates.first,
              isEnable(string(control, kAXTitleAttribute)) else { return false }
        let result = AXUIElementPerformAction(control, kAXPressAction as CFString)
        Logger(subsystem: "de.muratonuryahsi.WingDeck", category: "USB").info("Aktivierung über Bedienungshilfen: \(result.rawValue)")
        return result == .success
    }
}
