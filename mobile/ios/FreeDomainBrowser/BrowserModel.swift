// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation
import UIKit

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

    var activeTab: Tab? {
        tabs.first { $0.id == activeID }
    }

    // MARK: - Lifecycle

    func start() {
        guard tabs.isEmpty else { return }
        let first = newTab()
        first.loadHTML(Pages.start(), source: .start)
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
        guard !text.isEmpty else { return }
        Task { await navigate(text) }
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

    // MARK: - Chrome actions

    func goBack() { activeTab?.webView.goBack(); activeTab?.refreshFlags() }
    func goForward() { activeTab?.webView.goForward(); activeTab?.refreshFlags() }
    func reload() { activeTab?.webView.reload() }
    func stop() { activeTab?.webView.stopLoading() }
}
