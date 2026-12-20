// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import SwiftUI
import os

@main
struct FreeDomainBrowserApp: App {
    var body: some Scene {
        WindowGroup {
            BrowserScreen(model: BrowserModel.shared)
                // `fdn://name` links from other apps arrive here; the browser
                // resolves them like a typed name.
                .onOpenURL { url in
                    Logger(subsystem: "org.free-domain.browser.ios", category: "navigation")
                        .log("opened \(url.absoluteString, privacy: .public)")
                    guard url.scheme?.lowercased() == "fdn" else { return }
                    Task { await BrowserModel.shared.navigate(url.absoluteString) }
                }
        }
    }
}
