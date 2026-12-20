# The record of the port

Phases 0 to 9 of the port from the Tauri app, moved here from
[PLAN.md](PLAN.md) unchanged. They are finished: every item is closed and the
proof is in the verification suites and in [CHANGELOG.md](CHANGELOG.md). The
live part of the plan -- Phase 10, the phone shells, and the gates that stay
true -- is in [PLAN.md](PLAN.md).

Nothing below was rewritten on the way here. Where a phase names a file, a
count or a decision, that is the state it was in when it was closed, so a
number of steps or journeys in the text of these phases is the number of that
day; the counts that matter now are in [PLAN.md](PLAN.md) and
[MIGRATION.md](MIGRATION.md).

## Phase 0 — stable dev loop (done)

- [x] `cargo run` launches the `.app` bundle in the same terminal.
- [x] Ctrl-C kills browser + helper process group.
- [x] Hidden launch: `cargo run -- --initial-show-state=hidden`.
- [x] Document `CEF_PATH` / CMake setup.
- [x] Add a hidden CEF smoke script that fails if the process exits early.
- [x] Capture browser `stderr` to a log file while hidden for CI diagnostics.

## Phase 1 — CEF IPC bridge

Replace the synthetic `fdb.invalid` navigation hack with a typed bridge.

- [x] Browser command channel from chrome HTML (console-message transport; a
  `cefQuery` router can replace it later without changing command payloads).
- [x] Commands: `navigate`, `open_settings`, `open_chat`, `save_settings`,
  `back`, `forward`, `reload`, `home`.
- [x] `new_tab`, `close_tab`, `select_tab` with uid-based routing.
- [x] Keep `on_before_browse` only as a fallback for old links.
- [x] Ignore bridge traffic from page frames (chrome browser id or chrome page
  URL is required).
- Tests: settings round-trip unit tests; hidden CDP smoke verified `navigate`,
  `settings`, `save_settings`, `reload`, and the `newTab`/`closeTab` UI path.

## Phase 2 — chrome UI

- [x] Custom lightweight chrome: tab strip, address bar, back/forward/reload,
  security indicator, settings/chat buttons.
- [x] Tab titles and address bar sync from content page events.
- [x] Tab close/new/select and Cmd/Ctrl-T/W, Ctrl-Tab, Cmd-L/R.
- [x] Real new-tab page with search and shortcuts.
- [x] Ported Tauri toolbar controls, density and custom CSS.
- [x] Appearance: one Material theme (light and dark) and the compact density.
- Acceptance: hidden CDP verified title + URL updates and tab rendering.

## Phase 3 — independent dynamic tabs

- [x] Rust tab model: uid + browser id, url/title in chrome.
- [x] One content BrowserView per open tab, created on demand.
- [x] Chrome IPC for new/close/select; active uid state.
- [x] Preserve page state/history when switching; close removes the view and
  releases the browser.
- [x] New-tab page and tab titles from `on_title_change`.
- [x] Keyboard shortcuts (Cmd/Ctrl-T/W, Ctrl-Tab, Cmd/Ctrl-1..9).
- [x] Replace the precreated eight-view pool with dynamic create/destroy so tab
  count is unbounded.
- Tests: hidden CEF smoke verifies DevTools targets; CDP exercises the real
  `newTab`/`closeTab` UI path and confirms the target appears/disappears and
  chrome stays fixed.

## Phase 4 — registry navigation

- [x] Conflict picker and unregistered claim pages.
- [x] Conflict choice routes registry/public target.
- [x] Address bar keeps the typed registry name on internal pages.
- [x] `fdn://` link interception / persistent free-domain address in the address bar.
- [x] Remember registry/public choices per session (in-process map).
- [x] Error pages with retry; registry-unavailable page with retry/continue-public.

## Phase 5 — settings in Rust

- [x] JSON settings store (`home`, `cookies`, `dnt`) with sandbox-safe fallback.
- [x] `save_settings` bridge command; settings page loads values from the store
  through query parameters.
- [x] All fields live on the store: the appearance fields hydrate from query
  parameters and save back through the bridge.
- [x] Apply appearance settings to the chrome UI; cookies/DNT are applied per
  request.
- [x] Settings drive the loopback proxy cookie/DNT behavior (the proxy always
  forwards same-origin `Cookie`; third-party blocking is enforced once in the
  CEF request handler. There is no proxy HTTP cache; only the registry request
  cache is cleared).
- Tests: round-trip save/load; empty home falls back to default.

## Phase 6 — chat (ported client)

- [x] Functional local chat UI: send, session-only in-memory message history
  (200-message ring, matching Tauri; no per-room localStorage history).
- [x] Port `chat/{config,identity,protocol,policy,room,settings,transport}.rs`
  and the iroh transport into `src/chat` with a UI-free event sink.
- [x] Chat page uses `fdbchat:` commands (`snapshot`, `confirm_age`, `enable`,
  `send`, `nickname`, ignore) and polls snapshots.
- [x] Two-client test over the public relay with a headless gossip peer:
  both clients saw presence and exchanged messages in each direction.
- [x] A production `fdn-chatd` lobby deployment — it runs outside this
  repository, and the chat journey joins it whenever the suite runs.

## Phase 7 — packaging and release (partial)

- [x] `scripts/package-release.sh` builds an ad-hoc-signed release `.app` zip;
  verified launch + 147 MB zip.
- [x] Release build path for app + helper (`--release`).
- [x] Bundle locales/`cef.pak`/`icudtl.dat` (provided by the CEF framework; verified in the app bundle).
- [x] Code-sign app + helpers with a stable identity via `scripts/sign-release.sh`;
  verified with `Developer ID Application: Ozkan Pakdil (TA5X5C9T57)`, and the
  signed zip was rewritten. The nested libraries of the Chromium framework are
  signed as well, because the notary rejects an archive whose nested code
  carries only a linker signature.
  Debug/release bundles are ad-hoc signed after assembly so macOS does not kill
  them with an invalid signature.
- [x] Notarize the signed build with Apple and staple the ticket; verified with
  `spctl --assess`: "accepted, source=Notarized Developer ID". The release
  workflow repeats the whole chain from the repository secrets.
- [x] Hardened-runtime sandbox entitlements (`assets/entitlements.mac.plist`).
- [x] CI smoke workflow (`.github/workflows/ci.yml`).

## Phase 8 — final QA

- [x] `cargo test -p fdn-core` (host run; Docker/Podman script remains available).
- [x] `cargo test --bin free-domain-browser-cef`.
- [x] Hidden CEF smoke; no leaked processes.
- [x] Navigation, dynamic tabs, and settings persistence verified through the
  hidden CEF harness and the journeys.
- [x] Ad-hoc-signed release bundle launches hidden and serves DevTools.
- [x] Chat two-client local validation (presence + bidirectional messages).
- [x] The defects and gaps of Phase 9 — closed in the list below.

## Phase 9 — closing the gaps the audit found

Every item below was found by reading the code and by measuring the running
browser in the Linux container. The measurements are in brackets.

### What Phase 9 changed

| item | the change | the proof |
| --- | --- | --- |
| 9.1.1 | the chrome view is 96 px, the height of the strip and the toolbar in one place | `chrome-layout` |
| 9.1.2 | the custom CSS is injected after the kit, and the kit's theme block no longer out-specifies `:root` | `custom-css` |
| 9.1.3 | the Home button goes to the home page of the settings | `home` |
| 9.1.4 | on macOS F10 reaches the page instead of being swallowed | macOS only, not re-run |
| 9.1.5 | the indicator says what the page really is | `chrome-layout` |
| 9.1.6 | the reload button stops the page while it loads | `chrome-layout` |
| 9.2.1 | one density for the chrome and the pages | `density` |
| 9.2.2 | the custom CSS is part of the bootstrap of every internal page | `custom-css` |
| 9.2.3 | the settings live in the config folder of the platform | `cargo test` |
| 9.2.4 | the settings are kept in memory and watched for changes | `cargo test` |
| 9.2.5 | a hand-edited settings file goes through the same check | `cargo test` |
| 9.2.6 | both paths send `DNT` and `Sec-GPC` | `cargo test` |
| 9.2.7 | the chat lobby is a deployment, not a code change, and the panel says so | `chat`, live at `chat.vitrn.com:28443` |
| 9.2.8 | the installer carries the version of the build | Windows only |
| 9.2.9 | the macOS menu has the chat | macOS only |
| 9.2.10 | the address bar shows the title, the strip counts the tabs | `site`, `home` |
| 9.3.1 | a popup becomes a tab, and the address travels with it | `site` |
| 9.3.2 | the start page and the home page go through the resolver | `home` |
| 9.3.3 | the resolver keeps the port of an address | `cargo test` |
| 9.3.4 | only the main frame may show the error page | `cargo test` |
| 9.3.5 | the system browser gets the address that works without the app | `conflict` |
| 9.3.6 | a download lands in the downloads folder of the platform | `site` |
| 9.3.7 | "Try again" forgets the old pick and asks again | `unavailable` |
| 9.4 | the tabs have icons, the strip counts them and keeps the selected one in sight; the MSI and the AppImage have their recipes | `site`, CI |
| 9.5 | the journeys reach the registry that cannot be reached, the downloads, the popup, a real key, the density, the external button and the chat panel | `unavailable`, `site`, `keyboard`, `density`, `external`, `chat-panel` |
| 9.6 | the dead code is gone, the resolver is shared so its memory works | `cargo build` |

### 9.1 Defects a user can see (do these first)

**9.1.1 The toolbar is cut off.** The chrome view is 79 px tall
(`src/shared/simple_app.rs:8`, `src/shared/simple_handler/mod.rs:153`), but the
chrome draws a 32 px tab strip and a 64 px toolbar
(`assets/chrome.html:4`, `assets/chrome.html:12`) — 96 px in total.
[Measured: the view is 79 px, the toolbar's bottom edge is at 96 px, so 17 px
of the toolbar, including the bottom of the Go button, is clipped.] Fix: make
`CHROME_HEIGHT` 96 and keep the two heights in one place, so the chrome and the
view cannot drift apart again. Acceptance: a journey that reads
`document.querySelector('.toolbar').getBoundingClientRect().bottom` and
compares it with `window.innerHeight`.

**9.1.2 The custom CSS does not reach the chrome.** The settings promise
`:root{--accent:#ff6600}` in the placeholder (`assets/settings.html:33`), but
the shared kit is injected at `</head>` (`src/shared/simple_app.rs:471-475`),
which is *after* the custom CSS `<style>` (`assets/chrome.html:29`), so at the
same specificity the kit wins. [Measured: after saving
`:root{--accent:#ff6600}`, the computed `--accent` of the chrome is still
`#2563eb`.] The internal pages inject the custom CSS after the kit, so it works
there — the two behave differently. Fix: inject the custom CSS after the kit on
the chrome as well, and say in the settings that it reaches the internal pages
too (it already does). Acceptance: a journey that saves a custom CSS and reads
the computed `--accent` of the chrome.

**9.1.3 The Home button ignores the home setting.** The setting is read only at
startup (`src/shared/simple_app.rs:439-448`); the Home button always loads the
start page (`src/shared/simple_handler/mod.rs:1825-1836`). [Measured: with
`home` set to `http://example.com`, the Home button still opened the start
page.] The settings page calls it "Home page" and does not say it only affects
the start. Fix: either make the Home button go to the configured home, or
rename the setting to "Start page" and say so. The first is what a user
expects. Acceptance: a journey that sets the home page, presses Home and
checks the address.

**9.1.4 F10 is a dead key in a content page on macOS.** The native key handler
swallows F10 (`src/shared/simple_handler/mod.rs:1996-1999`) and calls
`open_menu_window()`, whose body is empty outside Linux and Windows
(`src/shared/simple_handler/mod.rs:84-93`). The chrome's own F10 works
everywhere (it goes through the page to a native popup), so the key works in
the chrome and does nothing in the page. Fix: on macOS let the key through
instead of consuming it, or open the native menu bar from it.

**9.1.5 The security indicator lies.** The icon is only updated for http(s)
URLs (`src/shared/simple_handler/mod.rs:564`), so it keeps the last page's
state on the internal pages, and its label always says "Secure connection"
(`assets/chrome.html:37`) even when the icon warns about http. Fix: show a
neutral state for the internal pages and correct the label.

**9.1.6 The reload button turns into a stop button but still reloads.** The
glyph changes while the page loads (`assets/chrome.html:263`) but the command
is always `reload` (`assets/chrome.html:280`), and no stop command exists. Fix:
add a `stop` bridge command, or drop the stop glyph.

### 9.2 Features that are half done

**9.2.1 The density is implemented twice.** The chrome uses its own
`body.compact` rules (`assets/chrome.html:26`) and never sets `data-density`,
so the shared kit's density block (`assets/ui-kit.css:166-180`) never reaches
it. [Measured: with the compact density, the tab strip is 26 px instead of
32 px, but the font size stays 13 px in both densities.] Fix: let the chrome
use the shared kit's density, so the text shrinks as well.

**9.2.2 The custom CSS is missing from newly created internal pages.** The
page bootstrap carries the theme and the density but not the custom CSS
(`src/shared/simple_handler/mod.rs:192`); it only reaches an open page through
the live script after a save (`src/shared/simple_handler/mod.rs:211-221`). A
new tab or a reloaded settings tab is therefore without it. Fix: put the
custom CSS into the bootstrap as well.

**9.2.3 The settings live in the macOS folder on every platform.**
`src/settings.rs:72-75` joins `Library/Application Support` under `$HOME`, so
Linux and Windows users get a stray `~` directory. Fix: use the platform's
own config directory.

**9.2.4 The settings are read from disk on every request.**
`src/shared/simple_handler/mod.rs:2127,2186` and `src/proxy.rs:365` read and
parse the file per resource request. Fix: keep the settings in memory and
watch the file for changes.

**9.2.5 A hand-edited settings file is not validated.** The save path clamps
the theme and the density (`src/settings.rs:40-58`), but the load path does
not (`src/settings.rs:79-84`), so `theme: "neon"` is applied as it is. Fix:
run the loaded values through the same check.

**9.2.6 The privacy headers differ on the two paths.** The CEF path sends
`DNT: 1` and `Sec-GPC: 1` (`src/shared/simple_handler/mod.rs:2129-2135`), the
proxy path only `DNT: 1` (`src/proxy.rs:365-367`). Fix: send the same
headers on both.

**9.2.7 The chat has one room and no room list.** `EVENT_ROOMS` is declared
but never emitted (`src/chat/mod.rs:113`), the page hard-codes "# general"
(`assets/chat.html:63`), and `ask_before_joining_site_rooms` is a dead field
(`src/chat/settings.rs:23`). The lobby itself is a compiled-in plain-HTTP
relay (`src/chat/config.rs:19-24`) that this repository never deploys, so the
chat only works while that relay answers. Fix: either build the room list and
let the user pick, or take the single room out of the interface and say that
the lobby is a deployment that has to exist.

**9.2.8 The age gate races.** The page sends `confirm_age` and `enable` as
two tasks 150 ms apart (`assets/chat.html:233`) on a runtime with two workers
(`src/chat/mod.rs:37-46`), so `enable` can arrive before the age is stored
and fail. Fix: make the confirmation and the enabling one task.

**9.2.9 The Windows installer still says 0.1.0.**
`assets/windows/installer.nsi:38` hard-codes the version while `Cargo.toml`
says 0.1.2. Fix: take it from the manifest, as the Linux package does.

**9.2.10 The macOS menu bar has no chat entry.** The macOS menu registers only
the settings (`src/mac/mod.rs:96-99`), while the other platforms' menus have a
chat entry (`src/menu.rs:118`). Fix: add it.

### 9.3 Paths that can lose a navigation

**9.3.1 A popup can lose its navigation.** The popup handler asks the chrome
for a tab before CEF has given the browser its id, and the resolved URL is then
dropped (`src/shared/simple_handler/mod.rs:726-732,1176-1188,3016-3029`).
Fix: hold the URL until the browser is ready. Acceptance: a journey that opens
a `window.open` and checks that the new tab shows the page.

**9.3.2 A bare name can skip the resolver.** The startup page and the home URL
are loaded directly (`src/shared/simple_app.rs:435-458`), `open_tab` loads its
URL directly (`src/shared/simple_handler/mod.rs:2461`), and the resolver's own
error is discarded (`src/shared/simple_handler/mod.rs:2684`), which lets a
`javascript:` URL reach `load_url`. Fix: send the startup and home URLs
through the resolver as well, and refuse a URL the resolver rejects.

**9.3.3 The resolver drops the port.** `example.com:8080` becomes
`https://example.com/` (`core/src/resolver.rs:241-249`). Fix: keep the port.

**9.3.4 A failed subresource writes the error page.** `on_load_error` does not
check for the main frame (`src/shared/simple_handler/mod.rs:1369-1374`), so a
missing image can replace the page with the error page. Fix: only the main
frame.

**9.3.5 The external button can hand out a loopback address.** The remembered
choice stores the proxy URL (`src/shared/simple_handler/mod.rs:1398`), and the
external command prefers it (`src/shared/simple_handler/mod.rs:2539-2545`), so
the system browser gets `http://<name>.localhost:<port>/` — which only works
while the app runs. Fix: store the public address for the external command.

**9.3.6 A download lands in the wrong place on Windows.** The path is built
from `$HOME` (`src/shared/simple_handler/mod.rs:1698-1704`), which is normally
not set there. Fix: use the known folder.

**9.3.7 The remembered choice can cut the unavailable page short.** The choice
is checked before the resolver (`src/shared/simple_handler/mod.rs:2632`), so
the "Try again" of the unavailable page can be a no-op. Fix: the retry clears
the choice.

### 9.4 Features that are missing

- [x] Per-tab favicons (the browser fetches the icon and hands it to the
  chrome as a picture: the chrome bar has no address of its own, so it
  cannot load an image by itself).
- [x] A tab count, and a scroll-into-view for the selected tab when the strip
  overflows.
- [x] The page title in the address bar (the address stays in the tooltip and
  comes back when the field is focused).
- [x] The MSI and AppImage installers. `scripts/package-msi.py` turns the
  portable Windows tree into a WiX source and builds the package with the WiX
  tool; `scripts/package-appimage.sh` assembles an AppDir out of the portable
  Linux tree and turns it into an AppImage with appimagetool. Both run in the
  release workflow, and the MSI in the Windows job of the CI, so the packages
  are built on the platform they belong to. The recipes are proved here; the
  artifacts themselves are built on Linux and on Windows.
- [x] A production `fdn-chatd` lobby. The lobby runs as a deployment outside
  this repository at `chat.vitrn.com:28443`, and the app joins its `fdn:general:v1`
  room through the defaults in `src/chat/config.rs` — the `chat` journey rides
  that live deployment with no override. When the lobby does not answer, the
  panel says so and stays offline rather than pretending.

### 9.5 What the journeys do not reach yet

The list is closed by the journeys that came with the fixes:

- [x] The unavailable page — the app can be pointed at another registry base
  (`FDB_REGISTRY_BASE`), and the journey points it at an address that cannot
  be reached (`unavailable`).
- [x] The external open button (`external`).
- [x] The downloads — the journeys serve a real file and the browser says
  where it went (`site`).
- [x] The popup to tab (`site`).
- [x] The native keyboard path of a content page — the journey sends a real
  key to the page (`keyboard`).
- [x] The density and the custom CSS (`density`, `custom-css`).
- [x] The chat's own features: the nickname, the profile, the ignore list and
  the clear button (`chat-panel`). Sending a message still needs a lobby.

### 9.6 Dead code to remove or wire up

The list, and what became of it:

- [x] `src/chat/mod.rs:113` (`EVENT_ROOMS`) — gone.
- [x] `src/chat/mod.rs:363` (`panel_enabled`) — gone, with the assignment to
  it; the field was written and never read.
- [x] `src/chat/settings.rs:23` (`ask_before_joining_site_rooms`) — gone.
- [x] `src/chat/transport.rs:72` (`node_id`) — gone; the endpoint it read is
  kept alive by the router, so the field went with it.
- [x] `src/chat/identity.rs:79` (`rotate`) — gone; nothing rotates the key.
- [x] `src/chat/policy.rs:76` (`ignored`) — gone; the ignore list is read
  from the snapshot.
- [x] `src/chat/room.rs:9` (`LOBBY_ROOM`) — one name for the lobby room: the
  module now uses the constant of the configuration.
- [x] `core/src/registry.rs:159` (`RegistryClient::cached`) — gone.
- [x] The resolver's own decision memory — **wired up**: the browser now
  shares one resolver, so what the user picked for a name is remembered
  between the navigations. Before, a fresh resolver was built for every
  navigation and forgot everything.
- [x] `src/chat/mod.rs:258` (`active_tab`), `:731` (`set_active_tab`),
  `src/chat/protocol.rs:48` (`reply_to`), `core/src/lib.rs:6` — **kept**: they
  are read (the active tab of the chat, the reply of a message, the public
  names of the library).
