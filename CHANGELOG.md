# Changelog

All notable changes to the Free Domain Browser CEF build are recorded here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- The CEF build keeps bookmarks and a history list. The star in the toolbar
  keeps the page on screen and fills for a page that is already kept, Cmd/Ctrl+D
  presses it, Cmd/Ctrl+Shift+O and Cmd/Ctrl+Y open the lists, and both are also
  in the Browser menu and the menu window. A list opens in a tab of its own
  (`fdb://bookmarks`, `fdb://history`), one row per page that is a plain link,
  a x to drop a row and Clear for the history. Both lists are `library.json`
  beside `settings.json` (or beside the settings file a run was given, so a
  verification run never touches the real lists), read when a list opens and
  written on every change; Reload rebuilds a list page instead of showing the
  copy the tab was born with. The address kept is the one the tab shows, which
  for a registry name is the target it resolved to -- unlike the phones, which
  keep `fdn://name`. `verification/journeys/library.json` drives all of it.
- A `fdn://` link from outside now has a test that proves it is delivered on
  iOS. `simctl openurl` reaches LaunchServices and stops at the system's "Open
  in FreeDomainBrowser?" prompt; `UITests/DeepLinkUITests.swift` taps that
  prompt and `scripts/check-ios-deeplink.sh` fires the link when the test is
  watching, then reads the app's own log for `[navigation] opened
  fdn://ozkanpakdil.fdn`. The runner needs a pseudo terminal, so the script
  wraps `xcodebuild` in `script` and the check stays local: no simulator is
  booted on CI.
- The iOS shell names the engine it runs on. The bar under the page carries
  the WebKit build the user agent reports (`WebKit 605.1.15`) and the settings
  screen has an Engine section with that build and the system version. The OS
  version in the same user agent is not used: Apple freezes it, so an iOS 26.1
  simulator still says `iPhone OS 18_7`; the system line comes from
  `ProcessInfo`. Both lines are logged, so a headless run reads them instead of
  a screenshot, and six new checks in `LibraryChecks` pin the parsing.
- The iOS shell keeps bookmarks, a history list and a settings screen, all
  saved as JSON under Application Support. The star under a page keeps it and
  stores it still as `fdn://name`, so opening it later resolves through the
  registry instead of pinning the target it had when it was saved; the history
  records every page the browser fetched, moves a repeat visit to the top,
  stops at 500 entries and can be cleared; the settings screen carries the
  shell's theme, cookies for the next tab and the page an empty address bar
  goes to. `mobile/ios/README.md` records how each was driven on the iPhone 17
  simulator, and `scripts/check-ios-library.sh` runs the same 20 checks on a
  machine without one -- the `registry-contract` CI job now runs it too.
- `docs/mobile/index.html` has a section for the three screens with the
  screenshots it was checked against.

- The Android shell keeps bookmarks, a history list and a settings screen. The
  star in the bar keeps the page the tab shows and fills for a page that is
  already kept; the overflow button next to it opens the two lists and the
  settings. Rows are one per address and open where they point -- a `fdn://`
  name resolves through the registry again -- and carry a cross to drop them,
  with Clear for the history. `Library.java` holds the rules and writes one
  line per page into `SharedPreferences`, so a torn write can only lose the row
  it was writing; the settings are the start page and the theme, and the screen
  says why per-tab cookies, density, custom CSS and Do Not Track are not there.
  A visit is recorded when a registry or public page really finishes loading
  and renamed when its title arrives. `scripts/check-android-library.sh` runs
  the 26 checks on a plain JVM (the `registry-contract` CI job runs it too) and
  the same code runs on the device under `-e selftest true`, which also round
  trips the real `SharedPreferences` file. `scripts/check-android-screens.sh`
  boots the AVD, installs, runs the checks, opens a registry name and takes the
  three screenshots the README and the site show.

### Changed

- `mobile/ios/README.md` no longer claims `simctl openurl` reaches no
  application at all: it opens Safari for `https://`, and for `fdn://` it
  reaches LaunchServices, which logs the app it resolved to and then stops at
  the prompt a device would show. The README and `PLAN.md` both say that now.

## [0.1.5] - 2026-12-20

### Added

- An Android shell in `mobile/android/`: Java, one `WebView` per tab, the same
  registry-first resolution, claim page, conflict dialog and `fdn://` scheme as
  the iOS shell. A registry name is opened at its target origin directly, with
  the name kept in the address bar, because a custom scheme handler on Android
  cannot be relied on to see `fdn://` navigations. `scripts/build-android.sh`
  builds and debug-signs the APK with `aapt2`, `javac`, `d8` and `apksigner`, so
  no Gradle project is needed.
- A page for it, <https://free-domain-name.github.io/free-domain-browser-cef/mobile/android/>,
  with screenshots from the emulator, the build and install commands, and what
  it does not do. The iOS page, the project page and the sitemap link to it.
- `mobile/android/README.md` records how the build was verified: the journeys,
  the conflict dialog, deep-link delivery and the two-tab case, with the commands
  and the observed output.
- The Android status line names the engine that answered it: the shell asks
  the `WebView` package for its version, so the line reads
  `Free Domain Browser 0.1 · WebView 124.0.6367.219 · Registry` rather than
  implying the Chromium this repository pins. The page, the README and the
  screenshot of the running app show the same line.
- A mobile page on the project site,
  <https://free-domain-name.github.io/free-domain-browser-cef/mobile/>, explains
  what the iOS shell is, why it is WebKit and not CEF, how to build it for the
  simulator or a phone, and what its limits are. The CEF page links to it from
  the navigation and from "Where to go next"; the sitemap lists it.
- The iOS app declares the `fdn` scheme in `Info.plist` and handles incoming
  links with `onOpenURL`, so a link in another app opens registry-first.
- `docs/styles.css` lets a grid panel shrink on a phone, so the command blocks
  on both pages no longer widen the layout at 390 px.

### Changed

- The version of the CEF cache key in the CI comes from `Cargo.lock` through
  `scripts/cef-version.sh` instead of a number written into the workflow. The
  macOS `verify` job still asked for `cef-156.0.31`, so a manual run could
  restore an engine the project no longer builds against.
- The About toast takes the engine from the `cef` crate's generated constants
  (`CEF_VERSION_MAJOR`, `CEF_VERSION_MINOR`, `CEF_VERSION_PATCH`) instead of a
  typed-in `158.0.6`. A bump of the engine now moves the string with it, and a
  unit test holds it to the distribution's own `CEF_VERSION`.
- `scripts/check-docs.sh` checks pages in subdirectories, refuses scripts from
  outside `docs/`, and leaves the installer commands to pages that ship
  installers (a source build says so with `data-install="source"`).
- The project stops calling the Tauri build the stable one. The navigation, the
  footer and the README say "Tauri build", the card says "Tauri" beside its
  engine, and the CEF card keeps the "Preview" label: the Tauri build came
  first, and the CEF build is the one this repository ships.
- `PLAN.md` gains a Phase 10 that records the two phone shells, what they
  proved, and the open items around them (release channels, the iOS engine
  line, parity, the desktop journeys, the Tauri label and this release), so the
  plan is no longer the desktop port alone.

### Fixed

- The plan, the migration notes and the page of the project name the engine
  the build pins (CEF 158.0.6, Chromium 158); they still said 156, and the
  notes still described the 116 px chrome with a status bar. The check of the
  pages now compares every engine they name -- CEF or Chromium -- with the
  lockfile, so a bump that forgets them fails the weekly lint job instead of
  shipping a wrong document.

## [0.1.4] - 2026-11-29

### Changed

- The browser runs on CEF 158.0.6 (Chromium 158.0.8127.89), up from CEF
  156.0.26. The `cef` crate moves to `158.0.0`, and the vendored CDN loader
  keeps its 64 MB body limit and resume-at-download fixes. The engine change
  needed no code: every handler compiled unchanged, and the whole journey
  suite — 216 steps over 23 journeys — passes on the new engine, as do the
  unit tests, fmt and clippy.

## [0.1.3] - 2026-11-27

### Fixed

- The light theme paints the browser again. The theme of the kit lost against
  its own dark tokens, so the browser wore the dark theme whatever the
  settings said. The tokens of the theme now live in a cascade layer of their
  own: the light theme wins inside the layer, and the custom CSS of the
  settings wins over the layer, because a rule outside a layer always beats a
  rule inside one. A journey holds it down now.
- A link that wants a window of its own no longer hangs the browser. The
  handler that turns a popup into a tab asked for the lock of the browser
  while the caller was already holding it, and the browser waited for itself.
  The popup now becomes a tab of its own, with the address travelling with it.
- The toolbar is not cut off any more. The chrome view was 79 px tall and the
  chrome drew 96 px, so 17 px of the toolbar — the bottom of the Go button
  among them — was clipped. The height of the view and the height of the
  chrome are one number now, so they cannot drift apart again.
- The custom CSS reaches the chrome bar. The shared kit was injected after
  the custom CSS, so a `:root{--accent:...}` of the user lost against the
  kit's own rule. The kit no longer out-specifies the user, and the custom
  CSS is part of the bootstrap of every internal page, so a new tab has it
  too.
- The Home button goes to the home page of the settings. The setting was read
  once at startup, and the button always opened the start page.
- The security indicator says what the page really is. It kept the last
  page's state on the internal pages, and it called every page a secure
  connection.
- The reload button stops the page while it loads. The glyph changed, the
  command did not: it reloaded again.
- The settings live in the config folder of the platform. Every platform got
  the macOS folder under the home directory, so Linux and Windows users found
  a stray `Library/Application Support`.
- The settings are held in memory and watched, instead of being read from
  the disk on every request, and a hand-edited file goes through the same
  check as one the settings page saved.
- Both network paths send `Sec-GPC: 1` next to `DNT: 1`. The proxy path sent
  only one of them.
- The resolver keeps the port of an address. A name with a port was resolved
  and then lost it, so the page could not be reached.
- Only the main frame may show the error page. A missing image replaced the
  whole page with an error.
- The system browser gets an address that works without the browser. It got
  the loopback address of the proxy, which is of no use in another program.
- A download lands in the downloads folder of the platform, and the browser
  says where it went.
- "Try again" asks the registry again. The remembered answer answered first,
  so the retry button did nothing.
- The Free Registry is asked first again. The chrome bar added `https://` to
  every name that was typed, and the browser then treated it as a plain web
  address: the registry was never consulted for an ordinary domain, a name
  that is in both the registry and public DNS went straight to the public
  site instead of opening the chooser, and a name nobody registered showed
  the browser error page instead of the page that offers to claim it. The
  chrome hands the name on as it was typed now, the resolver asks the
  registry first and only falls back to the public web when the name is not
  there. The start page opens the conflict sample through `fdn://` as well,
  like its other registry samples.
- Escape in the chat no longer closes the panel while the age gate is in
  front of it. The gate is a fixed overlay, and a fixed element has no
  `offsetParent`, so the check that guarded the panel always believed the
  gate was gone.
- The chat journey waited for the wrong word. It looked for "connected" in the
  text of the panel, and the idle panel says "Not connected", so the journey
  carried on while the chat was still on its way to the room and checked the
  age gate before the room was reached. It waits for the room itself now.
- The keyboard journey waited for a key that was never typed. A window that is
  hidden throttles its renderer, and a renderer that is still waking up throws
  a key away instead of typing it. The runner watches the field of the page
  now and sends the key again when it never landed, so the suite does not fail
  on a machine without a screen.
- The two settings tests that set the path of the settings file ran at the same
  time, and that path belongs to the whole process. One of them read the
  settings of the machine it ran on, and the theme of that machine failed the
  test. They wait for each other now.
- The pick you make on the chooser is remembered again. The store, the lookup
  and the forget each carried a map of their own, so the lookup read an empty
  map and every visit asked again. One map answers all three now, and the
  journey settles for a moment before it reports the tab, so a check that
  polls cannot pass over a page that is still on its way.

### Added

- Pictures of the running browser on the page of the project: the start page,
  a page in a tab, the settings and the chat. They are taken by
  `scripts/capture-screens.mjs`, which starts the real build on a virtual
  display and photographs the window, so nothing on the page is drawn for the
  site. The pictures are wide strips, the small ones are shorter still, and
  every one of them opens in its own dialog when it is clicked.
- The tabs show the icon of the site, the strip counts them, and the tab you
  are looking at is kept in sight when the strip overflows. The title of the
  page stands in the address bar, and the address comes back when you click
  into it.
- The chat shows the room it is in, the age gate and the join are one step
  apart, and the macOS menu has an entry for the community chat.
- The Windows installer carries the version of the build.
- Six more journeys, and a framework that can reach the gaps: `unavailable`
  points the browser at a registry that cannot be reached, `site` covers the
  icon, the title, the download and the popup, `external` covers the button
  that opens the system browser, `density` covers the compact density,
  `keyboard` sends a real key to a content page, and `chat-panel` covers the
  nickname, the profile, the ignore list and the clear button. Every journey
  runs against a small site of its own, so none of them depends on the public
  web.
- A verification framework. The journeys in `verification/journeys` are the
  written-down version of what the browser must do, and `scripts/verify.sh`
  checks them against the real build: it starts the application binary,
  drives the running window and reads what is really there. No mock browser
  and no fake network. The journeys run in CI as well, with the browser
  hidden because the runner has no screen.
- One command to install the portable build on macOS, Linux and Windows, on
  the project page and in the README:
  `curl -fsSL https://free-domain-name.github.io/install.sh | sh`. The script
  resolves the newest release, verifies its SHA-256 against `checksums.txt`
  and unpacks it into the home directory.
- A check for the pages under `docs/`, so a broken page is caught before it
  reaches the site.
- The verification journeys now run on Linux and on Windows as well:
  `scripts/verify-linux.sh` runs them inside the container of
  `Dockerfile.linux` on a virtual display, and `scripts/verify-windows.ps1`
  runs them against the packaged build. Both are jobs in the CI workflow.
- Four more journeys: `conflict` holds the chooser down for a name that is
  in the registry and in public DNS, `chat` holds the chat down from the
  age gate to the connected room, `menu-macos` holds the commands of the
  native macOS menu bar down, and `shortcuts` holds the keyboard shortcuts
  of the chrome down. The runner can now send the modifier keys with a key
  event.
- An audit of the feature list, in `PLAN.md` phase 9. It read the code and
  measured the running browser in the Linux container, and it listed what the
  browser did not do yet: a toolbar that was 17 px too tall for its view, a
  custom CSS that never reached the chrome, a home setting the Home button
  ignored, a density that was implemented twice, the settings folder that was
  the macOS folder on every platform, and the navigation paths that could lose
  a URL. The list is closed now: every item of the phase is done and proved by
  a journey or a test.
- The AppImage and the MSI. `scripts/package-appimage.sh` assembles an AppDir
  out of the portable Linux tree and turns it into an AppImage with
  appimagetool; `scripts/package-msi.py` turns the portable Windows tree into a
  WiX source and builds the package with the WiX tool. Both are wired into the
  release workflow, and the MSI into the Windows job of the CI, so the
  artifacts are built where the platform is. The recipes live in the
  repository; the packages themselves are built on Linux and on Windows.
- The chat panel says where the room comes from. The room and the relay are
  not part of this app: they are the community lobby, a deployment that
  travels separately. The panel names that next to the room, so a chat that
  stays offline reads as a lobby that is not answering and not as a broken
  browser.

### Changed

- The resolver is shared now, so the browser remembers what the user picked
  for a name between the navigations. A fresh resolver was built for every
  navigation and forgot everything.
- The dead code is gone: the fields of the chat that were written and never
  read, the registry client that was never used, and the helper that no
  caller had.

- The CI does not run on every push any more. It runs when it is started by
  hand, and once a week on the cheap gates (the formatting, the clippy, the
  unit tests and the pages). The heavy jobs — the Linux image with the
  verification journeys, the macOS build and the Windows package — only run
  on a manual start, so the GitHub runners are not spent on every commit. The
  release workflow already worked that way.
- The documentation no longer promises a dedicated review window: the
  reviews open in the system browser, where the review page can ask for a
  GitHub login.

- One theme instead of many. The seven skins are gone: the browser now wears
  a single Material theme, in the light and the dark variant, and the settings
  page keeps only the theme, the layout density and the custom CSS. A skin
  saved in an older `settings.json` is ignored, and the browser falls back to
  Material on its own. The chrome and every internal page read their colours
  from the same token layer now, so the light theme looks like the dark one
  instead of a washed-out copy of it. The selected tab is a filled surface
  with an accent underline, and the gear lights up in the accent colour while
  the settings tab is in front.
- The settings page opens in a tab of its own. Pressing the gear (or
  Cmd/Ctrl+, or the Settings entry of the native menu) no longer covers the
  page with a sheet: the settings get a tab in the strip, the page you were
  looking at stays where it is, and switching back to another tab shows that
  tab again. The tab carries the address `fdb://settings`, and the Close
  button and Escape in the settings close that tab.
- The Rust CI no longer runs on a push at all. The pages under `docs/` have
  their own workflow, which is the only check that runs for them, and it
  costs a few seconds.
- The page of the project and the README say 420 px for the chat panel. The
  panel is 390 px wide since the chat moved beside the page, and the page now
  says what the browser does.

### Open

- Deploy the production `fdn-chatd` lobby. The chat client works, but the
  community room is a deployment of its own, and this repository does not
  run it. The chat panel now says so where the room is named, so nobody waits
  for a room that is not there.

### Known limitations

- Keep the chat identity in a plain file (`chat-identity.json`) next to the chat
  settings instead of the OS keychain.
- Ship the Linux and Windows builds unsigned. The macOS build is signed with
  the Developer ID and notarized; the other platforms have no signing
  identity set up yet.
- The macOS build runs without Chromium's renderer sandbox. The seatbelt
  sandbox needs the App Sandbox, and an App Sandboxed app cannot register the
  Mach port that Chromium's helper processes rendezvous through. The helper
  processes trap with SIGTRAP on launch without it and the browser quits with
  "GPU process isn't usable".

## [0.1.2] - 2026-11-23

### Fixed

- The macOS release build starts again. Release builds enabled Chromium's
  seatbelt sandbox, which needs the App Sandbox entitlement; the helper
  processes trapped with SIGTRAP on launch and the browser quit with "GPU
  process isn't usable" before showing a window. The macOS build now runs
  without the renderer sandbox, and the release workflow smoke tests the
  signed bundle so a broken signature cannot ship again.

## [0.1.1] - 2026-11-22

### Added

- Sign the macOS release with the Developer ID and notarize it with Apple.
  The release workflow imports the certificate from a secret, signs the
  bundle, staples the ticket and rebuilds the archives, so Gatekeeper reports
  the build as "Notarized Developer ID" and opens without a prompt.
- Sign the nested libraries of the Chromium framework. They came with a linker
  signature only, and the notary rejected the whole archive because of them.

### Fixed

- Find `makensis` where Chocolatey puts it, so the Windows setup executable is
  built instead of being skipped.
- Leave the CEF C++ wrapper sources out of the packages.

## [0.1.0] - 2026-11-22

### Added

- Run the browser in a CEF Views top-level window: a fixed chrome bar on top and
  one page view per tab.
- Add the chrome bar with a tab strip and an address bar, with back, forward,
  reload and home.
- Support the seven skins, the dark, light and system themes, and the compact
  density.
- Add the community chat over iroh-gossip, in a side panel that follows the
  active tab.
- Add the community reviews, opened in a reusable dedicated window.
- Add the settings overlay below the chrome.
- Handle the `fdn://` protocol and resolve the registry names before public DNS.
- Add the error pages with a retry.
- Add the Browser and Edit menus on macOS, Windows and Linux.
- Add the Linux Docker build and its headless smoke test.
- Add the CI lint job with `cargo fmt --check` and `cargo clippy -D warnings`.
- Add the packaging scripts for macOS, Linux and Windows.
- Publish the Linux preview package from CI as a prerelease, with a
  `checksums.txt` next to it.
- Add the page of this build at
  <https://free-domain-name.github.io/free-domain-browser-cef/>, and a section
  on the project home page that puts this build and the stable Tauri build side
  by side.

### Fixed

- Build the browser for Windows at all. The Windows code did not compile: it
  used the browser host trait without importing it and treated the window
  handle as a raw pointer, while it is the `HWND` wrapper around it. The
  release job went green anyway, because PowerShell does not stop on a native
  command that fails, so the packaging script now checks the exit code.
- Stop the native menu bar from freezing the browser on Windows. The menu was
  set on the window from inside the CEF callback that asked for it, which
  deadlocked the UI thread: the browser started, but it never answered on its
  DevTools port. The window procedure is taken over first and the menu is set
  by a message that the window handles in its own message loop.
- Ship the CEF runtime with the Linux and Windows packages. The archives only
  carried the browser binaries, so a user could not start them: the loader
  found no `libcef.so` and Windows found no `libcef.dll`. The packages now
  carry the runtime and its resources, the Linux package starts through a
  launcher that points the loader at it and reports the missing setuid
  sandbox, and the Debian package installs the sandbox helper as root.
- Run the macOS CI job again. The `macos-14` runner image was retired, so the
  `macos-smoke` job was cancelled before it ran a single step and the macOS
  release package was never built. Both workflows use `macos-latest` now, and
  the CEF cache key follows the runner architecture.
- Refresh the docs: the Browser and Edit menus exist on every platform, the
  Linux `.deb` and the Windows NSIS setup are built, and the test count is
  current.

[Unreleased]: https://github.com/free-domain-name/free-domain-browser-cef/compare/v0.1.5...HEAD
[0.1.5]: https://github.com/free-domain-name/free-domain-browser-cef/compare/v0.1.4...v0.1.5
[0.1.4]: https://github.com/free-domain-name/free-domain-browser-cef/compare/v0.1.3...v0.1.4
[0.1.3]: https://github.com/free-domain-name/free-domain-browser-cef/compare/v0.1.2...v0.1.3
[0.1.2]: https://github.com/free-domain-name/free-domain-browser-cef/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/free-domain-name/free-domain-browser-cef/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/free-domain-name/free-domain-browser-cef/releases/tag/v0.1.0
