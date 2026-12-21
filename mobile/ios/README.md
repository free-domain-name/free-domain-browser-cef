# Free Domain Browser — iOS shell

A small SwiftUI app that opens registry names on an iPhone or iPad. This is the
iOS counterpart of the desktop CEF browser in the repository root, not a port of
it: CEF does not build for Android or iOS (chromiumembedded/cef#1991), so the
phone shell uses the WebView the platform allows and keeps the same registry
contract.

## What it does

- One `WKWebView` per tab, in a tab strip with a title per tab. Pages are
  top-level navigations, so `X-Frame-Options` and `frame-ancestors` do not
  apply, and no page can paint over the chrome.
- A `fdn://<name>` scheme handler resolves the name in
  `free-domain-name/registry`, fetches the `target_url` over HTTP(S) and returns
  the bytes to WebKit. The page keeps the `fdn://` URL in the address bar.
- Typing a name that is not in the registry offers the claim page: the shard
  path and a prefilled "new file" link for the registry repository.
- A name that exists both in the registry and in public DNS asks once, in a
  sheet, which one to open. Everything else goes registry first, public DNS
  second, and the status bar says which one answered.
- Deep link for testing: `xcrun simctl launch <device> org.free-domain.browser.ios
  -start fdn://ozkanpakdil.fdn`.
- A star under the page keeps it. The bookmarks screen opens a kept page again
  and still stores it as `fdn://name`, so it is resolved through the registry
  rather than pinned to the target it pointed at when it was saved.
- A history list of every page the browser fetched, newest first. Opening the
  same page twice moves it to the top instead of adding a copy, the list stops
  at 500 entries, one entry can be swiped away and the whole list cleared. The
  start page and the claim page stay out of it.
- A settings screen with the three switches that mean something on
  `WKWebView`: the shell's theme, whether a new tab keeps cookies, and the page
  an empty address bar goes to. Both lists and the settings live in JSON files
  under Application Support.
- The engine the shell runs on, named where it can be named honestly. The bar
  under the page carries the WebKit build the page's user agent reports
  (`WebKit 605.1.15`), and the settings screen prints that build and the system
  version. The OS version in the same user agent is not used: Apple freezes it,
  so this shell on an iOS 26.1 simulator gets `iPhone OS 18_7` from WebKit; the
  system line comes from `ProcessInfo` instead. Android names the WebView
  package, which is why that shell shows a version there.

## Layout

| File | Purpose |
| --- | --- |
| `project.yml` | XcodeGen spec; the project file is generated from it |
| `FreeDomainBrowser/App.swift` | `@main` entry point |
| `FreeDomainBrowser/BrowserModel.swift` | tabs, navigation, registry-first lookup, conflict sheet |
| `FreeDomainBrowser/Tab.swift` | one tab, its `WKWebView`, KVO into `@Published` state |
| `FreeDomainBrowser/Views.swift` | tab strip, toolbar, status bar, `UIViewRepresentable` |
| `FreeDomainBrowser/RegistryClient.swift` | shard path, fetch, TTL cache, negative cache |
| `FreeDomainBrowser/FDNSchemeHandler.swift` | `WKURLSchemeHandler`, target fetch, `Host:` rewrite |
| `FreeDomainBrowser/Pages.swift` | start, claim and error pages |
| `FreeDomainBrowser/HostLookup.swift` | public-DNS probe used only to decide the conflict sheet |
| `FreeDomainBrowser/Library.swift` | bookmarks, history and settings: two JSON files, one store each |
| `FreeDomainBrowser/Engine.swift` | the engine line: the WebKit build from the user agent, the system from the device |
| `FreeDomainBrowser/LibraryChecks.swift` | the checks both the simulator run and `swiftc` run |
| `FreeDomainBrowser/Views.swift` | also the bar under the page and the three screens |
| `tools/library-store/main.swift` | the command-line runner for those checks |
| `../../scripts/check-ios-library.sh` | builds and runs them, no simulator needed |
| `UITests/DeepLinkUITests.swift` | taps the system's "Open in ...?" prompt for a `fdn://` link |
| `../../scripts/check-ios-deeplink.sh` | runs that test, fires the link and reads the app's log |

The registry layout matches `fdn-core`: four path segments, dots removed, one
character per segment, padded with `_` when the name is short. `hello.fdn`
becomes `h/e/l/l/hello.fdn.json`, fetched from

```
https://raw.githubusercontent.com/free-domain-name/registry/main/<shard>
```

The record is `{"domain", "target_url", "owner_github", "ttl"}`. A hit is cached
for `ttl` seconds (default one hour); a miss is cached for five minutes.

### The scheme handler

`fdn://name/path?query` is fetched from `target_url`, with the path and query of
the request appended to the path of the target. When the target host is an IP
literal the request carries `Host: <registry name>` so a shared server can tell
the names apart; for named targets the `Host` header stays the target's own, as
TLS and virtual hosting expect.

`NSAllowsArbitraryLoads` is set in `Info.plist` because registry targets are
often plain `http://`. That is a deliberate choice for a browser, not an
oversight.

## Build

The project file is committed, so Xcode can open `FreeDomainBrowser.xcodeproj`
directly. To regenerate it after editing `project.yml`:

```sh
brew install xcodegen   # or download the release binary
cd mobile/ios
xcodegen generate
```

Then in Xcode pick an iOS Simulator and run, or from the command line:

```sh
xcodebuild -project FreeDomainBrowser.xcodeproj -scheme FreeDomainBrowser \
  -sdk iphonesimulator -destination 'platform=iOS Simulator,name=iPhone 17' build
```

Deployment target is iOS 17.0. Bundle identifier `org.free-domain.browser.ios`.
The app is not signed for devices yet; `CODE_SIGNING_ALLOWED=NO` builds and runs
in the simulator.

## Verified

Built with `xcodebuild` and run in the iOS 26.1 simulator (iPhone 17,
`DB55FA07-F768-4A2F-8B9C-AA085AD0F3C1`):

```sh
xcodebuild -project FreeDomainBrowser.xcodeproj -scheme FreeDomainBrowser \
  -configuration Debug -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath /tmp/fdn-ios-dd CODE_SIGNING_ALLOWED=NO build   # BUILD SUCCEEDED

xcrun simctl install booted \
  /tmp/fdn-ios-dd/Build/Products/Debug-iphonesimulator/FreeDomainBrowser.app
xcrun simctl launch booted org.free-domain.browser.ios -start fdn://ozkanpakdil.fdn
```

Debug builds log the rendered page from `Tab.logRenderedText()` (title plus the
first 160 characters of `document.body.innerText`), so a headless run can be
checked without a screenshot:

```sh
xcrun simctl spawn booted log show --last 1m --info \
  --predicate 'subsystem == "org.free-domain.browser.ios"'
```

Three journeys, from that log:

| Launch argument | Rendered |
| --- | --- |
| `fdn://ozkanpakdil.fdn` | `Özkan Pakdil Software Engineer || Özkan Pakdil Software Engineer About Archive … Welcome to Özkan Pakdil's Blog` |
| `fdn://hello.fdn` | `Example Domain || This domain is for use in documentation examples …` |
| `fdn://no-such-name-42.fdn` | `no-such-name-42.fdn || AVAILABLE no-such-name-42.fdn is not registered anywhere. To claim it, add one JSON file to the registry.` |

![A registry name in the iOS shell](../../docs/assets/ios-registry-name.png)
![The claim page for an unknown name](../../docs/assets/ios-claim-page.png)

### The three screens

A headless simulator has no fingers, so the two lists and the settings are
driven by launch arguments and checked by what the app says it drew. The checks
themselves are the same ones `swiftc` runs on a build machine:

```sh
./scripts/check-ios-library.sh        # ios library: 26 checks passed

xcrun simctl launch booted org.free-domain.browser.ios -selftest YES
xcrun simctl spawn booted log show --last 1m --info \
  --predicate 'subsystem == "org.free-domain.browser.ios" AND category == "library"'
# [checks] 1 ok: a page is kept  … [checks] 26 ok: an unreadable file is kept aside
# [selftest] 26 checks, 0 failures: passed
```

The engine rows are in that last line for the same reason as the rest: a
headless run reads the log, not the screen. The build it reports comes from a
page, so the line appears once a page has loaded:

```sh
xcrun simctl spawn booted log show --last 1m --info \
  --predicate 'subsystem == "org.free-domain.browser.ios" AND category == "library"'
# [ui] engine WebKit 605.1.15 on iOS 26.1
# [ui] agent Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 …
```

Those two lines together are the reason for the split: the simulator runs iOS
26.1 and WebKit's user agent still says `18_7`. The raw agent is logged beside
the line so the next person can see that for themselves instead of taking the
paragraph's word for it.

`-selftest` runs those checks in a temporary directory inside the app sandbox,
which is the part the command-line runner cannot prove: the app can create the
directory, write both files and read them back. A boolean launch argument needs
its value spelled out, which is why it is `-selftest YES` and not `-selftest`.

Each screen then opens on its own, with `-seedLibrary YES` filling the two lists
first, and logs what it is showing:

```sh
xcrun simctl launch booted org.free-domain.browser.ios -seedLibrary YES -show bookmarks
# [library] bookmarked fdn://ozkanpakdil.fdn as Özkan Pakdil
# [library] bookmarked fdn://hello.fdn as Example Domain
# [ui] bookmarks 2 rows: fdn://hello.fdn | fdn://ozkanpakdil.fdn

xcrun simctl launch booted org.free-domain.browser.ios -show history
# [ui] history 2 rows: fdn://ozkanpakdil.fdn | fdn://hello.fdn

xcrun simctl launch booted org.free-domain.browser.ios -show settings
# [ui] settings 5 rows: engine WebKit 605.1.15 | system iOS 26.1 | theme system | cookies true | home start page

xcrun simctl launch booted org.free-domain.browser.ios -start fdn://hello.fdn
# [library] recorded fdn://hello.fdn as Example Domain, 2 in the list
```

That last line is the history recording a page that was really fetched, not a
seeded row: the list is fed from `Tab.navigationFinished`, so only a page WebKit
drew gets in. The files themselves are in the app's container, which is where
`settings.json` will appear the first time Save is pressed:

```sh
xcrun simctl get_app_container booted org.free-domain.browser.ios data
# …/Data/Application/<id>/Library/Application Support/FreeDomainBrowser/library.json
```

Two things that belong to the browser rather than to a page stay out of both
lists, which a launch shows: `-start fdn://no-such-name-42.fdn` renders the
claim page and logs no `[library] recorded` line, and the start page is
`about:blank` behind the same silence.

![The bookmarks screen](../../docs/assets/ios-bookmarks.png)
![The history screen](../../docs/assets/ios-history.png)
![The settings screen](../../docs/assets/ios-settings.png)

### A link from outside

The app declares the `fdn` scheme (`CFBundleURLTypes` in `Info.plist`) and takes
incoming links with `onOpenURL`, so a link from another app opens registry-first
like a typed name. `xcrun simctl openurl booted "fdn://name"` alone is not
enough to see that: it reaches LaunchServices, which logs
`CoreSimulatorBridge: Opening URL (fdn://ozkanpakdil.fdn) with
org.free-domain.browser.ios` -- so the scheme resolves to this app and nothing
else -- and then stops at the "Open in ...?" prompt a device shows. A headless
simulator has no one to tap it, and no process starts until someone does. The
`https://` case opens Safari because Safari is a system app; a third-party app
is behind that prompt.

`UITests/DeepLinkUITests.swift` is the someone. It is a UI test that watches
SpringBoard for the prompt's Open button and taps it, and
`scripts/check-ios-deeplink.sh` runs it and fires the link at the right moment:

```sh
./scripts/check-ios-deeplink.sh            # a booted simulator and Xcode
# -- firing fdn://ozkanpakdil.fdn
# -- … [navigation] opened fdn://ozkanpakdil.fdn
# ios deep link: fdn://ozkanpakdil.fdn reached the app
```

The script starts the test, waits for the `FDB_READY` line the test prints once
it is watching, then runs `simctl openurl`; the test taps Open, and the check
passes only if the app itself logged the URL it was handed. That line is the
proof that the whole path works -- LaunchServices, the prompt, the launch, and
`onOpenURL` -- and it is read from the app's log rather than from a screenshot,
because a headless run has no eyes.

Two things about running it. The test runner needs a pseudo terminal, so the
script wraps `xcodebuild` in `script`; a sandbox that denies `openpty` fails
with `Pseudo Terminal Setup Error` before any test runs. And it is a local
check, not a CI one: no simulator is booted on the build machines, so the
script says it is skipping and exits 0 there, like the WebKit probe above. And `simctl openurl`
still delivers nothing to the app on its own: the tap is the missing step, and a
device with a human in front of it is that tap too.

The `Host:` rewrite and the path/query join are not exercised by that table,
because `hello.fdn` points at a named host. They were checked separately with a
macOS WebKit probe that compiles the same `RegistryClient`, `FDNSchemeHandler`
and `Pages` sources against a local echo server:

```
PASS shard hello.fdn — h/e/l/l/hello.fdn.json
PASS registry record — hello.fdn → http://example.com
PASS Host header is the registry name — host=hello.fdn path=/sub?q=1
PASS path and query survive — host=hello.fdn path=/sub?q=1
PASS WKWebView renders the registry target — Example Domain | …
ALL PASS
```

That probe is not in the repository: it needs a local echo server and is not
worth a build target.

### If `xcodebuild` cannot start

On this machine Xcode 27.3 briefly failed to load `IDESimulatorFoundation`
(`Symbol not found: DVTDownloads21DownloadableAssetTypeO22developerDocumentation`)
because `/Library/Developer/PrivateFrameworks` was older than Xcode. Refreshing
those frameworks with admin rights fixes it:

```sh
sudo xcodebuild -runFirstLaunch
```

`simctl` hanging with no output is the same symptom; the runtime list comes back
once the frameworks match.

## Known limits

- Custom-scheme pages have an opaque origin. Subresources and CORS requests from
  a `https://` target can be refused by WebKit even though the same page works in
  the desktop build, where the name is proxied over loopback HTTP. A later
  iteration can proxy through a loopback `URLProtocol` or serve the page from a
  local origin.
- Cookies for `fdn://` pages are not persisted separately; the WebView's default
  store is used.
- `fdn-core` is not linked. The registry client here is a small Swift copy of the
  wire format, so `fdn-core` and this app can drift. UniFFI bindings are the
  clean fix. Until then `verification/fixtures/registry-contract.txt` holds this
  copy and the Rust one to the same answers, and
  `./scripts/check-registry-contract.sh` runs both checks along with the
  Android one.
- App Store review requires WebKit for browsers; this app is built on WKWebView,
  so that constraint is respected by construction, but the claim page's GitHub
  login must keep working through the system browser.
- The three screens are checked by their data and their own reports, not by
  taps: there is no UI test target in this project, so a finger on the star was
  simulated with a launch argument. `LibraryChecks` covers the logic and the
  `[ui]` lines cover what each screen drew; a tap-driven test would add the
  gesture itself and nothing else.
- The settings screen has no layout density, custom CSS or Do Not Track switch.
  The desktop build has all three: density is its own window chrome, custom CSS
  needs a page-level style the shell does not own, and a Do Not Track header
  cannot be attached to a `WKWebView` request without proxying it.
- External `fdn://` delivery is untested past LaunchServices (see above): the
  scheme resolves to this app in `CoreSimulatorBridge`, and the headless
  simulator goes no further than it would for a prompt. Use `-start` on a
  simulator; a device can open a link from Safari or Messages, and a UI test
  that taps the prompt could do the same here.
- Android has its own shell, [`../android/`](../android/README.md). It cannot use
  the same trick: `shouldInterceptRequest` does not see `fdn://` navigations, so
  it resolves the name in `shouldOverrideUrlLoading` and loads the target URL
  directly. That shell's status line also names its engine
  (`WebView 124.0.6367.219` here); this one cannot, because WKWebView exposes no
  public API for the WebKit version -- only the user agent string carries it, and
  the status bar here names the source of the page instead.
