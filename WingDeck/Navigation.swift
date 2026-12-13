//
//  Navigation.swift
//  WingDeck
//
//  Globale Tastenkürzel über die Carbon-Hotkey-API.
//

import Carbon.HIToolbox
import Foundation

/// Globale Tastenkürzel über die Carbon-Hotkey-API (braucht keine Bedienungshilfen-Freigabe).
final class GlobalHotKeys {
    struct Shortcut {
        let keyCode: Int
        let title: String
        let action: () -> Void
    }

    static let modifierSymbols = "⌃⌥⌘"
    private static let modifiers = UInt32(controlKey | optionKey | cmdKey)

    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?
    private var actions: [UInt32: () -> Void] = [:]

    func register(_ shortcuts: [Shortcut]) {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let hotKeys = Unmanaged<GlobalHotKeys>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKeys.actions[id.id]?() }
            return noErr
        }, 1, &spec, context, &handler)

        for (index, shortcut) in shortcuts.enumerated() {
            let id = EventHotKeyID(signature: OSType(0x5744_4B59), id: UInt32(index + 1)) // 'WDKY'
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(shortcut.keyCode), Self.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr,
               let ref {
                refs.append(ref)
                actions[id.id] = shortcut.action
            }
        }
    }

    /// Für die Anzeige in den Einstellungen.
    static let descriptions: [(String, String)] = [
        ("\(modifierSymbols)W", "Deck zeigen/verbergen"),
        ("\(modifierSymbols)→", "Auf nächsten Bildschirm"),
        ("\(modifierSymbols)1 … \(DeckSection.allCases.count)", "Zum Abschnitt (Mac 1–\(DeckPage.mac.sections.count) · Zuhause \(DeckPage.mac.sections.count + 1)–\(DeckSection.allCases.count))"),
    ]
}
