# Free Domain Browser — CEF prototype

Standalone CEF (Chromium Embedded Framework) browser prototype. This is a new
repository; the Tauri application is not modified.

Current state: macOS CEF window with a fixed HTML chrome bar in a top
`BrowserView` and the page in a second `BrowserView`. Yahoo loads top-level, so
there is no `X-Frame-Options` block and the page cannot paint over the chrome.

Implemented: dynamic tabs with titles, the icon of the site, closing and
shortcuts, a tab count, a popup that becomes a tab, the title of the page in the
address bar, back/forward/reload/stop/home, a security indicator that says what
the page really is, new-tab page, settings persistence in Rust (in the config
folder of the platform, held in memory and checked when they are read),
registry conflict/claim pages with a per-session choice memory, `fdn://` link
handling, retry error pages, downloads that land in the downloads folder of the
platform, bookmarks and a history list, and a local chat UI. Settings
opens in a tab of its own, chat as a 390 px side panel that follows the active
tab (with a compact drawer), and the community reviews open in the system
browser, where the review page can ask for a GitHub login.
The star in the toolbar keeps the page on screen (Cmd/Ctrl+D), and
Cmd/Ctrl+Shift+O and Cmd/Ctrl+Y open the bookmarks and the history in a tab of
their own, where a row is a link, a x drops one row and Clear empties the
history. Both lists are `library.json` in the same folder as `settings.json`
(or beside the settings file `FDB_SETTINGS_PATH` names, which is how the
verification runs keep their own); the address kept is the one the tab shows,
so a registry name is kept at the target it resolved to rather than as
`fdn://name`, and a list tab shows the lists as of the moment it was opened
until it is reloaded.
The Material light and dark theme, the compact density and your own CSS are
applied to the chrome and the internal pages; the Browser and Edit menus exist
on every platform:
a native menu bar on macOS and Windows, and a menu window on Linux, where CEF
draws its own X11 window and cannot host a native one. Press F10 or Alt+F to
open it. The chat page talks to the ported iroh service. The production relay
and the lobby key are compiled in, so the community chat works out of the box;
set `FDN_CHAT_LOBBY_ID` (and optionally `FDN_CHAT_RELAY_URL`), or write
`<app-config-dir>/chat-bootstrap.json`, to point it at another lobby. The room
and the relay belong to that lobby, which is a deployment of its own and not
part of this repository; the chat panel says so where it names the room.
The Linux `.deb`, the Windows NSIS setup, the AppImage and the MSI are all
produced by the packaging scripts, the last two by the CI on the platform
they belong to. The macOS build is signed with the Developer ID and notarized
by Apple. The chat
transport/protocol has been validated locally with two browser instances and a
headless gossip peer over the public relay.

## Links

- Project site: <https://free-domain-name.github.io/>
- This build's page: <https://free-domain-name.github.io/free-domain-browser-cef/>
- The Tauri build's page, the one that came first: <https://free-domain-name.github.io/tauri-browser/>
- Changelog: [CHANGELOG.md](CHANGELOG.md)

## Preview build

CI publishes portable preview builds as a GitHub prerelease:
<https://github.com/free-domain-name/free-domain-browser-cef/releases>

Install the portable build in one command:

```sh
curl -fsSL https://free-domain-name.github.io/install.sh | sh
```

On Windows:

```powershell
irm https://free-domain-name.github.io/install.ps1 | iex
```

The script finds the newest release, checks its SHA-256 against
`checksums.txt` and unpacks it into your home directory. Nothing is written
outside it and nothing needs root. Set `FDB_VERSION=v0.1.5` to pin a release.

Pushing a `v*` tag builds the browser for macOS, Linux and Windows and
publishes the archives with a `checksums.txt`. The macOS build is signed with
the Developer ID and notarized by Apple, so it opens without the extra
confirmation; the Linux and Windows builds are unsigned and may still ask you
to confirm the first launch. The releases are
[v0.1.5](https://github.com/free-domain-name/free-domain-browser-cef/releases/tag/v0.1.5) — CEF 158.0.6, and the Android shell in the notes —
[v0.1.4](https://github.com/free-domain-name/free-domain-browser-cef/releases/tag/v0.1.4) — CEF 158.0.6,
[v0.1.3](https://github.com/free-domain-name/free-domain-browser-cef/releases/tag/v0.1.3),
[v0.1.2](https://github.com/free-domain-name/free-domain-browser-cef/releases/tag/v0.1.2),
[v0.1.1](https://github.com/free-domain-name/free-domain-browser-cef/releases/tag/v0.1.1)
and
[v0.1.0](https://github.com/free-domain-name/free-domain-browser-cef/releases/tag/v0.1.0).

The Tauri build is the earlier one, and it is the one with installers:
<https://github.com/free-domain-name/tauri-browser/releases>

## Verification

The journeys in `verification/journeys` are the written-down version of what
the browser must do, and the runner checks them against the real build:

```sh
scripts/verify.sh                # every journey
scripts/verify.sh first-launch   # one journey
```

It starts the actual application binary, drives the running window through
the DevTools protocol and looks at what is really there. No mock browser and
no fake network. The whole suite takes about half a minute. The same
journeys run in CI, where the browser starts hidden because the runner has
no screen.

The journeys run against every platform:

```sh
scripts/verify.sh                # macOS, on the build of this tree
scripts/verify-linux.sh          # Linux, inside the container of Dockerfile.linux
pwsh scripts/verify-windows.ps1  # Windows, against the packaged build
```

See [verification/README.md](verification/README.md) for the format of a
journey and for the list of what is covered.

The three registry clients -- the Rust core, the Java Android shell and the
Swift iOS shell -- are held to one answer by a shared fixture:

```sh
scripts/check-registry-contract.sh   # runs the halves whose toolchain is here
```

### The pictures of the page

The page of the project shows the browser itself, and the pictures are
photographs of the running build, not drawings. They are taken on a virtual
display:

```sh
Xvfb :99 -screen 0 1400x900x24 &
DISPLAY=:99 scripts/capture-screens.mjs   # every picture
DISPLAY=:99 scripts/capture-screens.mjs page-dark   # one picture
```

The script starts the real browser with the theme it needs, opens the page it
should show, photographs the window and writes the pictures to `docs/assets`.

## Mobile

CEF has no Android or iOS build, so the phone shells cannot be CEF. They use
the WebView the platform ships and the same registry contract as `fdn-core`.
The iOS shell lives in [`mobile/ios/`](mobile/ios/README.md): SwiftUI, one
`WKWebView` per tab, and a `WKURLSchemeHandler` for `fdn://`. The Android shell
lives in [`mobile/android/`](mobile/android/README.md): Java, one `WebView` per
tab, built with the SDK tools and no Gradle. How to build either one, install
it on a phone and use it is on the site:
<https://free-domain-name.github.io/free-domain-browser-cef/mobile/> and
<https://free-domain-name.github.io/free-domain-browser-cef/mobile/android/>.

## Requirements

- macOS, x86_64 Linux, or Windows
- CMake + Ninja on `PATH`
- platform toolchain: Xcode Command Line Tools (macOS), GCC/GTK3/NSS (Linux),
  or Visual Studio C++ build tools (Windows)

CEF itself is downloaded automatically. The first build fetches the pinned
158.0.6 distribution into `./cef-binary` and caches it for later targets.
To use an existing distribution instead:

```sh
CEF_PATH=/path/to/cef_binary_158.0.6_linux64 cargo run
```

## Build and run

```sh
cargo run
```

`cargo run` targets `bundle`. On macOS it builds and launches the `.app`
(this is required for CEF's framework/ICU lookup); on Linux and Windows it
builds `target/bootstrap/debug/` and launches the executable directly. Logs
stream to the terminal. `./scripts/run.sh` does the same with Linux
`LD_LIBRARY_PATH` setup, `scripts/run.ps1` is its PowerShell equivalent, and
`./scripts/build.sh` builds without launching.

No window (for CI/screenshot work; macOS only):

```sh
cargo run -- --initial-show-state=hidden
```

Build and smoke-test the Linux build in a container, without a Linux
machine:

```sh
docker build -f Dockerfile.linux -t fdb-cef-linux .
docker run --rm --shm-size=1g fdb-cef-linux
```

The image builds the browser, the helper and the packaging binary, then runs
the browser on a virtual display and checks that it opens its page and its
chrome bar. The same steps run in the CI workflow, together with the
verification journeys.

Hidden smoke test (launches, checks DevTools/targets, kills the app):

```sh
./scripts/smoke-hidden.sh
```

For parallel instances, give each process its own `FDB_CACHE_DIR`,
`FDB_SETTINGS_PATH`, `FDN_CHAT_CONFIG_DIR` and `--remote-debugging-port`.

Build without launching:

```sh
cargo run --bin bundle -- --build-only
```

Package a release `.app` zip (macOS). The bundle step signs the app, its
helpers, and the embedded framework so macOS will launch it locally. An
optional DMG is created when `hdiutil` is available:

```sh
./scripts/package-release.sh
```

To sign it with your own Developer ID and send it to the notary:

```sh
./scripts/sign-release.sh 'Developer ID Application: Example (TEAMID)'
xcrun notarytool submit target/FreeDomainBrowser-CEF.zip \
  --key <AuthKey.p8> --key-id <KEY_ID> --issuer <ISSUER_ID> --wait
xcrun stapler staple target/bundle/free-domain-browser-cef.app
```

The release workflow does all of this on its own when the repository holds the
`APPLE_CERTIFICATE_P12`, `APPLE_CERTIFICATE_PASSWORD`, `APPLE_API_KEY`,
`APPLE_API_KEY_ID` and `APPLE_API_ISSUER` secrets. Before it packages anything
it runs the verification journeys against the build each platform is about to
publish, so a tag that fails a journey creates no release.

Portable Linux and Windows archives can be built on their native platforms:

```sh
./scripts/package-linux.sh      # tar.gz, plus .deb when dpkg-deb is available
./scripts/package-windows.ps1  # zip, plus NSIS setup.exe when makensis exists
```

Both packages carry the CEF runtime next to the browser, so they start without
any other file. The Linux package starts through a launcher that points the
loader at that runtime; a tarball cannot ship the setuid sandbox helper as
root, so the launcher says so and runs without the sandbox until the helper is
installed. The Debian package installs the helper as root and keeps the
sandbox.

The two native installers come on top of the portable packages, each on the
platform it belongs to:

```sh
./scripts/package-appimage.sh   # AppImage, needs appimagetool (Linux)
python3 scripts/package-msi.py  # MSI, needs the WiX tool (Windows)
```

Tagged `v*` pushes run `.github/workflows/release.yml`, which builds those
portable archives, a Linux `.deb`, a Linux AppImage, a Windows NSIS setup and
a Windows MSI, and attaches them to the GitHub release. The macOS build is
signed with the Developer ID and notarized when the Apple secrets are
configured; the Linux and Windows packages are not signed.

The `ci` workflow does not run on every push. It runs when it is started by
hand from the Actions tab, and once a week on the cheap gates (the formatting,
the clippy, the unit tests and the pages). The heavy jobs — the Linux image
with the verification journeys, the macOS build and the Windows package —
only run on a manual start, so the GitHub runners are not spent on every
commit.

The Developer ID signature needs the hardened-runtime JIT/library entitlements,
so the script signs the nested libraries and the helpers first, then the
framework, then the app, and rewrites the zip. Notarization is a separate step
that needs Apple credentials; the workflow runs it with an App Store Connect API
key when the repository holds the secrets listed above.

On macOS, always launch through `cargo run`/the bundle: the raw binary cannot
load CEF's ICU outside the `.app`. On Linux/Windows the binary is self-contained
once CEF runtime files have been copied next to it.

