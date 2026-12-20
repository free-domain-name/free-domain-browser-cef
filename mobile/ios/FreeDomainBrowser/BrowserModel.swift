// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation
import OSLog
import UIKit
import WebKit

private let libraryLog = Logger(subsystem: "org.free-domain.browser.ios", category: "library")

/// The three screens the browser keeps behind the bar at the bottom.
enum LibrarySheet: String, Identifiable, CaseIterable {
    case bookmarks
    case history
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bookmarks: return "Bookmarks"
        case .history: return "History"
        case .settings: return "Settings"
        }
    }
}

/// A name that answers both from the registry and from public DNS. The desktop
/// builds ask once per session; this shell asks per navigation.
struct NameConflict: Identifiable {
    let id = UUID()
    let name: String
    let registryURL: URL
    let publicURL: URL
}

@MainActor
final class BrowserModel: ObservableObject {
    /// The app has one window and one browser model; the URL delegate needs a
    /// way back to it.
    static let shared = BrowserModel()

    @Published private(set) var tabs: [Tab] = []
    @Published var activeID: UUID?
    @Published var address = ""
    @Published var isResolving = false
    @Published var conflict: NameConflict?
    @Published var sheet: LibrarySheet?
    /// The WebKit build the first page named: "WebKit 605.1.15". Empty until
    /// a page has answered, and never guessed.
    @Published private(set) var engineBar = ""

    let library = Library.shared
    let settings = SettingsStore.shared

    var activeTab: Tab? {
        tabs.first { $0.id == activeID }
    }

    // MARK: - Lifecycle

    func start() {
        guard tabs.isEmpty else { return }
        library.logger = { line in libraryLog.info("\(line, privacy: .public)") }
        settings.logger = { line in libraryLog.info("\(line, privacy: .public)") }
        Tab.cookiesEnabled = settings.settings.cookies

        #if DEBUG
        if UserDefaults.standard.bool(forKey: "selftest") {
            Self.runSelftest()
            return
        }
        if UserDefaults.standard.bool(forKey: "seedLibrary") {
            seedLibraryForScreenshots()
        }
        #endif

        let first = newTab()
        first.loadHTML(Pages.start(), source: .start)
        if let requested = UserDefaults.standard.string(forKey: "show"),
           let surface = LibrarySheet(rawValue: requested) {
            sheet = surface
        }
        if let deepLink = launchURL() {
            Task { await navigate(deepLink) }
        }
    }

    private func launchURL() -> String? {
        // `xcrun simctl launch … -start fdn://name` lands here as a default.
        let value = UserDefaults.standard.string(forKey: "start")
        return (value?.isEmpty == false) ? value : nil
    }

    @discardableResult
    func newTab(select: Bool = true, startPage: Bool = false) -> Tab {
        let tab = Tab()
        tab.onNewTab = { [weak self] url in
            guard let self else { return }
            self.newTab().load(url)
        }
        tab.onOpenExternally = { url in
            UIApplication.shared.open(url)
        }
        tab.onVisited = { [weak self] name, address in
            self?.library.record(name: name, address: address)
        }
        learnEngine(from: tab.webView)
        tabs.append(tab)
        if select {
            activeID = tab.id
            address = tab.address
        }
        if startPage {
            tab.loadHTML(Pages.start(), source: .start)
        }
        return tab
    }

    /// Asks a web view what it is. WKWebView has no public API for its WebKit
    /// version, so the user agent is read once -- a page cannot change it --
    /// and the build it names is kept for the status bar and the settings
    /// screen. One engine runs the whole shell, so the first tab that answers
    /// is enough; the OS line comes from the system, not from the agent.
    func learnEngine(from webView: WKWebView) {
        guard engineBar.isEmpty else { return }
        webView.evaluateJavaScript("navigator.userAgent") { [weak self] value, _ in
            guard let userAgent = value as? String else { return }
            let bar = Engine.barLine(userAgent: userAgent)
            guard !bar.isEmpty else { return }
            Task { @MainActor in
                guard let self, self.engineBar.isEmpty else { return }
                self.engineBar = bar
                #if DEBUG
                // A headless run reads the line out of the log instead of a
                // screenshot: it has no one to look at the bar. The raw agent
                // is logged too, because the OS it claims is the frozen one.
                libraryLog.info(
                    "[ui] engine \(bar, privacy: .public) on \(Engine.deviceLine(), privacy: .public)"
                )
                libraryLog.info("[ui] agent \(userAgent, privacy: .public)")
                #endif
            }
        }
    }

    func select(_ tab: Tab) {
        activeID = tab.id
        address = tab.address
    }

    func close(_ tab: Tab) {
        guard tabs.count > 1 else { return }
        tabs.removeAll { $0.id == tab.id }
        if activeID == tab.id {
            activeID = tabs.last?.id
            address = activeTab?.address ?? ""
        }
    }

    // MARK: - Navigation

    func submit() {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            openHome()
            return
        }
        Task { await navigate(text) }
    }

    /// Where an empty address goes: the page the settings name, or the start
    /// page when they name none. It is what the desktop's home button does.
    func openHome() {
        guard let tab = activeTab else { return }
        let home = settings.settings.home.trimmingCharacters(in: .whitespacesAndNewlines)
        if home.isEmpty {
            tab.loadHTML(Pages.start(), source: .start)
            address = ""
            return
        }
        Task { await navigate(home) }
    }

    func navigate(_ raw: String) async {
        // A deep link can arrive before the first scene task has made a tab.
        if activeTab == nil { newTab() }
        guard let tab = activeTab else { return }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        if let url = URL(string: text),
           let scheme = url.scheme?.lowercased(),
           ["http", "https", "fdn"].contains(scheme) {
            // A deep link to an unknown registry name should land on the claim
            // page, exactly like typing the name does.
            if scheme == "fdn", let host = url.host?.lowercased(), !host.isEmpty {
                let suffix = url.path + (url.query.map { "?\($0)" } ?? "")
                await openRegistryName(host, suffix: suffix, tab: tab)
                return
            }
            tab.load(url)
            address = url.absoluteString
            return
        }

        let looksLikeHost = text.contains(".") || text.contains(":")
        if !looksLikeHost || text.contains(" ") {
            var components = URLComponents(string: "https://duckduckgo.com/")!
            components.queryItems = [URLQueryItem(name: "q", value: text)]
            if let url = components.url {
                tab.load(url)
                address = url.absoluteString
            }
            return
        }

        var host = text
        var suffix = ""
        if let slash = text.firstIndex(of: "/") {
            host = String(text[..<slash])
            suffix = String(text[slash...])
        }
        host = RegistryClient.normalize(host)
        guard !host.isEmpty else { return }

        isResolving = true
        defer { isResolving = false }

        if host.hasSuffix(".fdn") {
            await openRegistryName(host, suffix: suffix, tab: tab)
            return
        }

        // Ordinary name: registry first, then the public web. A record on a name
        // that also resolves publicly is the Conflict case.
        do {
            if let record = try await RegistryClient.shared.lookup(host),
               !record.target_url.isEmpty {
                let registryURL = URL(string: "fdn://\(host)\(suffix)")!
                let publicURL = URL(string: "https://\(host)\(suffix)")!
                if await HostLookup.resolves(host) {
                    conflict = NameConflict(name: host, registryURL: registryURL, publicURL: publicURL)
                } else {
                    tab.load(registryURL)
                }
                return
            }
        } catch {
            // Registry unreachable: fall through to public DNS rather than block.
        }

        if let url = URL(string: "https://\(host)\(suffix)") {
            tab.load(url)
        }
    }

    private func openRegistryName(_ host: String, suffix: String, tab: Tab) async {
        do {
            if let record = try await RegistryClient.shared.lookup(host),
               !record.target_url.isEmpty,
               let url = URL(string: "fdn://\(host)\(suffix)") {
                tab.load(url)
            } else {
                tab.loadHTML(Pages.claim(domain: host), source: .claim)
                address = host
            }
        } catch {
            tab.loadHTML(
                Pages.error("The registry could not be reached. Check the connection and try again.", host: host),
                source: .error
            )
        }
    }

    func choose(_ conflict: NameConflict, registry: Bool) {
        self.conflict = nil
        activeTab?.load(registry ? conflict.registryURL : conflict.publicURL)
    }

    // MARK: - The pages the browser remembers

    var activeAddress: String { activeTab?.address ?? "" }

    func isBookmarked(_ address: String) -> Bool { library.isBookmarked(address) }

    /// The star on the bar: keep this page, or stop keeping it.
    func toggleBookmark() {
        guard let tab = activeTab, !tab.address.isEmpty else { return }
        library.toggleBookmark(name: tab.title, address: tab.address)
    }

    func open(_ address: String) {
        guard !address.isEmpty else { return }
        if address.hasPrefix("fdn://") || address.hasPrefix("http://") || address.hasPrefix("https://") {
            if let url = URL(string: address) {
                activeTab?.load(url)
                self.address = url.absoluteString
                sheet = nil
                return
            }
        }
        Task { await navigate(address) }
        sheet = nil
    }

    func applySettings(_ next: ShellSettings) {
        settings.update(next)
        Tab.cookiesEnabled = next.cookies
    }

    // MARK: - Headless proof

    #if DEBUG
    /// A simulator has no fingers here, so the three lists are checked by this
    /// instead: the same stores the screens read, in a directory of their own,
    /// with every answer logged. `xcrun simctl launch … -selftest` then has
    /// something to show besides a screenshot.
    static func runSelftest() {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fdn-selftest-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let result = LibraryChecks.run(directory: directory) { line in
            libraryLog.info("\(line, privacy: .public)")
        }
        let verdict = result.passed ? "passed" : "FAILED"
        libraryLog.info(
            "[selftest] \(result.checks) checks, \(result.failures.count) failures: \(verdict, privacy: .public)"
        )
    }

    /// Fills the two lists so a screenshot of each screen has something in it.
    private func seedLibraryForScreenshots() {
        let keep = [
            ("Özkan Pakdil", "fdn://ozkanpakdil.fdn"),
            ("Example Domain", "fdn://hello.fdn"),
        ]
        for (name, address) in keep where !library.isBookmarked(address) {
            library.toggleBookmark(name: name, address: address)
        }
        for (name, address) in keep.reversed() {
            library.record(name: name, address: address)
        }
    }
    #endif

    // MARK: - Chrome actions

    func goBack() { activeTab?.webView.goBack(); activeTab?.refreshFlags() }
    func goForward() { activeTab?.webView.goForward(); activeTab?.refreshFlags() }
    func reload() { activeTab?.webView.reload() }
    func stop() { activeTab?.webView.stopLoading() }
}
