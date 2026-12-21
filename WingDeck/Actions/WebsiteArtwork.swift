import Foundation
import ImageIO

nonisolated enum WebsiteArtwork {
    static func supportsDiscovery(_ url: URL) -> Bool {
        guard url.scheme == "https", url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), host.contains("."), !host.contains(":"),
              let suffix = host.split(separator: ".").last, suffix.contains(where: \.isLetter),
              !["local", "lan", "home", "localhost", "internal", "arpa"].contains(String(suffix)) else { return false }
        return true
    }

    static func allowed(_ url: URL, origin: URL) -> Bool {
        guard url.user == nil, url.password == nil, url.port == origin.port,
              let host = origin.host?.lowercased(), let candidate = url.host?.lowercased(),
              url.scheme == origin.scheme || (origin.scheme == "http" && url.scheme == "https") else { return false }
        return candidate == host || candidate == "www." + host || host == "www." + candidate
    }

    static func candidates(_ html: String, origin: URL) -> [URL] {
        let head = String(html.prefix(196608)).components(separatedBy: "</head>").first ?? ""
        guard let tags = try? NSRegularExpression(pattern: #"(?i)<link\s[^>]{1,2048}>"#),
              let attributes = try? NSRegularExpression(pattern: #"(?i)\s(rel|href|sizes)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#) else { return [] }
        var found: [(URL, Int)] = []
        for match in tags.matches(in: head, range: NSRange(head.startIndex..., in: head)).prefix(256) {
            guard let range = Range(match.range, in: head) else { continue }
            let tag = String(head[range])
            var values: [String: String] = [:]
            for attribute in attributes.matches(in: tag, range: NSRange(tag.startIndex..., in: tag)) {
                guard let key = Range(attribute.range(at: 1), in: tag) else { continue }
                for i in 2...4 {
                    if let value = Range(attribute.range(at: i), in: tag) {
                        values[tag[key].lowercased()] = String(tag[value])
                    }
                }
            }
            guard let rel = values["rel"]?.lowercased().split(whereSeparator: \.isWhitespace),
                  let href = values["href"], !href.isEmpty,
                  let url = URL(string: href.replacingOccurrences(of: "&amp;", with: "&"), relativeTo: origin)?.absoluteURL,
                  allowed(url, origin: origin) else { continue }
            let touch = rel.contains("apple-touch-icon") || rel.contains("apple-touch-icon-precomposed")
            guard touch || rel.contains("icon") else { continue }
            let size = values["sizes"]?.split(separator: "x").first.flatMap { Int($0) } ?? (touch ? 180 : 32)
            found.append((url, size))
        }
        var seen = Set<URL>()
        return found.sorted { $0.1 > $1.1 }.map(\.0).filter { seen.insert($0).inserted }
    }

    /// Die größte Darstellung einer ICO-Datei wählen und die Ausgabe begrenzen.
    static func thumbnail(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var best: CGImage?
        for i in 0..<min(16, CGImageSourceGetCount(source)) {
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                             kCGImageSourceThumbnailMaxPixelSize: 256]
            guard let icon = CGImageSourceCreateThumbnailAtIndex(source, i, options as CFDictionary),
                  min(icon.width, icon.height) >= 16,
                  min(icon.width, icon.height) > (best.map { min($0.width, $0.height) } ?? 0) else { continue }
            best = icon
        }
        return best
    }

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        let origin: URL
        init(_ origin: URL) { self.origin = origin }
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            guard let url = request.url, WebsiteArtwork.allowed(url, origin: origin) else { completionHandler(nil); return }
            completionHandler(request)
        }
    }

    static func fetch(_ url: URL, limit: Int, html: Bool = false) async -> Data? {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 6
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: URLRequest(url: url), delegate: Redirects(url))
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  html ? http.mimeType == "text/html" : http.expectedContentLength <= limit else { return nil }
            var data = Data()
            for try await byte in bytes {
                if data.count >= limit { return html ? data : nil }
                data.append(byte)
            }
            return data
        } catch { return nil }
    }
}
