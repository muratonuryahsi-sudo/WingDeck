import Foundation

/// Lokale Vorschläge. Beim Tippen verlässt kein Suchbegriff das Deck.
nonisolated struct DeckWebsite: Identifiable {
    let name: String
    let host: String
    let aliases: [String]
    var id: String { host }

    init(_ name: String, _ host: String, _ aliases: String...) {
        self.name = name
        self.host = host
        self.aliases = aliases
    }

    static let all: [DeckWebsite] = [
        .init("YouTube", "www.youtube.com", "yt"),
        .init("GitLab", "gitlab.com"),
        .init("GitHub", "github.com", "gh"),
        .init("Google", "www.google.com"),
        .init("Gmail", "mail.google.com", "Google Mail"),
        .init("Google Drive", "drive.google.com", "Drive"),
        .init("Google Maps", "maps.google.com", "Maps"),
        .init("Google Kalender", "calendar.google.com", "Google Calendar"),
        .init("Google Docs", "docs.google.com"),
        .init("Google Meet", "meet.google.com"),
        .init("YouTube Music", "music.youtube.com", "yt music"),
        .init("ChatGPT", "chatgpt.com"),
        .init("Claude", "claude.ai"),
        .init("Gemini", "gemini.google.com"),
        .init("Copilot", "copilot.microsoft.com"),
        .init("Netflix", "www.netflix.com"),
        .init("Prime Video", "www.primevideo.com"),
        .init("Disney+", "www.disneyplus.com", "Disney Plus"),
        .init("Twitch", "www.twitch.tv"),
        .init("Spotify", "open.spotify.com"),
        .init("WhatsApp", "web.whatsapp.com", "WhatsApp Web"),
        .init("Discord", "discord.com"),
        .init("Instagram", "www.instagram.com"),
        .init("Reddit", "www.reddit.com"),
        .init("LinkedIn", "www.linkedin.com"),
        .init("X", "x.com", "Twitter"),
        .init("Facebook", "www.facebook.com"),
        .init("TikTok", "www.tiktok.com"),
        .init("Amazon", "www.amazon.de"),
        .init("eBay", "www.ebay.de"),
        .init("Outlook", "outlook.live.com"),
        .init("Teams", "teams.microsoft.com", "Microsoft Teams"),
        .init("OneDrive", "onedrive.live.com"),
        .init("iCloud", "www.icloud.com"),
        .init("Notion", "www.notion.so"),
        .init("Figma", "www.figma.com"),
        .init("Canva", "www.canva.com"),
        .init("Stack Overflow", "stackoverflow.com"),
        .init("Wikipedia", "www.wikipedia.org")
    ]

    private static func key(_ value: String) -> String {
        value.lowercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    static func named(_ input: String) -> DeckWebsite? {
        let term = key(input)
        return all.first { site in
            ([site.name] + site.aliases).contains { key($0) == term }
        }
    }

    static func suggestions(_ input: String) -> [DeckWebsite] {
        let term = key(input)
        guard !term.isEmpty else { return all }
        return all.filter { site in
            ([site.name, site.host] + site.aliases).contains { key($0).contains(term) }
        }
    }
}
