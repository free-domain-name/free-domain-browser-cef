// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import OSLog
import SwiftUI
import WebKit

private let navigationLog = Logger(subsystem: "org.free-domain.browser.ios", category: "navigation")

/// Where the page in a tab came from. Shown as the status pill under the page,
/// mirroring the desktop builds.
enum PageSource: String {
    case start
    case registry
    case publicWeb
    case claim
    case error

    var label: String {
        switch self {
        case .start: return "Start page"
        case .registry: return "Registry"
        case .publicWeb: return "Public DNS"
        case .claim: return "Unregistered"
        case .error: return "Error"
        }
    }

    var tint: Color {
        switch self {
        case .registry: return .teal
        case .publicWeb: return .blue
        case .claim, .error: return .orange
        case .start: return .secondary
        }
    }
}

@MainActor
final class Tab: NSObject, ObservableObject, Identifiable {
    /// Whether new tabs keep cookies for the next launch. The settings screen
    /// turns this off; the tabs that are already open keep the data store they
    /// were born with, because WebKit cannot swap one underneath a live page.
    static var cookiesEnabled = true

    let id = UUID()
    let webView: WKWebView

    @Published var title = "New tab"
    @Published var address = ""
    @Published var isLoading = false
    @Published var progress = 0.0
    @Published var source: PageSource = .start
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var lastError: String?

    var onNewTab: ((URL) -> Void)?
    var onOpenExternally: ((URL) -> Void)?
    /// Called with the title and the address once a page the browser fetched
    /// has finished drawing, so the history can record it.
    var onVisited: ((String, String) -> Void)?

    private var navigationDelegate: TabNavigationDelegate?
    private var observations: [NSKeyValueObservation] = []

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(FDNSchemeHandler.shared, forURLScheme: "fdn")
        if !Tab.cookiesEnabled {
            configuration.websiteDataStore = .nonPersistent()
        }
        configuration.applicationNameForUserAgent = "FreeDomainBrowser/0.1 iOS"
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()

        let delegate = TabNavigationDelegate()
        delegate.tab = self
        navigationDelegate = delegate
        webView.navigationDelegate = delegate
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        observations = [
            webView.observe(\.title, options: [.new]) { [weak self] webView, _ in
                let value = webView.title ?? ""
                Task { @MainActor in
                    if !value.isEmpty { self?.title = value }
                }
            },
            webView.observe(\.url, options: [.new]) { [weak self] webView, _ in
                let value = webView.url
                Task { @MainActor in
                    guard let self, let url = value else { return }
                    if url.scheme == "about" || url.absoluteString == "about:blank" { return }
                    self.address = url.absoluteString
                }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] webView, _ in
                let value = webView.isLoading
                Task { @MainActor in self?.isLoading = value }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
                let value = webView.estimatedProgress
                Task { @MainActor in self?.progress = value }
            },
        ]
    }

    func load(_ url: URL) {
        lastError = nil
        address = url.absoluteString
        source = url.scheme?.lowercased() == "fdn" ? .registry : .publicWeb
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("FreeDomainBrowser/0.1 iOS", forHTTPHeaderField: "User-Agent")
        webView.load(request)
        refreshFlags()
    }

    func loadHTML(_ html: String, source: PageSource) {
        lastError = nil
        self.source = source
        address = ""
        webView.loadHTMLString(html, baseURL: nil)
        refreshFlags()
    }

    func refreshFlags() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    // MARK: - Navigation events, forwarded from the delegate

    func navigationStarted() {
        lastError = nil
        isLoading = true
        refreshFlags()
    }

    func navigationCommitted() {
        if let url = webView.url, url.scheme != "about", url.absoluteString != "about:blank" {
            address = url.absoluteString
            if url.scheme?.lowercased() == "fdn" {
                source = .registry
            } else if url.scheme?.lowercased() == "http" || url.scheme?.lowercased() == "https" {
                source = .publicWeb
            }
        }
    }

    func navigationFinished() {
        isLoading = false
        progress = 1
        if let url = webView.url, url.scheme != "about", url.absoluteString != "about:blank" {
            address = url.absoluteString
        }
        if let value = webView.title, !value.isEmpty { title = value }
        refreshFlags()
        logRenderedText()
        // Only pages the browser actually fetched belong in the history: the
        // start page and the claim page are the browser's own words.
        if !address.isEmpty, source == .registry || source == .publicWeb {
            onVisited?(title, address)
        }
    }

    /// Debug-only probe: the first lines of the rendered document, so a headless
    /// run can be checked without a screenshot.
    private func logRenderedText() {
        #if DEBUG
        let script = "document.title + ' || ' + (document.body ? document.body.innerText.slice(0, 160).replace(/\\s+/g, ' ') : '')"
        webView.evaluateJavaScript(script) { value, error in
            if let error {
                navigationLog.error("rendered text unavailable: \(error.localizedDescription, privacy: .public)")
            } else {
                navigationLog.info("rendered \(String(describing: value), privacy: .public)")
            }
        }
        #endif
    }

    func navigationFailed(_ error: Error) {
        isLoading = false
        let nsError = error as NSError
        guard nsError.code != NSURLErrorCancelled else { return }
        lastError = nsError.localizedDescription
    }
}

/// Kept outside `Tab` so the WebKit delegate callbacks stay nonisolated.
final class TabNavigationDelegate: NSObject, WKNavigationDelegate {
    weak var tab: Tab?

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""

        if navigationAction.targetFrame == nil {
            decisionHandler(.cancel)
            Task { @MainActor in
                if scheme == "mailto" || scheme == "tel" || url.host?.hasSuffix("github.com") == true {
                    self.tab?.onOpenExternally?(url)
                } else {
                    self.tab?.onNewTab?(url)
                }
            }
            return
        }

        if scheme != "http", scheme != "https", scheme != "fdn", scheme != "about" {
            decisionHandler(.cancel)
            Task { @MainActor in self.tab?.onOpenExternally?(url) }
            return
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        Task { @MainActor in self.tab?.navigationStarted() }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        Task { @MainActor in self.tab?.navigationCommitted() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navigationLog.info("finished url=\(webView.url?.absoluteString ?? "-", privacy: .public) title=\(webView.title ?? "-", privacy: .public)")
        Task { @MainActor in self.tab?.navigationFinished() }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationLog.error("failed url=\(webView.url?.absoluteString ?? "-", privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        Task { @MainActor in self.tab?.navigationFailed(error) }
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        navigationLog.error("provisional failed url=\(webView.url?.absoluteString ?? "-", privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        Task { @MainActor in self.tab?.navigationFailed(error) }
    }
}
