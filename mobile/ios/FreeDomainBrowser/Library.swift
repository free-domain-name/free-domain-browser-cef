// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Combine
import Foundation

/// A page the person using the browser asked to keep. The address is the one
/// the tab was showing, so a registry name keeps its `fdn://` form and opens
/// through the resolver again.
struct Bookmark: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var address: String
    var addedAt: Date

    init(id: UUID = UUID(), name: String, address: String, addedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.address = address
        self.addedAt = addedAt
    }
}

/// One page the browser has been to. The list is newest first.
struct HistoryEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var address: String
    var visitedAt: Date

    init(id: UUID = UUID(), name: String, address: String, visitedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.address = address
        self.visitedAt = visitedAt
    }
}

/// What the two lists are saved as. One file, so a half-written save cannot
/// leave bookmarks and history disagreeing about which write won.
private struct LibraryFile: Codable {
    var bookmarks: [Bookmark]
    var history: [HistoryEntry]
}

/// The two lists the browser keeps for the person using it: the pages they
/// asked to keep and the pages they have been to. Both live in a JSON file
/// under Application Support, the way the desktop build keeps its settings,
/// and both are read and written through this one object so a headless run can
/// check them without a keyboard.
final class Library: ObservableObject {
    static let shared = Library()

    /// A history longer than this stops being a convenience. The oldest entry
    /// falls off the end.
    static let historyLimit = 500

    @Published private(set) var bookmarks: [Bookmark] = []
    @Published private(set) var history: [HistoryEntry] = []

    private let file: URL
    private let queue = DispatchQueue(label: "org.free-domain.browser.ios.library")

    /// Where the app logs its answers. The app points this at `os.Logger`; the
    /// command-line runner leaves it empty and reads the values instead.
    var logger: ((String) -> Void)?

    init(directory: URL? = nil) {
        let base = directory ?? Library.applicationSupport()
        file = base.appendingPathComponent("library.json")
        load()
    }

    static func applicationSupport() -> URL {
        let manager = FileManager.default
        let root = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let directory = root.appendingPathComponent("FreeDomainBrowser", isDirectory: true)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // MARK: - Bookmarks

    func bookmark(for address: String) -> Bookmark? {
        let key = Library.key(address)
        guard !key.isEmpty else { return nil }
        return bookmarks.first { Library.key($0.address) == key }
    }

    func isBookmarked(_ address: String) -> Bool {
        bookmark(for: address) != nil
    }

    /// Keeps the page, or drops it if it was already kept: the star on the bar
    /// is one button and it has to answer the question it asks.
    @discardableResult
    func toggleBookmark(name: String, address: String) -> Bool {
        let key = Library.key(address)
        guard !key.isEmpty else { return false }
        if let existing = bookmarks.first(where: { Library.key($0.address) == key }) {
            bookmarks.removeAll { $0.id == existing.id }
            save()
            logger?("[library] dropped the bookmark for \(existing.address)")
            return false
        }
        let title = Library.title(name, fallback: address)
        bookmarks.insert(Bookmark(name: title, address: address), at: 0)
        save()
        logger?("[library] bookmarked \(address) as \(title)")
        return true
    }

    @discardableResult
    func removeBookmark(address: String) -> Bool {
        let key = Library.key(address)
        let before = bookmarks.count
        bookmarks.removeAll { Library.key($0.address) == key }
        guard bookmarks.count != before else { return false }
        save()
        logger?("[library] dropped the bookmark for \(address)")
        return true
    }

    // MARK: - History

    /// Records a visit. The newest entry wins: visiting the same page twice in
    /// a row moves it to the front and stamps it again instead of growing the
    /// list with a second copy.
    func record(name: String, address: String) {
        let key = Library.key(address)
        guard !key.isEmpty else { return }
        let title = Library.title(name, fallback: address)
        history.removeAll { Library.key($0.address) == key }
        history.insert(HistoryEntry(name: title, address: address), at: 0)
        if history.count > Library.historyLimit {
            history.removeLast(history.count - Library.historyLimit)
        }
        save()
        logger?("[library] recorded \(address) as \(title), \(history.count) in the list")
    }

    func clearHistory() {
        let count = history.count
        history.removeAll()
        save()
        logger?("[library] cleared \(count) history entries")
    }

    @discardableResult
    func removeHistory(_ entry: HistoryEntry) -> Bool {
        let before = history.count
        history.removeAll { $0.id == entry.id }
        guard history.count != before else { return false }
        save()
        logger?("[library] removed \(entry.address) from the history")
        return true
    }

    // MARK: - Storage

    private func load() {
        guard let data = try? Data(contentsOf: file) else { return }
        guard let decoded = try? JSONDecoder.library.decode(LibraryFile.self, from: data) else {
            // A file the browser cannot read is not a reason to refuse to start;
            // it is a reason to keep the old one aside instead of overwriting it.
            let aside = file.appendingPathExtension("unreadable")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: file, to: aside)
            logger?("[library] could not read \(file.lastPathComponent), kept it as \(aside.lastPathComponent)")
            return
        }
        bookmarks = decoded.bookmarks
        history = decoded.history
        if history.count > Library.historyLimit {
            history.removeLast(history.count - Library.historyLimit)
        }
    }

    private func save() {
        let payload = LibraryFile(bookmarks: bookmarks, history: history)
        guard let data = try? JSONEncoder.library.encode(payload) else { return }
        queue.sync {
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: file, options: .atomic)
        }
    }

    /// Addresses are compared without their surrounding space and without the
    /// case of the scheme and host, because `FDN://Name` and `fdn://name` are
    /// the same page to everyone except a string comparison.
    static func key(_ address: String) -> String {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed), let scheme = parts.scheme else {
            return trimmed.lowercased()
        }
        var lowered = parts
        lowered.scheme = scheme.lowercased()
        lowered.host = parts.host?.lowercased()
        return lowered.string ?? trimmed.lowercased()
    }

    static func title(_ name: String, fallback address: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return address
    }
}

extension JSONEncoder {
    static var library: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

extension JSONDecoder {
    static var library: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// The settings this shell has, named the way the desktop build names them.
/// A field that only means something there -- the density, the custom CSS, the
/// Do Not Track header -- is not here, and the README says why.
struct ShellSettings: Codable, Equatable {
    /// The page an empty address goes to. Empty means the start page, the same
    /// rule the desktop uses for its home button.
    var home = ""
    /// Off means new tabs browse with a data store that forgets.
    var cookies = true
    /// `system`, `light` or `dark`.
    var theme = "system"

    static let themes = ["system", "light", "dark"]

    /// The interface offers three themes and nothing else. A file edited by
    /// hand falls back to the default instead of painting the app invisible.
    func sanitized() -> ShellSettings {
        var copy = self
        if !ShellSettings.themes.contains(copy.theme) { copy.theme = "system" }
        copy.home = copy.home.trimmingCharacters(in: .whitespacesAndNewlines)
        if copy.home.count > 2048 { copy.home = String(copy.home.prefix(2048)) }
        return copy
    }
}

/// Saves the one settings file and hands back what is in it.
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published private(set) var settings = ShellSettings()
    private let file: URL
    var logger: ((String) -> Void)?

    init(directory: URL? = nil) {
        let base = directory ?? Library.applicationSupport()
        file = base.appendingPathComponent("settings.json")
        load()
    }

    func update(_ next: ShellSettings) {
        settings = next.sanitized()
        save()
        logger?("[settings] saved home=\"\(settings.home)\" cookies=\(settings.cookies) theme=\(settings.theme)")
    }

    private func load() {
        guard let data = try? Data(contentsOf: file),
              let decoded = try? JSONDecoder.library.decode(ShellSettings.self, from: data) else { return }
        settings = decoded.sanitized()
    }

    private func save() {
        guard let data = try? JSONEncoder.library.encode(settings) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
