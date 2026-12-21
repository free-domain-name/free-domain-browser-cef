# CEF migration plan

Status: the desktop port is done and the journeys hold it down. Phases 0 to 9 —
the port itself, one phase per piece of the browser — are finished and are
kept, unchanged, in [HISTORY.md](HISTORY.md). What is left is Phase 10: two
phone shells, an iOS one and an Android one, neither of them CEF, with what is
still open around them and the one desktop gate that came with the release.

## What the verification proves today

| gate | result |
| --- | --- |
| Linux and Windows, 23 journeys | **219 of 219 steps pass** in CI (`linux-build`, `windows-smoke`), with the browser started hidden. The `menu-macos` journey is macOS only |
| macOS, 23 journeys | **218 of 218 steps pass** in CI (`verify`) and on the desktop (`node verification/run.mjs`). The `menu` journey is Linux and Windows only |
| `cargo test -p fdn-core` | 15 pass, 5 live-network ignored |
| `cargo test --bin free-domain-browser-cef` | 38 pass |
| `cargo fmt --all --check`, `cargo clippy --all-targets` | clean |
| iOS shell, iPhone 17 simulator | three journeys render through the registry and the claim page, logged from the running web view |
| Android shell, Pixel 6 AVD (API 35) | four journeys, the conflict dialog, a link into a running app and a second tab, logged from the running web view |
| `scripts/check-docs.sh` | three pages under `docs/` checked against the engine in `Cargo.lock`, no problems found |
| `scripts/check-registry-contract.sh` | the Rust, Java and Swift registry clients give the same answer to the shared fixture in `verification/fixtures/registry-contract.txt` |

The journeys run on Linux and Windows when the CI workflow is started by hand,
and the cheap gates run once a week. A release does not depend on that
dispatch: its own `package` job runs the journeys against the build each
platform is about to publish, so a tag that fails one publishes nothing.
macOS runs on the `macos-latest` runner.
Two journeys were repaired while the macOS suite was run again: the chat
journey waited for the word "connected", which the idle panel also says as
"Not connected", and the keyboard journey read the field of the page before a
hidden window's renderer had woken up and typed the key. Both are the
journey's fault, not the browser's, and both are fixed. The conflict journey
hides neither: its last check now settles for a moment before it reports the
tab, and that settled wait is what exposed the real defect underneath — the
pick you make on the chooser was stored in a map the lookup never saw, so
every visit asked again, and the flake was that defect arriving late while
the poll broke out early. The map is one now, and the journey reports the
settled state.

## Constraints

- Work stays in `free-domain-browser-cef`; never commit to `tauri-browser`.
- Chrome/address bar is a fixed top BrowserView; the page must never cover it.
- No surprise GUI windows during development: use `--initial-show-state=hidden`,
  headless HTML screenshots, and container tests where possible.
- `cargo run` must launch the bundle, stream logs, and stop the browser and
  helpers on Ctrl-C.
- Every phase needs an automated test or a reproducible screenshot.

## Current state

- CEF 158.0.6 Alloy; fixed chrome (96 px: a 32 px tab strip and a 64 px
  toolbar) + one page BrowserView per tab, created on demand.
- Each tab owns a stable BrowserView, so switching preserves page state/history;
  tabs are created and destroyed dynamically with no fixed cap.
- `fdn-core` resolves registry/public names; navigation post is on the CEF UI thread.
- A name typed into the chrome is handed to the resolver as it was typed: the
  registry is asked first, the public web comes second, and a name that is in
  both opens the chooser. The choice is remembered for the session.
- Settings and chat are internal `file://` pages; settings persist in the Rust
  settings store and hydrate through URL parameters. Settings opens as a tab of
  its own and chat as a 390 px side panel.
- Chat has a working iroh backend, profile cards, ignore/clear controls,
  per-tab enablement and a compact side-panel drawer. It talks to one hard
  coded lobby; see 9.2.7.
- The Material light and dark theme reach the chrome and the internal pages.
  The compact density reaches the chrome as its own rules and the internal
  pages through the shared kit — the two are not the same, see 9.2.1.
- The community reviews open in the system browser, because the review page
  asks for a GitHub login and needs a real browser. The old dedicated review
  window was removed on purpose; the documentation has been corrected.
- The Browser and Edit menus exist on every platform: a native menu bar on
  macOS and Windows, and a menu window on Linux, where CEF draws its own X11
  window. F10 only reaches the menu on Linux and Windows — see 9.1.4.
- Container scripts default to the Docker CLI; see README/MIGRATION for the
  current VM state.
- Two phone shells live beside the crate and share no code with it: an iOS
  shell (`mobile/ios/`, SwiftUI around one `WKWebView` per tab) and an Android
  one (`mobile/android/`, Java around one `WebView` per tab, built by
  `scripts/build-android.sh` without Gradle). Both are source builds -- no App
  Store, no Play listing -- and both are described on the site.
- The pinned engine is a desktop fact. The shells run WebView, which is the
  engine the platform updates, so the version in `Cargo.lock` says nothing
  about a phone. The pages and the READMEs say so instead of implying a
  matching Chromium.

## How the port got here

Phases 0 to 9 -- the port from the Tauri app, one phase per piece of the
browser -- are finished, and they are kept exactly as they were written in
[HISTORY.md](HISTORY.md). They are the record of what was built and why; the
plan below is only what is still open.


## Phase 10 — the phone shells

CEF has no Android or iOS build to link against, so neither shell is CEF. Each
is the platform engine with the registry contract of `fdn-core` carried across
by hand: the four-segment shard path, the record fields, the `ttl` cache and the
five-minute negative cache are reimplemented in the platform language. The
shells do not depend on this crate, and this crate does not know they exist.

### 10.1 What shipped

- [x] An iOS shell in `mobile/ios/`: SwiftUI, one `WKWebView` per tab, a
  `WKURLSchemeHandler` for `fdn://`, the scheme declared in `Info.plist` and
  incoming links taken with `onOpenURL`. Target iOS 17.0, bundle
  `org.free-domain.browser.ios`. The Xcode project is committed, with the
  XcodeGen spec beside it.
- [x] An Android shell in `mobile/android/`: Java and platform APIs only, one
  `WebView` per tab, the `fdn` scheme in the manifest, the target loaded at its
  own origin because a custom scheme handler cannot be relied on to see
  `fdn://` navigations. minSdk 29, targetSdk 35, package
  `org.free_domain.browser`.
- [x] A build that needs no Gradle: `scripts/build-android.sh` runs `aapt2`,
  `javac` against `android.jar`, `d8`, `zipalign` and `apksigner`, and signs
  with a debug key it creates on first use.
- [x] The same answers as the desktop browser: registry first, public DNS
  second, a chooser when both answer, a claim page for a name nobody
  registered, and a status line that names which one answered.
- [x] Three pages on the site, with screenshots from the running apps:
  `/mobile/` for iOS and `/mobile/android/` for Android, linked from the CEF
  page, from each other and from the sitemap.
- [x] The Android status line names the engine that answered it:
  `WebView.getCurrentWebViewPackage()` gives the version the device runs
  (`124.0.6367.219` on the Pixel 6 AVD), so the line reads
  `Free Domain Browser 0.1 · WebView 124.0.6367.219 · Registry` instead of
  implying the Chromium `Cargo.lock` pins.
- [x] `mobile/ios/README.md` and `mobile/android/README.md` carry the commands
  and the observed output, so a reader can repeat the verification instead of
  trusting it.

Journeys, from the logs the shells print in debug builds. The rendered
column is the page title they log; the same line carries the first
characters of the body, which is where `AVAILABLE` and the sentence
after it come from:

| shell | target | rendered | status |
| --- | --- | --- | --- |
| iOS | `fdn://ozkanpakdil.fdn` | `Özkan Pakdil Software Engineer` | registry |
| iOS | `fdn://hello.fdn` | `Example Domain` | registry |
| iOS | `fdn://no-such-name-42.fdn` | `AVAILABLE no-such-name-42.fdn is not registered` | unregistered |
| Android | `fdn://hello.fdn` | `Example Domain` | registry |
| Android | `fdn://ozkanpakdil.fdn` | `Özkan Pakdil Software Engineer` | registry |
| Android | `fdn://no-such-name-42.fdn` | `AVAILABLE no-such-name-42.fdn is not registered` | unregistered |
| Android | `example.com` | `Example Domain` | public DNS |

Android also proved the two things iOS could not: the conflict dialog, run
against `abc.com` (a record that also answers in public DNS) with the exact
text of the question, and external delivery of a link into a running app.

### 10.2 What is open on the phones

- [ ] A release channel. The Android APK is signed with a debug key and the iOS
  app is signed by whoever builds it; there is no Play listing, no TestFlight
  and no store build. That is documented as a limit, not as a plan.
- [x] External `fdn://` delivery on iOS. `simctl openurl` reaches LaunchServices
  (`CoreSimulatorBridge: Opening URL (fdn://ozkanpakdil.fdn) with
  org.free-domain.browser.ios`) and then stops at the "Open in ...?" prompt a
  device shows, because a headless simulator has no one to tap it. The tap is
  now a test: `UITests/DeepLinkUITests.swift` watches SpringBoard for that
  prompt's Open button and taps it, and `scripts/check-ios-deeplink.sh` fires
  the link once the test says it is watching. The proof is the app's own log,
  `[navigation] opened fdn://ozkanpakdil.fdn`, so the whole path is covered:
  LaunchServices, the prompt, the launch and `onOpenURL`. The runner needs a
  pseudo terminal, which is why the script wraps `xcodebuild` in `script`; a
  sandbox that denies `openpty` cannot run it. On Android the same path is
  proved by `am start` with a `VIEW` intent.
- [x] The three screens on iOS: bookmarks, a history list and a settings screen,
  with both lists and the settings in JSON files under Application Support.
  `mobile/ios/README.md` records the checks and the log lines that prove them,
  and `scripts/check-ios-library.sh` runs the same 20 checks on a build machine.
  The item said the desktop build had all three; it has the settings page, not
  the lists, so this is new on the phone rather than a port of something.
  Android still has none of them, which needs its SDK back on the machine that
  builds it -- the check script for the lists is Swift and cannot speak for it.
- [x] One registry client instead of three. The Java and Swift copies used to
  agree with `fdn-core` by inspection only. `verification/fixtures/registry-contract.txt`
  now states the answer -- names to shard paths, a record to its four fields,
  200 against 404 against unreachable -- and three runners read it:
  `core/tests/registry_contract.rs` from cargo, `mobile/android/tools/RegistryContract.java`
  from javac and `mobile/ios/tools/registry-contract/main.swift` from swiftc.
  `./scripts/check-registry-contract.sh` runs whichever toolchains are installed
  and the `registry-contract` CI job runs all three. The Android client's layout
  and status mapping moved into `RegistryLayout.java` so they can be checked on
  a plain JVM, where `org.json` does not exist; decoding a record body is covered
  by the core and the iOS runners rather than by the Android one.
- [x] An engine line on iOS. WKWebView exposes no public API for the WebKit
  version and only the user agent carries it, so the shell prints exactly that:
  the bar under the page carries the WebKit build the agent names
  (`WebKit 605.1.15`), and the settings screen carries the build and the system
  version in an Engine section. The OS version in the same agent is not
  printed, because Apple freezes it: this shell on an iOS 26.1 simulator gets
  `iPhone OS 18_7` from WebKit, so the system line comes from `ProcessInfo`
  instead. Both are in the log as well, which is how a headless run reads them:
  `[ui] engine WebKit 605.1.15 on iOS 26.1` next to the raw agent. Android's
  `WebView.getCurrentWebViewPackage()` gives it a package version, which is why
  that shell shows a version there and this one shows a build.
  `Engine.swift` holds the parsing, six checks of `LibraryChecks` cover it (26
  in all), and `docs/mobile/index.html` and `mobile/ios/README.md` say the same
  thing to a reader.

### 10.3 What is open on the desktop

Phase 9 closed its own list; these items were open before it and are still open,
so they are recorded here rather than lost.

- [x] Bookmarks and a history list on the desktop. The star in the toolbar
  keeps the page on screen and fills for a page that is already kept;
  `fdb://bookmarks` and `fdb://history` open in a tab of their own, with a row
  per page that is a plain link, a x that drops one row and Clear for the
  history. Both lists live in `library.json` beside `settings.json`
  (`FDB_LIBRARY_PATH` overrides it, and a run given a settings path keeps its
  lists beside that file), are read when a list opens and are written on every
  change; a list tab therefore shows the lists as of the moment it was built,
  and Reload rebuilds it. The address kept is the one the tab shows -- the
  resolved target for a registry name -- which is not what the phones keep.
  `verification/journeys/library.json` drives the star, both lists, the file
  behind them and the tab they own: 43 steps. `src/library.rs` holds the store
  with its 11 unit tests, and the journey is in the suite the CI runs.
- [x] The three screens on Android: bookmarks, a history list and a settings
  screen. The machine that had no SDK now has one, so the box closed with the
  shell's own proof rather than a promise: `Library.java` keeps the lists in
  `SharedPreferences`, one line per page, and applies the same rules as the
  other two clients -- one row per address, newest first, a rename when the
  title arrives, history stopped at 500 -- with 26 checks that run on a plain
  JVM (`scripts/check-android-library.sh`, now a step of the `registry-contract`
  CI job) and again inside the app under `-e selftest true`, where a round trip
  through the real preferences file is added. `scripts/check-android-screens.sh`
  boots a Pixel 6 AVD on API 35, installs the APK, runs the checks, opens
  `fdn://hello.fdn` and reads `[library] recorded fdn://hello.fdn as Example
  Domain, 1 in the list` out of the log, then opens each of the three screens,
  reads the window hierarchy to prove what is on the glass and keeps the
  screenshots in `docs/assets/`. Two things it did not settle: `setTheme` has
  to run before the first view, so the theme is applied in `onCreate` and a
  change rebuilds the activity; and the settings screen carries two settings
  only, because one cookie jar serves the whole app and density, custom CSS and
  Do Not Track have no `WebView` equivalent.

- [x] Linux and Windows journeys re-run on the grown suite: 219 of 219 steps on
  both, in `linux-build` and `windows-smoke`, with the browser started hidden.
  Getting there took three fixes the runs themselves named: the run waits for
  the chrome to build its address bar and toolbar before the first step (the
  Windows job clicked `#chat` before it existed), the profile is removed after
  the browser has exited and the removal may fail (Windows kept `cef.log` open
  and node threw `EBUSY`), and the WiX tool is pinned to the version the
  release workflow uses (WiX 7 refuses to build without accepting its Open
  Source Maintenance Fee EULA).
- [x] A release now carries its own proof: the `package` job of
  `release.yml` runs the journeys against the build it is about to publish --
  the macOS bundle, the staged Linux tree on an Xvfb display, the staged
  Windows tree -- before the AppImage, the MSI, the signature or the upload.
  A tag whose build fails a journey publishes nothing. The heavy CI jobs stay
  `workflow_dispatch` only, so the suites still run when someone asks for
  them; a step also fails now and then when the runner is busy enough that the
  chrome has not drawn the state the step reads, which is why a red run is read
  before it is believed.
  The gate was exercised on a manual run: macOS and Windows passed their
  journeys on the packaged builds, and Linux found a defect the other two
  cannot show. The external journey's last step passed, and then the run stood
  still for forty minutes. `open_external_http` spawns `xdg-open` -- and the
  child inherited the browser's streams, which are the pipe the runner reads;
  on a machine with no browser configured, `xdg-open` sits in that pipe and the
  browser waits behind it. The launch now takes `/dev/null` for its three
  streams, and every journey's shutdown has a deadline so a slow one prints a
  warning and the run goes on. The Linux step is bounded by `timeout` for the
  same reason: a gate that hangs holds a release hostage and says nothing.
  The run after the fix is green on all three legs -- 218 of 218 steps on
  macOS, 219 of 219 on Linux and on Windows -- each against the tree that
  release would have published, with the `release` job skipped because a
  dispatch has no tag to attach.
- [ ] The chat lobby is a deployment outside this repository
  (`chat.vitrn.com:28443`, room `fdn:general:v1`). The journey rides it; when it
  does not answer the panel says so and stays offline. Rebuilding it is not
  work this repository can do.

### 10.4 Records, the site and a release

- [x] The site called the Tauri build "Stable build" and linked it from every
  page while the CEF build is the one that ships. It is the Tauri build now:
  the navigation, the footer and the README say so, the card carries "Tauri"
  beside its engine, and the CEF card keeps the "Preview" label.
- [x] A release the shells can point at: `v0.1.5`, tagged 2026-12-20. Both
  `Cargo.toml` files and the lockfile carry the version, the changelog moved
  the shells out of `[Unreleased]` and into the release, and the tag rebuilds
  the nine packages.
- [x] The plan was longer than the phases it still described. Phases 0 to 9 --
  the record of a port that finished -- moved to [HISTORY.md](HISTORY.md)
  unchanged, with a note at the top saying that the counts inside them are the
  counts of the day they were closed. This file now holds Phase 10, the gates
  that stay true and the constraints, which is the part a reader has to act on.

### What done means for a phone shell

A phone shell is done when a name typed, a name linked and a name claimed all
end somewhere useful, from a build a stranger can reproduce from the README,
on a device or emulator, with the engine and the limits named in the same
document -- and when the record of that run is in the repository rather than in
a terminal scrollback. Both shells meet that today; the store listings and the
signing identities are distribution decisions, not part of this definition.

## Suggested order

Phases 0 to 9 ran in order and are done; their order is the order of
[HISTORY.md](HISTORY.md) and nothing there needs revisiting.

Inside Phase 10: 10.1 shipped, the release gate in 10.3 is closed, and what is
left is 10.4 (a smaller plan, a record), then 10.2 (the stores and the parity
decisions, which need accounts and a device this repository does not have).
Nothing in 10.2 blocks 10.4, and the shells already work for a reader who
builds them from the README.

## Definition of done

A signed macOS `.app` that launches its start page and frame-blocking sites,
keeps the address bar fixed, supports independent tabs, resolves free-domain
names through the registry with conflict/claim flows, persists settings, and
runs the chat backend — with repeatable tests and screenshots produced without
opening windows, and no defect a user can see in the list of Phase 9.

That paragraph is the desktop browser's definition; the phones have their own
in Phase 10. The two are deliberately not the same, because a phone shell that
tried to match the desktop feature for feature would either become a CEF port
that cannot exist or a second browser with its own settings to trust.

## Developer setup

CEF is provisioned by Cargo on all desktop platforms: `.cargo/config.toml`
defaults `CEF_PATH` to `./cef-binary`, and the vendored `download-cef` patch
raises the CDN index limit so a clean `cargo run` can download the pinned
158.0.6 archive. (`cef = "158.0.0"`) Override `CEF_PATH` to use an existing distribution.

## Differences from the Tauri app — recorded, no action

The 2026-11-14 audit of the full Tauri and CEF apps (its own notes lived in a
second plan file until the lists were folded together) also recorded where the
two browsers differ on purpose. These stay as they are.

- **Window title**: the CEF browser follows the page title of the active tab;
  Tauri pinned "Free Domain Browser {version}". The CEF behavior is the one a
  conventional browser has, and the version is still there, in the About toast.
- **Content architecture**: the CEF browser renders tabs as real native
  BrowserViews — that is the point of the port — while the Tauri desktop app
  ships iframes with an injected location bridge.
- **The CEF browser is deliberately ahead**: automatic download saving with
  progress, reopen tab, numeric tab keys, the home-URL setting, third-party
  cookie and DNT/Sec-GPC toggles, the security indicator, the overflow menu,
  the Window menu, the search box on the new-tab page, the registry-info card
  in the settings and the hideable status bar. None of these need changes.
- **Status bar**: the persistent status bar that Tauri keeps is dropped on
  purpose. Hover and engine status appear in a transient bottom-left bubble,
  and provenance travels with the per-tab source dots.
- **Not portable and not in scope for the CEF build**: Android support, Tauri's
  degraded "browser preview" mode and Tauri's dormant content-command plumbing.
  Android is served by `mobile/android/`, a WebView shell beside this build, not
  by this crate.
