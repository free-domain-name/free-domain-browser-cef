# Free Domain Browser — CEF migration

Standalone CEF prototype. This repo is separate from `tauri-browser`; no Tauri
commits are made here.

## Current architecture

- CEF 158.0.6, Alloy runtime style (multiple BrowserViews).
- One fixed chrome BrowserView (96 px: a 32 px tab strip and a 64 px toolbar)
  above one page BrowserView. The persistent status bar of the Tauri app is
  not ported; hover and engine status appear in a transient bubble.
- Chrome bar HTML runs from a `data:` URI; internal pages (`settings`, `chat`,
  `claim`, `conflict`, `unavailable`, `error`, `newtab`) are written to
  `file://` under `free-domain-browser-cef-ui` so they have a real origin.
- Registry navigation uses `fdn-core` off the UI thread; the result is posted
  back to the CEF UI thread.
- Settings persist through the shared settings store and are re-applied to the
  chrome immediately.
- Registry pages are served through the loopback `*.localhost` proxy so
  relative links, redirects, cookies and headers behave like Tauri's `fdn://`
  protocol.

## Verified

- CEF unit tests: 38 passed.
- `fdn-core` Linux tests: 15 passed, 5 live-network ignored.
- The verification journeys in `verification/journeys`: 24 journeys, 226 steps.
  macOS runs 23 of them (218 steps, `menu` is Linux and Windows only); Linux
  and Windows run 23 (219 steps, `menu-macos` is macOS only). The macOS suite
  passes in full (`verify`); the Linux and Windows suites pass in full as well
  (`linux-build`, `windows-smoke`), on a shared runner, with the browser
  started hidden. Those jobs run when the workflow is started by hand.
- Headless Chromium checks of chrome, start page, settings and chat (including
  compact side-panel mode) with dynamic DOM assertions.
- Hidden CEF CDP checks of the settings tab, chat side panel hide/show while
  switching tabs, theme switch and native menu installation.
- Linux `.deb` assembly was verified with `dpkg-deb`, and the Windows NSIS
  script was compiled to a PE installer with `makensis` (in Docker).
- The portable packages carry the CEF runtime: the Linux container smoke test
  unpacks the tarball and starts the packaged browser, and the Windows CI job
  runs the packaged executable and checks its DevTools endpoint.
- macOS bundle build: `assets/mac/free-domain-browser-cef.icns` copied into
  `Contents/Resources`, `CFBundleIconFile`, Utilities category, copyright,
  display name, high-resolution flag and the GPL LICENSE populated. The DMG was
  created, verified (CRC32 valid) and mounted with the app inside.
- App icons ported from the Tauri project (`assets/icon.{svg,png}`, `icons/`).

The audit behind `PLAN.md`, phase 9, measured the running browser in the Linux
container and found the defects listed there — among them a toolbar that was
17 px too tall for its view and a custom CSS that the chrome never saw. Phase 9
closed them; the list stays in the plan as the record.

## Build and test

```sh
export PATH=/tmp/buildtools/cmake/data/bin:/tmp/buildtools/bin:$PATH
export CARGO_HOME=/tmp/cef-cargo-home2
cargo build
cargo test --bin free-domain-browser-cef
cargo test -p fdn-core
```

Container checks:

```sh
./scripts/test-core-docker.sh
./scripts/test-docker.sh
```

Both scripts use the Docker CLI by default (`ENGINE=docker`).

## Tauri parity audit

The reference app is the `tauri-browser` repository (read-only, a separate
checkout).

| Area | Tauri | CEF | Status |
| --- | --- | --- | --- |
| Registry lookup / resolver | sharded GitHub registry + public DNS | same `fdn-core` resolver | match |
| Registry-unavailable result | retry / continue-to-public modal | `unavailable.html` with retry and public continuation | match |
| Registry/public conflict | in-chrome modal | `conflict.html` chooser page | match (presentation differs) |
| Unregistered claim flow | steps, shard path, JSON, copy, GitHub, async recheck | same in `claim.html` | match |
| Community reviews | index counts + dedicated review window | index counts, the review page opens in the system browser (the page asks for a GitHub login, which needs a real browser) | changed on purpose |
| Tabs / history | iframe tabs with JS history (native child-webview path is dormant — `content_mode()` hard-returns `"iframe"`, so CEF's native BrowserView port is the only live native implementation) | native BrowserView per tab with CEF history | match |
| Reopen tab / numeric tab keys | — (Tauri has neither) | Cmd+Shift+T reopen, Cmd/Ctrl+1..9 keys | CEF ahead |
| Shortcuts | native menu + chrome keys | chrome keys + content KeyboardHandler (`Cmd/Ctrl+[ ]`, `Alt+←/→`, `Ctrl+Tab`, `Cmd/Ctrl+1..9`) | match |
| Start page | themed inline page, resolver-routed samples | themed `newtab.html`, resolver-routed samples | match |
| Status/progress | statusbar pill + URL + mode, progress bar | transient bottom-left status bubble (hover target / engine status / toasts, auto-hides) and progress bar — persistent bar deliberately removed, modern-browser style | intentional divergence |
| Theme | system/light/dark across chrome and pages | system/light/dark across chrome and internal pages | match |
| Density | comfortable/compact across chrome | comfortable/compact chrome and compact internal-page spacing | match |
| Built-in skins | seven skins across chrome/pages | none: one Material theme (light and dark) for the chrome and the internal pages | dropped, on purpose |
| Custom CSS | 24k chrome CSS editor | 24k chrome CSS editor | match |
| Settings | in-chrome overlay, instant apply | fixed overlay below the chrome, instant apply, close/Escape | match |
| Application menu | native OS Browser/Edit menu | native app/Browser/Edit menu on macOS and Windows, a menu window on Linux (CEF draws its own X11 window there), plus the overflow fallback | match |
| External open | resolves registry target / public URL | resolves and opens registry target / public URL | match |
| Popup -> tab | new tab through resolver | `on_before_popup` creates a tab through the resolver | match |
| Downloads | no handler | automatic `~/Downloads` save with progress | CEF ahead |
| Registry proxy | redirects, header stripping, HTML rewrite, cookies | same, with COOP/COEP/CSP/XFO stripping | match |
| Chat backend | iroh gossip, signed profile cards, per-tab enable | same transport/protocol, per-tab enable, profile cooldown | match |
| Chat UI | side panel with profile view, ignore list, clear data | 390 px side panel with compact drawer, profile view, ignore list, clear data, age gate | match |
| App icon / bundle metadata | full icon set + category/description/license | full icon set; macOS category/copyright/display/high-res/icon metadata; Windows icon+version resources; Linux desktop entry; bundled LICENSE | match |
| Review window | dedicated window | the system browser (the review page needs the GitHub login) | changed on purpose |
| Mobile (Android/iOS) | supported | separate WebView shells under `mobile/`, outside the CEF prototype | shipped separately |
| Installers / release CI | DMG/MSI/NSIS/AppImage/deb | verified macOS `.app` zip + DMG, portable Linux tar.gz + `.deb` + AppImage, portable Windows zip + NSIS setup + MSI; tagged CI workflow builds all three | match (the AppImage and the MSI are built by the CI on the platform they belong to) |

## Remaining work

- The heavy CI jobs (`linux-build`, `verify`, `windows-smoke`) run only when
  the workflow is started by hand. The release workflow does run the journeys
  itself, against the build it is about to publish, so a tag cannot reach the
  release page without the suites. A step still fails now and then when the
  runner is busy enough that the chrome has not drawn the state the step
  reads, so a red run is worth reading before it is believed.
- The chat lobby is a deployment outside this repository. The app ships
  pointing at `chat.vitrn.com:28443` and joins its `fdn:general:v1` room; the
  panel says so where it names the room and says when the lobby does not
  answer. Rebuilding that deployment is not something this repository can do.
- Installers are the portable archives, a Linux `.deb`, a Linux AppImage, a
  Windows NSIS setup and a Windows MSI. The AppImage and the MSI have their
  recipes in the repository (`scripts/package-appimage.sh`,
  `scripts/package-msi.py`) and are built by the CI on the platform they belong
  to.
- The Windows runtime runs in CI: the job packages the browser, starts the
  packaged executable and checks its DevTools endpoint, and the Linux container
  build does the same with the tarball.
- The macOS build is signed with the Developer ID and notarized by Apple, both
  in the release workflow and in `scripts/sign-release.sh`; the nested
  libraries of the Chromium framework are signed as well, because the notary
  rejects an archive whose nested code carries only a linker signature. The
  Linux and Windows builds stay unsigned.
- Mobile targets are outside the CEF desktop prototype; CEF is a desktop
  embedding. The Android and iOS shells therefore live in `mobile/android/` and
  `mobile/ios/`, use the platform WebView, and share the registry contract
  rather than any code with the CEF build.
