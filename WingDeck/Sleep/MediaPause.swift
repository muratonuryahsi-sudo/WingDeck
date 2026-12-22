//
//  MediaPause.swift
//  WingDeck
//

import AppKit
import Foundation

/// Hält die laufende Wiedergabe an (Safari, Chrome, Spotify, TV …).
nonisolated enum MediaPause {
    private typealias SendCommand = @convention(c) (UInt32, CFDictionary?) -> Bool
    /// `kMRPause`: reiner Pausebefehl. Die Medientaste würde bei Stille etwas starten.
    private static let pauseCommand: UInt32 = 1

    static func pauseAll() async {
        pauseSpotify()
        // Der zweite Befehl erreicht eine App, die erst nach der ersten Pause als aktive Wiedergabe gilt.
        for _ in 0..<2 where !Task.isCancelled {
            sendPause()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    @discardableResult
    static func sendPause() -> Bool {
        guard let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let symbol = dlsym(library, "MRMediaRemoteSendCommand") else { return false }
        return unsafeBitCast(symbol, to: SendCommand.self)(pauseCommand, nil)
    }

    /// Nicht abwarten: Ein offener Berechtigungsdialog darf den Ruhezustand nicht aufhalten.
    private static func pauseSpotify() {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else { return }
        Task.detached {
            try? await ActionRunner.runProcess("/usr/bin/osascript", ["-e", #"tell application "Spotify" to pause"#])
        }
    }
}
