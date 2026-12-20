// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import Foundation

/// The engine line of the shell.
///
/// WKWebView exposes no public API for the version of WebKit it runs: the
/// user agent is the only place that names it, and what it names is the WebKit
/// build ("AppleWebKit/605.1.15"), not a Safari product version. That build is
/// what the shell prints, and it says so rather than guessing a Safari number.
///
/// The OS version in the same user agent is not printed as the truth. Apple
/// freezes it: this shell, built for iOS 17 and run on an iOS 26.1 simulator,
/// gets "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) ..." from
/// WebKit. The shell takes the OS from the system instead, which always knows.
///
/// Android is the other way round: `WebView.getCurrentWebViewPackage()` names
/// the package and its version, so that shell prints the WebView version it
/// really runs.
enum Engine {
    /// The WebKit build the user agent names, e.g. "605.1.15".
    static func version(userAgent: String) -> String? {
        guard let marker = userAgent.range(of: "AppleWebKit/") else { return nil }
        let digits = userAgent[marker.upperBound...].prefix { $0.isNumber || $0 == "." }
        guard digits.contains(where: \.isNumber) else { return nil }
        return String(digits)
    }

    /// The line a bar has room for: "WebKit 605.1.15", or empty when the user
    /// agent names no engine.
    static func barLine(userAgent: String) -> String {
        guard let version = version(userAgent: userAgent) else { return "" }
        return "WebKit \(version)"
    }

    /// The OS version the user agent claims, e.g. "iOS 18.7". Kept apart from
    /// the device's own version because Apple freezes this one; a check pins
    /// the difference so a release does not quietly start trusting it.
    static func agentSystem(userAgent: String) -> String? {
        guard let marker = userAgent.range(of: "OS ") else { return nil }
        let rest = userAgent[marker.upperBound...]
        guard let like = rest.range(of: " like Mac OS X") else { return nil }
        let digits = rest[..<like.lowerBound].prefix { $0.isNumber || $0 == "_" }
        guard digits.contains(where: \.isNumber) else { return nil }
        return "iOS " + digits.replacingOccurrences(of: "_", with: ".")
    }

    /// The system the shell itself runs on, from the system: "iOS 26.1".
    static func deviceLine() -> String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let number = version.patchVersion > 0
            ? "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
            : "\(version.majorVersion).\(version.minorVersion)"
        #if os(iOS)
        return "iOS \(number)"
        #elseif os(macOS)
        return "macOS \(number)"
        #else
        return number
        #endif
    }
}
