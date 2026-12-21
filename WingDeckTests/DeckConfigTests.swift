//
//  DeckConfigTests.swift
//  WingDeckTests
//

import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import WingDeck

struct DeckConfigCodingTests {
    @Test func dekodiertAlleAktionstypen() throws {
        let json = """
        {
          "version": 1,
          "buttons": [
            { "title": "Xcode", "symbol": "hammer", "color": "blue",
              "action": { "type": "app", "value": "com.apple.dt.Xcode" } },
            { "title": "HKA", "action": { "type": "open", "value": "~/HKA" } },
            { "title": "GitHub", "action": { "type": "url", "value": "https://github.com" } },
            { "title": "Licht an", "action": { "type": "shortcut", "value": "Licht an" } },
            { "title": "Aus", "action": { "type": "script", "value": "pmset displaysleepnow" } },
            { "title": "Shot", "action": { "type": "keys", "value": "cmd+shift+4" } }
          ]
        }
        """
        let config = try JSONDecoder().decode(DeckConfig.self, from: Data(json.utf8))
        #expect(config.buttons.map(\.action) == [
            .app("com.apple.dt.Xcode"), .open("~/HKA"), .url("https://github.com"),
            .shortcut("Licht an"), .script("pmset displaysleepnow"), .keys("cmd+shift+4"),
        ])
        #expect(config.buttons[0].symbol == "hammer")
        #expect(config.buttons[1].symbol == nil)
    }

    @Test func unbekannterTypWirftFehler() {
        let json = #"{ "version": 1, "buttons": [ { "title": "X", "action": { "type": "teleport", "value": "" } } ] }"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(DeckConfig.self, from: Data(json.utf8))
        }
    }

    @Test func nurKeysAktionenBrauchenBedienungshilfen() {
        #expect(DeckConfig.default.needsAccessibility)
        #expect(!DeckConfig(buttons: [DeckButton(title: "A", action: .app("Xcode"))]).needsAccessibility)
        #expect(DeckConfig(buttons: [DeckButton(title: "K", action: .keys("cmd+c"))]).needsAccessibility)
    }

    @Test func standardConfigUeberlebtRundreise() throws {
        let data = try DeckConfig.encoder.encode(DeckConfig.default)
        let decoded = try JSONDecoder().decode(DeckConfig.self, from: data)
        #expect(decoded == DeckConfig.default)
        #expect(!DeckConfig.default.buttons.isEmpty)
    }
}

struct KeyComboTests {
    @Test func parstModifierUndTaste() throws {
        let combo = try #require(KeyCombo(parsing: "cmd+shift+4"))
        #expect(combo.keyCode == 21)
        #expect(combo.flags == [.maskCommand, .maskShift])
    }

    @Test func aliaseUndGrossschreibung() throws {
        let combo = try #require(KeyCombo(parsing: " Ctrl + Option + Space "))
        #expect(combo.keyCode == 49)
        #expect(combo.flags == [.maskControl, .maskAlternate])
        #expect(KeyCombo(parsing: "⌘+⇧+3")?.flags == [.maskCommand, .maskShift])
    }

    @Test func ungueltigeKombinationen() {
        #expect(KeyCombo(parsing: "") == nil)
        #expect(KeyCombo(parsing: "cmd+shift") == nil)        // keine Taste
        #expect(KeyCombo(parsing: "cmd+a+b") == nil)          // zwei Tasten
        #expect(KeyCombo(parsing: "hyper+a") == nil)          // unbekannter Modifier
    }

    @Test func funktionsUndPfeiltasten() {
        #expect(KeyCombo(parsing: "f5")?.keyCode == 96)
        #expect(KeyCombo(parsing: "cmd+left")?.keyCode == 123)
    }
}

@MainActor
struct DeckConfigStoreTests {
    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("WingDeckTests-\(UUID().uuidString)")
            .appendingPathComponent("deck.json")
    }

    @Test func fehlendeDateiSchreibtStandard() throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()
        #expect(store.config == DeckConfig.default)
        #expect(store.error == nil)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func kaputtesJSONBehaeltLetzteGueltigeConfig() throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()

        try Data("{ kaputt".utf8).write(to: file)
        store.load()

        #expect(store.config == DeckConfig.default)
        #expect(store.error != nil)
    }

    @Test func gueltigeAenderungWirdUebernommen() throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()

        let custom = DeckConfig(buttons: [DeckButton(title: "Nur einer", action: .url("https://example.com"))])
        try DeckConfig.encoder.encode(custom).write(to: file)
        store.load()

        #expect(store.config == custom)
        #expect(store.error == nil)
    }

    /// Wartet bis zu zwei Sekunden darauf, dass der Store die neue Config übernimmt.
    private func waitForConfig(_ store: DeckConfigStore, _ expected: DeckConfig) async -> Bool {
        for _ in 0..<40 {
            if store.config == expected { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    @Test func laedtNachAenderungInPlaceAutomatischNeu() async throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()
        store.startWatching()

        let custom = DeckConfig(buttons: [DeckButton(title: "In place", action: .url("https://a.example"))])
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: DeckConfig.encoder.encode(custom))
        try handle.close()

        #expect(await waitForConfig(store, custom))
    }

    @Test func laedtNachAtomaremSpeichernAutomatischNeu() async throws {
        let file = temporaryFile()
        let store = DeckConfigStore(fileURL: file)
        store.load()
        store.startWatching()

        let first = DeckConfig(buttons: [DeckButton(title: "Atomar 1", action: .url("https://b.example"))])
        try DeckConfig.encoder.encode(first).write(to: file, options: .atomic)
        #expect(await waitForConfig(store, first))

        // Zweites Ersetzen prüft, dass der Datei-Watcher nach dem Ersetzen neu angelegt wurde.
        let second = DeckConfig(buttons: [DeckButton(title: "Atomar 2", action: .url("https://c.example"))])
        try DeckConfig.encoder.encode(second).write(to: file, options: .atomic)
        #expect(await waitForConfig(store, second))
    }
}

@MainActor
struct DeckEditorTests {
    @Test func verschiebenMitGemischtenGruppen() {
        var config = DeckConfig(buttons: [
            DeckButton(title: "A", icon: "a.png", action: .app("A")),
            DeckButton(title: "B", action: .open("/tmp")),
            DeckButton(title: "C", action: .app("C"))
        ])
        #expect(config.place(0, in: "Apps", at: -1) == 0)
        #expect(config.place(0, in: "Apps", at: 1) == 2)
        #expect(config.buttons.map(\.title) == ["C", "B", "A"])
        #expect(config.assign(0, to: " Ordner ") == 2)
        #expect(config.positions(in: "Ordner") == [0, 2])
        #expect(config.buttons[1].icon == "a.png")
        #expect(config.buttons[2].action == .app("C"))
    }

    @Test func freiesVerschiebenOhneVertauschen() throws {
        var config = DeckConfig(buttons: [
            DeckButton(title: "A", icon: "a.png", action: .app("A")),
            DeckButton(title: "X", action: .open("/tmp")),
            DeckButton(title: "B", action: .app("B")),
            DeckButton(title: "C", action: .app("C")),
            DeckButton(title: "Y", action: .open("/Users"))
        ])
        let original = config
        #expect(config.place(0, in: "Apps", at: 2) == 3)
        #expect(config.buttons.map(\.title) == ["B", "X", "C", "A", "Y"])
        #expect(config.place(3, in: "Apps", at: 0) == 0)
        #expect(config == original)
        let selected = config.place(0, in: "Ordner", at: 1)
        #expect(config.buttons[selected].icon == "a.png")
        #expect(config.buttons[selected].action == .app("A"))
        #expect(config.positions(in: "Ordner").map { config.buttons[$0].title } == ["X", "A", "Y"])
        let saved = try DeckConfig.encoder.encode(config)
        #expect(try JSONDecoder().decode(DeckConfig.self, from: saved) == config)
        let last = config.place(selected, in: "Apps", at: 2)
        #expect(config.buttons[last].title == "A")
        #expect(config.positions(in: "Apps").map { config.buttons[$0].title } == ["B", "C", "A"])
    }

    @Test func links() {
        #expect(DeckConfig.webLink(" example.com ")?.action == .url("https://example.com"))
        #expect(DeckConfig.webLink("file:///tmp") == nil)
        #expect(DeckConfig.webLink("") == nil)
    }

    @Test func sichernUndKonflikteErkennen() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("deck.json")
        let store = DeckConfigStore(fileURL: url)
        store.load()
        let old = try Data(contentsOf: url)
        var new = store.config
        new.buttons.removeFirst()
        try store.save(new, replacing: .default)
        #expect(try Data(contentsOf: url.appendingPathExtension("bak")) == old)
        store.load()
        #expect(store.config == new)
        try old.write(to: url)
        #expect(throws: DeckConfigStore.EditError.self) { try store.save(.default, replacing: new) }
        #expect(try Data(contentsOf: url) == old)
        let optional = Data(#"{"version":1,"buttons":[{"title":"Test","group":null,"action":{"type":"app","value":"Test"}}]}"#.utf8)
        try optional.write(to: url)
        store.load()
        try store.save(new, replacing: store.config)
        #expect(store.config == new)
        let extended = Data(#"{"version":1,"buttons":[],"future":true}"#.utf8)
        try extended.write(to: url)
        store.load()
        #expect(throws: DeckConfigStore.EditError.self) { try store.save(.default, replacing: store.config) }
        #expect(try Data(contentsOf: url) == extended)
    }
}

struct DeckDirectoryTests {
    @Test func appSucheUndOrdnerauswahl() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let tools = root.appendingPathComponent("Tools", isDirectory: true)
        let first = root.appendingPathComponent("Alpha.app", isDirectory: true)
        let second = tools.appendingPathComponent("Zwei.app", isDirectory: true)
        for dir in [first, second, first.appendingPathComponent("Helfer.app"), root.appendingPathComponent(".Privat.app")] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data().write(to: root.appendingPathComponent("Datei.txt"))
        #expect(try DeckDirectory.children(of: root).map(\.lastPathComponent) == ["Alpha.app", "Tools"])
        #expect(DeckDirectory.applications(in: [root, tools]).map(\.lastPathComponent) == ["Alpha.app", "Zwei.app"])
        #expect(DeckDirectory.button(second).action == .app(second.path))
        #expect(DeckDirectory.button(second).title == "Zwei")
        #expect(DeckDirectory.button(tools).action == .open(tools.path))
    }
}

extension DeckDirectoryTests {
    @Test func safariLinkBleibtErhalten() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: root) }
        let apps = root.appendingPathComponent("Applications")
        let safari = root.appendingPathComponent("System/Safari.app")
        let link = apps.appendingPathComponent("Safari.app")
        let nested = apps.appendingPathComponent("Tools/More/Editor.app")
        for dir in [safari, nested] {
            try manager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try manager.createSymbolicLink(at: link, withDestinationURL: safari)
        // Wie bei /Applications/Safari.app trägt der Link selbst das Finder-Attribut „versteckt“.
        try #require(lchflags(link.path, UInt32(UF_HIDDEN)) == 0)
        try manager.createSymbolicLink(at: apps.appendingPathComponent("Loop"), withDestinationURL: apps)
        try manager.createSymbolicLink(at: apps.appendingPathComponent("Missing.app"),
                                       withDestinationURL: root.appendingPathComponent("Gone.app"))
        try Data().write(to: apps.appendingPathComponent("Fake.app"))
        let found = DeckDirectory.applications(in: [apps])
        #expect(found.map(\.lastPathComponent) == ["Editor.app", "Safari.app"])
        #expect(found.last?.deletingLastPathComponent().lastPathComponent == "Applications")
        let unique = DeckDirectory.applications(in: [apps, safari.deletingLastPathComponent()], extras: [safari])
        #expect(unique == found)
    }
}

@Test func bekannteWebsitesUndDirekteLinks() {
    #expect(DeckConfig.webLink("  YouTube ")?.action == .url("https://www.youtube.com"))
    #expect(DeckConfig.webLink("git lab")?.title == "GitLab")
    #expect(DeckConfig.webLink("GITLAB")?.action == .url("https://gitlab.com"))
    #expect(DeckWebsite.homepage("github.com")?.name == "GitHub")
    #expect(DeckConfig.webLink("https://youtube.com/")?.title == "YouTube")
    #expect(DeckConfig.webLink("https://youtube.com/")?.action == .url("https://youtube.com/"))
    #expect(DeckWebsite.homepage("https://gitlab.com/project") == nil)
    #expect(DeckConfig.webLink("yt")?.title == "YouTube")
    #expect(DeckWebsite.suggestions("git").map(\.name) == ["GitLab", "GitHub"])
    #expect(DeckConfig.webLink("unbekannt") == nil)
    #expect(DeckConfig.webLink("you") == nil)
    #expect(DeckConfig.webLink("gitlab.example.org/team")?.action == .url("https://gitlab.example.org/team"))
    let video = "https://www.youtube.com/watch?v=Example&t=90#detail"
    #expect(DeckConfig.webLink(video)?.action == .url(video))
    #expect(DeckConfig.webLink("javascript:alert(1)") == nil)
    #expect(DeckConfig.webLink("https://user:pass@example.com") == nil)
    for site in DeckWebsite.all {
        #expect(DeckConfig.webLink(site.name)?.action == .url("https://" + site.host))
    }
}

@MainActor
@Test func websiteLogosAusDemAppPaket() throws {
    for site in DeckWebsite.all {
        let button = try #require(DeckConfig.webLink(site.name))
        #expect(button.websiteLogo?.host == site.host)
        let image = try #require(NSImage(named: site.assetName))
        #expect(image.representations.contains { max($0.pixelsWide, $0.pixelsHigh) >= 240 })
    }
    #expect(DeckWebsite.logo(for: "https://youtube.com/watch?v=123")?.name == "YouTube")
    #expect(DeckWebsite.logo(for: "https://youtu.be/123")?.name == "YouTube")
    #expect(DeckWebsite.logo(for: "https://music.youtube.com/")?.name == "YouTube Music")
    #expect(DeckWebsite.logo(for: "https://gitlab.com/group/project")?.name == "GitLab")
    #expect(DeckWebsite.logo(for: "https://gitlab.com.example.org") == nil)
    #expect(DeckButton(title: "Test", icon: "custom.png", action: .url("https://youtube.com")).websiteLogo == nil)
}

@Test func websucheUndTreffer() throws {
    #expect(DeckSearch.query("https://example.com/private") == nil)
    #expect(DeckSearch.query("user@example.com") == nil)
    let query = try #require(DeckSearch.query("Zürich & Berlin"))
    #expect(URLComponents(url: query, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "Zürich & Berlin")
    let result = try #require(URL(string: "https://duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Ftest%3Fa%3D1%26b%3D2"))
    #expect(DeckSearch.result(result)?.absoluteString == "https://example.com/test?a=1&b=2")
    #expect(DeckSearch.result(query) == nil)
    #expect(DeckSearch.result(URL(fileURLWithPath: "/tmp")) == nil)
}

@Test func websiteIconAusSeitenkopf() throws {
    let origin = try #require(URL(string: "https://example.com/"))
    let html = """
    <link rel="icon" href="/tiny.ico" sizes="16x16">
    <link href='assets/touch.png' rel='apple-touch-icon'>
    <link href="//other.com/image.png" rel=icon>
    <link rel=icon href="file:///tmp/icon.png">
    <link rel="shortcut icon" href="/tiny.ico">
    <link href="/normal.png" rel="icon" sizes="64x64">
    """
    #expect(WebsiteArtwork.candidates(html, origin: origin).map(\.path) == ["/assets/touch.png", "/normal.png", "/tiny.ico"])
}

@Test func keineAutomatischeAbfrageLokalerAdressen() throws {
    for value in ["https://127.0.0.1", "https://[::1]", "https://printer.local", "https://internal", "https://example.org:8080"] {
        let url = try #require(URL(string: value))
        #expect(!WebsiteArtwork.supportsDiscovery(url))
    }
    let website = try #require(URL(string: "https://example.org/"))
    #expect(WebsiteArtwork.supportsDiscovery(website))
}
