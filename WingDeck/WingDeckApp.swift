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

        Settings {
            SettingsView()
                .environment(appDelegate.deckStore)
                .environment(appDelegate.iconProvider)
                .environment(displays)
                .environment(appDelegate.agents)
                .environment(appDelegate.light)
                .environment(appDelegate.accessibility)
                .environment(appDelegate.plugs)
                .environment(appDelegate.robot)
        }
        .commands {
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
