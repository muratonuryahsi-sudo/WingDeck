import SwiftUI
import WebKit

nonisolated enum DeckSearch {
    static func query(_ text: String) -> URL? {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, !term.contains("://"), !term.contains("@"), !term.contains("/"),
              !term.contains("?"), !term.contains("#"), !term.contains("\\") else { return nil }
        var components = URLComponents(string: "https://html.duckduckgo.com/html/")
        components?.queryItems = [URLQueryItem(name: "q", value: term)]
        return components?.url
    }

    static func isSearch(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host?.lowercased() else { return false }
        return ["duckduckgo.com", "www.duckduckgo.com", "html.duckduckgo.com", "lite.duckduckgo.com"].contains(host)
    }

    static func result(_ url: URL) -> URL? {
        let target: URL
        if isSearch(url) {
            guard url.path == "/l",
                  let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "uddg" })?.value,
                  let decoded = URL(string: raw) else { return nil }
            target = decoded
        } else { target = url }
        guard !isSearch(target), DeckConfig.webLink(target.absoluteString) != nil,
              ["http", "https"].contains(target.scheme?.lowercased() ?? "") else { return nil }
        return target
    }
}

/// Nur die Suchseite anzeigen. Einen angetippten Treffer zur Vorschau übernehmen.
struct DeckWebSearch: NSViewRepresentable {
    let request: URL
    let choose: (URL) -> Void
    let failed: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let browser = WKWebView(frame: .zero, configuration: config)
        browser.navigationDelegate = context.coordinator
        browser.load(URLRequest(url: request, timeoutInterval: 15))
        return browser
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.navigationDelegate = nil
        nsView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let search: DeckWebSearch
        init(_ search: DeckWebSearch) { self.search = search }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = action.request.url else { return .cancel }
            if action.navigationType == .linkActivated, let result = DeckSearch.result(url) {
                search.choose(result)
                return .cancel
            }
            return DeckSearch.isSearch(url) && url.path != "/l" && !action.shouldPerformDownload ? .allow : .cancel
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { search.failed() }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if (error as NSError).code != NSURLErrorCancelled { search.failed() }
        }
    }
}
