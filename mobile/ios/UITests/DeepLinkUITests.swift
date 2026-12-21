// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import XCTest

/// Proves that a `fdn://` link handed to the system reaches the app.
///
/// `xcrun simctl openurl` stops at the system's "Open in ...?" alert, which is
/// SpringBoard's, not the app's: nothing starts until someone taps Open. This
/// test is that someone. `scripts/check-ios-deeplink.sh` starts the test, waits
/// for the marker below, fires `simctl openurl`, and checks afterwards that the
/// app logged the URL it was handed.
final class DeepLinkUITests: XCTestCase {
    func testASystemLinkReachesTheApp() throws {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

        // The host script fires the link once this line is in its log: the
        // alert has to arrive while this loop is watching for it.
        print("FDB_READY")
        fflush(stdout)

        var tapped = false
        let deadline = Date().addingTimeInterval(90)
        while Date() < deadline {
            let open = springboard.buttons["Open"]
            if open.waitForExistence(timeout: 5), open.isHittable {
                open.tap()
                tapped = true
                break
            }
            // Some builds put the button in the alert's own hierarchy.
            let alertOpen = springboard.alerts.buttons["Open"]
            if alertOpen.exists, alertOpen.isHittable {
                alertOpen.tap()
                tapped = true
                break
            }
        }
        XCTAssertTrue(tapped, "the system never offered to open the link")

        // LaunchServices starts the app for the tapped link; no launch() here,
        // because that would start a second instance without the URL.
        let app = XCUIApplication()
        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 60),
            "the app never came to the front after the system was told to open the link"
        )

        // Whatever the registry answered, the page the app is on names the link
        // it was handed: the registry's target, the claim page, or the error
        // page all carry the name.
        let named = app.descendants(matching: .any)
            .matching(NSPredicate(format: "value CONTAINS[c] 'ozkanpakdil' OR label CONTAINS[c] 'ozkanpakdil'"))
            .firstMatch
        XCTAssertTrue(named.waitForExistence(timeout: 60), "the app never showed the name the link carried")
    }
}
