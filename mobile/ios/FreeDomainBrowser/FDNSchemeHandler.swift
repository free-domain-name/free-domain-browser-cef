// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation
import Network
import WebKit

/// Serves `fdn://<name>/<path>` by looking the name up in the registry and
/// fetching the record's `target_url` with the registry name as `Host` when the
/// target is an IP literal.
///
/// This is the iOS counterpart of the Tauri build's `fdn://` handler and of the
/// CEF build's loopback `*.fdn.localhost` proxy: the URL is rewritten before any
/// DNS lookup happens, so no system resolver change is needed.
final class FDNSchemeHandler: NSObject, WKURLSchemeHandler {
    static let shared = FDNSchemeHandler()

    private let lock = NSLock()
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let host = url.host?.lowercased(),
              !host.isEmpty
        else {
            Self.deliver(urlSchemeTask, html: Pages.error("This address has no host name."))
            return
        }

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                guard let record = try await RegistryClient.shared.lookup(host) else {
                    throw RegistryError.notRegistered
                }
                let (data, response) = try await Self.fetch(record: record, requestURL: url)
                await MainActor.run {
                    Self.deliver(urlSchemeTask, body: data, upstream: response)
                }
            } catch {
                let message = (error as? LocalizedError)?.errorDescription
                    ?? "This registry name could not be loaded."
                await MainActor.run {
                    Self.deliver(urlSchemeTask, html: Pages.error(message, host: host))
                }
            }
            self.remove(urlSchemeTask)
        }

        lock.lock()
        tasks[ObjectIdentifier(urlSchemeTask)] = task
        lock.unlock()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        lock.lock()
        let task = tasks.removeValue(forKey: ObjectIdentifier(urlSchemeTask))
        lock.unlock()
        task?.cancel()
    }

    private func remove(_ urlSchemeTask: WKURLSchemeTask) {
        lock.lock()
        tasks.removeValue(forKey: ObjectIdentifier(urlSchemeTask))
        lock.unlock()
    }

    // MARK: - Fetching

    /// Public within the module so the macOS probe can exercise it against a
    /// local echo server without a registry record.
    static func fetch(record: RegistryRecord, requestURL: URL) async throws -> (Data, URLResponse) {
        guard var components = URLComponents(string: record.target_url),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let targetHost = components.host,
              !targetHost.isEmpty
        else {
            throw RegistryError.invalidTarget
        }

        components.path = joinPath(components.path, requestURL.path)
        components.query = requestURL.query
        guard let target = components.url else { throw RegistryError.invalidTarget }

        var request = URLRequest(url: target, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("FreeDomainBrowser/0.1 iOS", forHTTPHeaderField: "User-Agent")
        if isIPLiteral(targetHost) {
            // One address can virtual-host many free names.
            request.setValue(requestURL.host, forHTTPHeaderField: "Host")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, response)
    }

    private static func joinPath(_ base: String, _ path: String) -> String {
        let root = base == "/" ? "" : base
        if path.isEmpty || path == "/" { return root.isEmpty ? "/" : root }
        return root + path
    }

    private static func isIPLiteral(_ host: String) -> Bool {
        if IPv4Address(host) != nil { return true }
        let plain = host.hasPrefix("[") && host.hasSuffix("]")
            ? String(host.dropFirst().dropLast())
            : host
        return IPv6Address(plain) != nil
    }

    // MARK: - Delivering

    private static func deliver(_ task: WKURLSchemeTask, html: String) {
        deliver(task, body: Data(html.utf8), upstream: nil)
    }

    private static func deliver(_ task: WKURLSchemeTask, body data: Data, upstream: URLResponse?) {
        guard let url = task.request.url else { return }
        let mime = (upstream as? HTTPURLResponse)?.mimeType ?? "text/html"
        let encoding = upstream.map { Self.charset(from: $0) } ?? "utf-8"
        let response = URLResponse(
            url: url,
            mimeType: mime,
            expectedContentLength: data.count,
            textEncodingName: encoding
        )
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private static func charset(from response: URLResponse) -> String {
        guard let http = response as? HTTPURLResponse,
              let contentType = http.value(forHTTPHeaderField: "Content-Type"),
              let range = contentType.range(of: "charset=", options: .caseInsensitive)
        else { return "utf-8" }
        let value = contentType[range.upperBound...]
            .split(separator: ";")
            .first?
            .trimmingCharacters(in: .whitespaces) ?? ""
        return value.isEmpty ? "utf-8" : value
    }
}
