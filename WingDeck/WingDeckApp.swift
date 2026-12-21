//
//  WingDeckApp.swift
//  WingDeck
//
//  Created by Murat Onur Yahsi on 10.12.26.
//

import SwiftUI

@main
struct WingDeckApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        let displays = appDelegate.displayManager

        Settings { EmptyView() }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Einstellungen …") {
                    NotificationCenter.default.post(name: .wingDeckSettings, object: nil)
                }.keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("Bildschirm") {
                Button("Nächster Bildschirm") { displays.moveToNextDisplay() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Divider()
                Toggle("Bildschirm füllen", isOn: Binding(
                    get: { displays.fillScreen },
                    set: { displays.fillScreen = $0 }
                ))
                .keyboardShortcut("f", modifiers: [.command, .option])
                Toggle("Immer oben", isOn: Binding(
                    get: { displays.alwaysOnTop },
                    set: { displays.alwaysOnTop = $0 }
                ))
                .keyboardShortcut("t", modifiers: [.command, .option])
            }
        }
    }
}
