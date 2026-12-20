// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation

/// The checks the two lists and the settings file have to pass, in one place so
/// the simulator run (`-selftest`) and the command-line runner
/// (`mobile/ios/tools/library-store`) prove the same things.
enum LibraryChecks {
    struct Result {
        var checks = 0
        var failures: [String] = []

        var passed: Bool { failures.isEmpty }
    }

    /// Runs every check in `directory`, which must be empty, and reports each
    /// answer through `report`. The caller owns the directory.
    static func run(directory: URL, report: (String) -> Void) -> Result {
        var result = Result()

        func check(_ name: String, _ condition: Bool, _ detail: String = "") {
            result.checks += 1
            let suffix = detail.isEmpty ? "" : " (\(detail))"
            if condition {
                report("[checks] \(result.checks) ok: \(name)\(suffix)")
            } else {
                result.failures.append(name)
                report("[checks] \(result.checks) FAILED: \(name)\(suffix)")
            }
        }

        let library = Library(directory: directory)
        let settings = SettingsStore(directory: directory)

        let example = "https://example.com/"
        check("a page is kept", library.toggleBookmark(name: "Example Domain", address: example))
        check("the star stays lit", library.isBookmarked(example))
        check("the same page is dropped again", library.toggleBookmark(name: "Example Domain", address: example) == false)
        check("and the star goes out", library.isBookmarked(example) == false)
        check("an address with no host is not kept", library.toggleBookmark(name: "", address: "   ") == false)

        library.toggleBookmark(name: "Example Domain", address: example)
        library.toggleBookmark(name: "Registry", address: "fdn://ozkanpakdil.fdn")
        check(
            "two pages are kept, the newest first",
            library.bookmarks.count == 2 && library.bookmarks.first?.address == "fdn://ozkanpakdil.fdn"
        )
        check("case does not hide a bookmark", library.isBookmarked("FDN://OzkanPakdil.fdn"))
        check("one page is dropped by address", library.removeBookmark(address: example))
        check("the other one stays", library.bookmarks.map(\.address) == ["fdn://ozkanpakdil.fdn"])

        library.record(name: "Registry", address: "fdn://ozkanpakdil.fdn")
        library.record(name: "Registry again", address: "FDN://ozkanpakdil.fdn")
        check("a repeat visit is one entry", library.history.count == 1)
        check("the repeat visit wins", library.history.first?.name == "Registry again")
        library.record(name: "Example Domain", address: example)
        check("a new page comes first", library.history.first?.address == example && library.history.count == 2)

        for index in 0..<(Library.historyLimit + 25) {
            library.record(name: "page \(index)", address: "https://example.com/\(index)")
        }
        check(
            "the history stops at its limit",
            library.history.count == Library.historyLimit,
            "\(library.history.count) entries"
        )
        check("the newest page is still first", library.history.first?.address == "https://example.com/\(Library.historyLimit + 24)")

        library.clearHistory()
        check("the history can be cleared", library.history.isEmpty)

        settings.update(ShellSettings(home: " fdn://ozkanpakdil.fdn ", cookies: false, theme: "dark"))
        check(
            "the settings are saved and trimmed",
            settings.settings.home == "fdn://ozkanpakdil.fdn"
                && settings.settings.cookies == false
                && settings.settings.theme == "dark"
        )
        settings.update(ShellSettings(home: "", cookies: true, theme: "purple"))
        check("an unknown theme falls back to the system", settings.settings.theme == "system")

        let reopenedLibrary = Library(directory: directory)
        let reopenedSettings = SettingsStore(directory: directory)
        check(
            "the bookmarks survive a restart",
            reopenedLibrary.bookmarks.map(\.address) == ["fdn://ozkanpakdil.fdn"]
        )
        check(
            "the settings survive a restart",
            reopenedSettings.settings.theme == "system" && reopenedSettings.settings.cookies
        )

        // The engine line: WKWebView names its WebKit build in the user agent
        // and nowhere else, so that is what the shell prints, and a client that
        // names no engine gets no line rather than a guessed one. The agent
        // below is the one this shell got on an iOS 26.1 simulator: its OS
        // version is the frozen one, which is why the device is asked instead.
        let iphone =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) FreeDomainBrowser/0.1 iOS"
        let mac =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"
        check(
            "the engine line names the WebKit build",
            Engine.barLine(userAgent: iphone) == "WebKit 605.1.15",
            Engine.barLine(userAgent: iphone)
        )
        check("the iOS version is read from the user agent", Engine.agentSystem(userAgent: iphone) == "iOS 18.7")
        check(
            "a Mac names the build and no iOS version",
            Engine.barLine(userAgent: mac) == "WebKit 605.1.15" && Engine.agentSystem(userAgent: mac) == nil
        )
        check("a version with no dot still counts", Engine.version(userAgent: "AppleWebKit/605 (KHTML, like Gecko)") == "605")
        check(
            "a client that names no engine gets no line",
            Engine.barLine(userAgent: "curl/8.0.1").isEmpty && Engine.version(userAgent: "") == nil
        )
        let device = Engine.deviceLine()
        check(
            "the system line comes from the device",
            device.contains(".") && (device.hasPrefix("iOS ") || device.hasPrefix("macOS ") || device.first?.isNumber == true),
            device
        )

        // A file the browser cannot read is kept aside, not overwritten: the
        // person's lists are worth more than a clean start.
        let broken = directory.appendingPathComponent("library.json")
        try? Data("not json".utf8).write(to: broken)
        let afterDamage = Library(directory: directory)
        let aside = broken.appendingPathExtension("unreadable")
        check(
            "an unreadable file is kept aside",
            afterDamage.bookmarks.isEmpty && FileManager.default.fileExists(atPath: aside.path)
        )

        return result
    }
}
