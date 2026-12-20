// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation

/// One record from the Free Domain Name registry.
struct RegistryRecord: Decodable, Sendable {
    let domain: String
    let target_url: String
    let owner_github: String?
    let ttl: Int?
}

enum RegistryError: Error, LocalizedError {
    case notRegistered
    case unavailable
    case invalidTarget

    var errorDescription: String? {
        switch self {
        case .notRegistered: return "This name is not in the registry."
        case .unavailable: return "The registry could not be read."
        case .invalidTarget: return "The registry record points somewhere unusable."
        }
    }
}

/// What the registry's answer means, with the transport taken out of it. The
/// core answers the same way and `verification/fixtures/registry-contract.txt`
/// holds both clients to it.
enum RegistryOutcome: String {
    case record = "record"
    case notRegistered = "not-registered"
    case unreachable = "unreachable"
}

/// Reads registry records from the raw GitHub CDN and caches them.
///
/// The shard path is the domain with the dots removed, padded to four
/// characters with `_` and split one character per directory:
/// `example.com` → `e/x/a/m/example.com.json`, `a.co` → `a/c/o/_/a.co.json`.
final class RegistryClient: @unchecked Sendable {
    static let shared = RegistryClient()

    private let baseURL = URL(string: "https://raw.githubusercontent.com/free-domain-name/registry/main")!
    private let negativeTTL: TimeInterval = 300
    private let lock = NSLock()
    private var cache: [String: (record: RegistryRecord?, expires: Date)] = [:]

    static func normalize(_ domain: String) -> String {
        domain
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    /// Only a plain 200 carries a record. A redirect or a partial answer is a
    /// broken registry, not a record, and the core reads it that way too.
    static func outcome(forStatus status: Int) -> RegistryOutcome {
        switch status {
        case 200: return .record
        case 404: return .notRegistered
        default: return .unreachable
        }
    }

    static func shardPath(for domain: String) -> String {
        var key = domain.replacingOccurrences(of: ".", with: "")
        while key.count < 4 { key.append("_") }
        let directories = key.prefix(4).map(String.init)
        return directories.joined(separator: "/") + "/" + domain + ".json"
    }

    /// Returns the record, or `nil` when the name is absent from the registry.
    /// Throws when the registry itself could not be read, so callers can tell
    /// "not registered" apart from "network trouble".
    func lookup(_ rawDomain: String) async throws -> RegistryRecord? {
        let domain = Self.normalize(rawDomain)
        guard !domain.isEmpty, !domain.contains("/") else { throw RegistryError.notRegistered }

        if let cached = cachedRecord(for: domain) {
            if let record = cached { return record }
            if cached == nil { /* negative entry still fresh */ return nil }
        }

        let url = baseURL.appendingPathComponent(Self.shardPath(for: domain))
        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw RegistryError.unavailable
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch Self.outcome(forStatus: status) {
        case .notRegistered:
            store(domain, record: nil, ttl: negativeTTL)
            return nil
        case .unreachable:
            throw RegistryError.unavailable
        case .record:
            break
        }

        let record: RegistryRecord
        do {
            record = try JSONDecoder().decode(RegistryRecord.self, from: data)
        } catch {
            throw RegistryError.unavailable
        }

        store(domain, record: record, ttl: TimeInterval(record.ttl ?? 3600))
        return record
    }

    /// Cached-only answer, used by the scheme handler to avoid a second fetch
    /// when the address bar just resolved the same name.
    func cachedOnly(_ rawDomain: String) -> RegistryRecord? {
        cachedRecord(for: Self.normalize(rawDomain)) ?? nil
    }

    private func cachedRecord(for domain: String) -> RegistryRecord?? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = cache[domain], entry.expires > Date() else { return .none }
        return .some(entry.record)
    }

    private func store(_ domain: String, record: RegistryRecord?, ttl: TimeInterval) {
        lock.lock()
        cache[domain] = (record, Date().addingTimeInterval(ttl))
        lock.unlock()
    }
}
