//
//  DeckIconProvider.swift
//  WingDeck
//
//  Lädt und cached echte App-Icons, Finder-Icons, eigene Bilddateien sowie
//  Website-Favicons (apple-touch-icon.png → favicon.ico) für Stream-Deck-Tasten.
//

import AppKit
import Foundation
import Observation

/// Reine Hilfsfunktionen für Cache-Schlüssel, Dateinamen und Favicon-Kandidaten-URLs.
nonisolated enum DeckIconLookup {
    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "icns", "webp", "tiff", "heic"]

    /// Eindeutiger Cache-Schlüssel für Tasten, die ein echtes Bild-Icon laden; `nil` für reine SF-Symbol-Tasten.
    static func cacheKey(for button: DeckButton) -> String? {
        if let icon = button.icon?.trimmingCharacters(in: .whitespacesAndNewlines), !icon.isEmpty {
            return "icon:\(icon)"
        }
        switch button.action {
        case .app(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : "app:\(trimmed)"
        case .open(let path):
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : "open:\(trimmed)"
        case .url(let urlString):
            let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : "url:\(trimmed)"
        case .media, .system, .timer, .shortcut, .script, .keys, .govee:
            return nil
        }
    }

    /// Ob ein `icon`-Wert direkt auf eine Bilddatei verweist (im Gegensatz zu App-Name/Bundle-ID).
    static func isImageFileReference(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let ext = URL(fileURLWithPath: trimmed).pathExtension.lowercased()
        if imageExtensions.contains(ext) { return true }
        return trimmed.contains("/") && !trimmed.hasSuffix(".app")
    }

    /// Reihenfolge der Favicon-Kandidaten für eine HTTP(S)-URL: zuerst `apple-touch-icon.png`, dann `favicon.ico`.
    /// Bewusst ohne Drittanbieter-/Google-Dienste.
    static func faviconCandidates(for urlString: String) -> [URL] {
        guard let components = normalizedWebOrigin(for: urlString) else { return [] }
        var touch = components
        touch.path = "/apple-touch-icon.png"
        var favicon = components
        favicon.path = "/favicon.ico"
        return [touch.url, favicon.url].compactMap { $0 }
    }

    /// Sicherer Cache-Dateiname (= Host) unter `Application Support/WingDeck/icons/`.
    static func cacheFileName(for urlString: String) -> String? {
        guard let host = normalizedWebOrigin(for: urlString)?.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        let sanitized = host.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let result = String(sanitized)
        guard !result.isEmpty, result != ".", result != ".." else { return nil }
        return result
    }

    private static func normalizedWebOrigin(for urlString: String) -> URLComponents? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URLComponents(string: trimmed),
              let scheme = parsed.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = parsed.host?.lowercased(),
              !host.isEmpty
        else {
            return nil
        }
        var origin = URLComponents()
        origin.scheme = scheme
        origin.host = host
        origin.port = parsed.port
        return origin
    }
}

/// Lädt Tasten-Icons asynchron, cached Ergebnisse im Speicher und Website-Favicons lokal auf der Festplatte.
@Observable
final class DeckIconProvider {
    private(set) var images: [String: NSImage] = [:]
    var isDemoMode: Bool

    let cacheDirectory: URL

    @ObservationIgnored private var inFlight: Set<String> = []
    @ObservationIgnored private var failed: Set<String> = []

    static var defaultCacheDirectory: URL {
        URL.applicationSupportDirectory
            .appendingPathComponent("WingDeck", isDirectory: true)
            .appendingPathComponent("icons", isDirectory: true)
    }

    init(cacheDirectory: URL = DeckIconProvider.defaultCacheDirectory, isDemoMode: Bool = false) {
        self.cacheDirectory = cacheDirectory
        self.isDemoMode = isDemoMode
    }

    /// Gibt das bereits geladene Icon aus dem Speicher-Cache zurück.
    func image(for button: DeckButton) -> NSImage? {
        guard let key = DeckIconLookup.cacheKey(for: button) else { return nil }
        return images[key]
    }

    /// Startet das asynchrone Laden, falls das Icon noch nicht im Speicher-Cache liegt.
    func loadIfNeeded(for button: DeckButton) {
        guard button.websiteLogo == nil, let key = DeckIconLookup.cacheKey(for: button) else { return }
        guard images[key] == nil, !inFlight.contains(key), !failed.contains(key) else { return }

        inFlight.insert(key)
        Task { [weak self] in
            guard let self else { return }
            defer { self.inFlight.remove(key) }
            if let loaded = await self.resolveImage(for: button) {
                self.images[key] = loaded
            } else {
                self.failed.insert(key)
            }
        }
    }

    // MARK: - Auflösung

    private func resolveImage(for button: DeckButton) async -> NSImage? {
        if let customIcon = button.icon?.trimmingCharacters(in: .whitespacesAndNewlines), !customIcon.isEmpty {
            return await resolveCustomIcon(customIcon)
        }
        switch button.action {
        case .app(let value):
            return resolveAppIcon(value)
        case .open(let path):
            return resolveFileIcon(path)
        case .url(let urlString):
            return await resolveFavicon(for: urlString)
        case .media, .system, .timer, .shortcut, .script, .keys, .govee:
            return nil
        }
    }

    private func resolveCustomIcon(_ value: String) async -> NSImage? {
        if DeckIconLookup.isImageFileReference(value) {
            let expanded = (value as NSString).expandingTildeInPath
            let url = URL(fileURLWithPath: expanded)
            if let data = await Self.readFileData(at: url), let image = Self.validImage(from: data) {
                return image
            }
            if FileManager.default.fileExists(atPath: expanded) {
                return NSWorkspace.shared.icon(forFile: expanded)
            }
            return nil
        }
        return resolveAppIcon(value)
    }

    private func resolveAppIcon(_ value: String) -> NSImage? {
        guard let appURL = ActionRunner.resolveAppURL(value) else { return nil }
        return NSWorkspace.shared.icon(forFile: appURL.path)
    }

    private func resolveFileIcon(_ path: String) -> NSImage? {
        let expanded = (path as NSString).expandingTildeInPath
        guard FileManager.default.fileExists(atPath: expanded) else { return nil }
        return NSWorkspace.shared.icon(forFile: expanded)
    }

    private func resolveFavicon(for urlString: String) async -> NSImage? {
        guard let fileName = DeckIconLookup.cacheFileName(for: urlString) else { return nil }
        let cachedFile = cacheDirectory.appendingPathComponent("web-v2").appendingPathComponent(fileName)
        if let data = await Self.readFileData(at: cachedFile), let image = Self.validImage(from: data) { return image }
        guard !isDemoMode else { return nil }

        let defaults = DeckIconLookup.faviconCandidates(for: urlString)
        guard let first = defaults.first else { return nil }
        let origin = first.deletingLastPathComponent()
        guard WebsiteArtwork.supportsDiscovery(origin) else { return nil }
        let found = await Task.detached(priority: .utility) { () -> CGImage? in
            var best: CGImage?
            var urls = defaults
            if let data = await WebsiteArtwork.fetch(origin, limit: 196608, html: true) {
                let links = WebsiteArtwork.candidates(String(decoding: data, as: UTF8.self), origin: origin)
                urls = Array(links.prefix(4)) + defaults
            }
            var seen = Set<URL>()
            for url in urls where seen.insert(url).inserted {
                guard let data = await WebsiteArtwork.fetch(url, limit: 1_048_576),
                      let image = WebsiteArtwork.thumbnail(data) else { continue }
                if min(image.width, image.height) > (best.map { min($0.width, $0.height) } ?? 0) { best = image }
                if min(image.width, image.height) >= 128 { break }
            }
            return best
        }.value
        if let found {
            if let png = NSBitmapImageRep(cgImage: found).representation(using: .png, properties: [:]) {
                await Self.writeFileData(png, to: cachedFile)
            }
            return NSImage(cgImage: found, size: .zero)
        }
        if let old = await Self.readFileData(at: cacheDirectory.appendingPathComponent(fileName)) {
            return Self.validImage(from: old)
        }
        return nil
    }

    private static func validImage(from data: Data) -> NSImage? {
        guard !data.isEmpty, let image = NSImage(data: data), image.isValid else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        return image
    }

    // MARK: - Hintergrund-I/O (Sendable)

    nonisolated private static func readFileData(at url: URL) async -> Data? {
        await Task.detached(priority: .utility) {
            try? Data(contentsOf: url)
        }.value
    }

    nonisolated private static func writeFileData(_ data: Data, to url: URL) async {
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }.value
    }
}
