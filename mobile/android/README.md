# Free Domain Browser — Android shell

A small Java app that opens registry names on an Android phone or tablet. This
is the Android counterpart of the desktop CEF browser in the repository root,
not a port of it: CEF publishes Windows, Linux and macOS binaries and no Android
build, so the phone shell uses the engine the platform already ships — the
system `WebView` — and keeps the same registry contract.

## What it does

- One `WebView` per tab, in a tab strip with a title per tab. Pages are
  top-level navigations, so `X-Frame-Options` and `frame-ancestors` do not
  apply, and no page can paint over the chrome.
- `fdn://<name>` is resolved in `free-domain-name/registry` and the tab loads the
  record's `target_url` with the path and query appended. The address bar keeps
  `fdn://name/path` while the page is served from its own origin.
- Typing a name that is not in the registry offers the claim page: the shard
  path and a prefilled "new file" link for the registry repository.
- A name that exists both in the registry and in public DNS asks once, in a
  dialog, which one to open. Everything else goes registry first, public DNS
  second, and the status line says which one answered.
- The star in the bar keeps the page the tab is showing, and pressing it again
  lets the page go. The overflow button next to it opens the two lists and the
  settings: bookmarks, the pages visited, and the start page and theme.
- Deep link for testing: `adb shell am start -n
  org.free_domain.browser/.MainActivity -e start fdn://ozkanpakdil.fdn`.

## Layout

| File | Purpose |
| --- | --- |
| `app/src/main/java/org/free_domain/browser/MainActivity.java` | the chrome: tab strip, address bar, progress, status line |
| `app/src/main/java/org/free_domain/browser/BrowserModel.java` | tabs, navigation, registry-first lookup, conflict dialog |
| `app/src/main/java/org/free_domain/browser/Tab.java` | one tab, its `WebView`, clients, URL handling |
| `app/src/main/java/org/free_domain/browser/RegistryClient.java` | shard path, fetch, TTL cache, negative cache |
| `app/src/main/java/org/free_domain/browser/RegistryRecord.java` | the four fields of a record |
| `app/src/main/java/org/free_domain/browser/RegistryException.java` | a registry that could not be read, as opposed to a miss |
| `app/src/main/java/org/free_domain/browser/HostLookup.java` | public-DNS probe used only to decide the conflict dialog |
| `app/src/main/java/org/free_domain/browser/Pages.java` | start, claim and error pages |
| `app/src/main/java/org/free_domain/browser/Library.java` | bookmarks, history and the two settings, over a `Store` the app points at `SharedPreferences` |
| `tools/library-checks/LibraryChecks.java` | the 26 checks, shared by `scripts/check-android-library.sh` and the app's `-e selftest true` |
| `app/src/main/res/` | manifest theme, adaptive icon |
| `scripts/build-android.sh` | the build: `aapt2`, `javac`, `d8`, `zipalign`, `apksigner` |

The registry layout matches `fdn-core`: four path segments, dots removed, one
character per segment, padded with `_` when the name is short. `hello.fdn`
becomes `h/e/l/l/hello.fdn.json`, fetched from

```
https://raw.githubusercontent.com/free-domain-name/registry/main/<shard>
```

The record is `{"domain", "target_url", "owner_github", "ttl"}`. A hit is cached
for `ttl` seconds (default one hour); a miss is cached for five minutes.

### Why the target URL is opened directly

On iOS the page is served inside a `WKURLSchemeHandler` and therefore keeps the
`fdn://` origin, which is opaque: some sites' cookies and CORS requests fail
there. Android has no equivalent handler that is reliable for unknown schemes —
`shouldInterceptRequest` is documented for `http(s)` and in practice does not
see `fdn://` navigations — so the shell catches the navigation in
`shouldOverrideUrlLoading`, resolves the name, and loads the target URL itself.
The page gets a normal origin, and the address bar is what keeps the name the
reader asked for.

`android:usesCleartextTraffic="true"` is set because registry targets are often
plain `http://`. That is a deliberate choice for a browser, not an oversight.

## Build

No Gradle: the app uses nothing outside the platform, so the SDK tools are
enough. You need a JDK 17 or newer and an Android SDK with `platforms;android-35`
and `build-tools;35.0.0`.

```sh
export JAVA_HOME=/path/to/jdk-17 ANDROID_HOME=/path/to/android-sdk
./scripts/build-android.sh
```

The script compiles resources with `aapt2`, compiles the sources against
`android.jar`, dexes with `d8`, aligns the archive and signs it with a debug key
it creates on first use. The result is
`mobile/android/build/free-domain-browser.apk`, which is ignored by git.

`minSdkVersion` is 29 (Android 10) and `targetSdkVersion` is 35. The package is
`org.free_domain.browser`; a hyphen is not allowed in an application id, so it
is not the iOS identifier. The theme is `android:Theme.DeviceDefault.DayNight`
with the action bar switched off (`res/values/styles.xml`), because the platform
ships a DayNight theme and a NoActionBar theme but not both in one.

## Verified

Built with the script above (SDK build-tools 35.0.0, platform android-35, JDK
17.0.21) and run on a Pixel 6 AVD with `system-images;android-35;google_apis;arm64-v8a`:

```sh
emulator -avd fdn -no-window -no-audio -no-snapshot -no-boot-anim \
  -gpu swiftshader_indirect &
adb wait-for-device
adb install -r mobile/android/build/free-domain-browser.apk
adb shell am start -n org.free_domain.browser/.MainActivity -e start fdn://ozkanpakdil.fdn
```

Debug builds log the rendered page from `Tab`'s `evaluateJavascript` callback
(title plus the first 160 characters of `document.body.innerText`), so a
headless run can be checked without a screenshot:

```sh
adb logcat -d -s FreeDomainBrowser
```

Journeys, from that log:

| Target | Rendered | Status line |
| --- | --- | --- |
| `fdn://hello.fdn` | `Example Domain \|\| This domain is for use in documentation examples …` | `WebView 124.0.6367.219 · Registry` |
| `fdn://ozkanpakdil.fdn` | `Özkan Pakdil Software Engineer \|\| Özkan Pakdil Software Engineer About Archive …` | `WebView 124.0.6367.219 · Registry` |
| `fdn://no-such-name-42.fdn` | `no-such-name-42.fdn \|\| AVAILABLE no-such-name-42.fdn is not registered anywhere.` | `WebView 124.0.6367.219 · Unregistered` |
| `example.com` | `Example Domain \|\| This domain is for use in …` | `WebView 124.0.6367.219 · Public DNS` |

The status line names the engine that answered: the shell asks the `WebView`
package for its version (`WebView.getCurrentWebViewPackage()`), so the line reads
`Free Domain Browser 0.1 · WebView 124.0.6367.219 · Registry` instead of claiming
a Chromium the device may not have.

The conflict dialog was exercised with `abc.com`, a name the registry holds and
public DNS answers, and then with `google.com` for the screenshot below (both
names are in the registry and in public DNS):

```
abc.com
This name is in the registry and also answers in public DNS. Which copy do you want?
Cancel          Public DNS          Registry
```

Choosing Registry loaded `fdn://abc.com` and the status line read `Registry`; the
page behind it was the record's target (`http://89.58.37.84:9094/`, unreachable
from the emulator, so that run ended on the error page rather than the site). Nothing about the choice is stored, so
the next visit asks again.

A link while the app is already running was delivered as well:

```sh
adb shell am start -a android.intent.action.VIEW -d fdn://hello.fdn \
  -n org.free_domain.browser/.MainActivity
```

The address bar changed to `fdn://hello.fdn` and the example page rendered. A
second tab from the `+` button showed the start page and closed with its `×`;
the tab strip kept the first tab's title.

### The three screens

The lists and the settings live in `SharedPreferences` (the file is
`/data/data/org.free_domain.browser/shared_prefs/library.xml`), one line per
page, so a torn write can only lose the row it was writing. The rules are the
iOS shell's rules -- an address is compared without the case of its scheme and
host, the newest visit is first, one row per address, a visit is renamed when
its title arrives, history stops at 500 -- and they are checked twice: on a JVM
with `./scripts/check-android-library.sh` (26 checks, no SDK needed) and inside
the app with the same code:

```sh
adb shell am start -n org.free_domain.browser/.MainActivity --ez selftest true
adb logcat -d -s FreeDomainBrowser | grep -E '\[checks\]|\[selftest\]'
```

That prints the 26 `[checks]` lines, then
`[selftest] SharedPreferences kept 1 bookmark(s) and 1 visit(s): passed` and
`[selftest] passed` -- the checks on a device, plus a round trip through the
real `SharedPreferences` file.

Each screen can be opened by a launch extra, which is how the screenshots below
were taken without a finger on the glass:

```sh
adb shell am start -n org.free_domain.browser/.MainActivity \
  --ez seedLibrary true --es show bookmarks     # or history, or settings
adb logcat -d -s FreeDomainBrowser | grep '\[ui\]'
```

The log answers with `[ui] bookmarks 2 row(s): fdn://ozkanpakdil.fdn | https://example.com`,
`[ui] history 2 row(s): https://example.com | fdn://ozkanpakdil.fdn` and
`[ui] settings 2 rows: home "" | theme system`. The whole run -- boot an AVD,
install, run the checks, open a registry name, take the three shots -- is
`./scripts/check-android-screens.sh`; it skips itself on a machine without an
emulator and a system image.

![The bookmarks list](../../docs/assets/android-bookmarks.png)
![The history list](../../docs/assets/android-history.png)
![The settings](../../docs/assets/android-settings.png)

What the screens do not offer is on the settings screen itself: per-tab cookies
are impossible because `WebView` shares one cookie jar for the whole app, and
density, custom CSS and Do Not Track have no `WebView` equivalent at all. The
theme is the one setting that has to be read before the first view, so it is
applied in `onCreate` and a change asks the activity to rebuild itself.

![A registry name in the Android shell](../../docs/assets/android-registry-name.png)
![The claim page for an unknown name](../../docs/assets/android-claim-page.png)
![The conflict dialog](../../docs/assets/android-conflict.png)

## Limits

- The APK is signed with a debug key. There is no release signing config, no
  Play listing and no update channel; `adb install -r` replaces the build in
  place as long as the key does not change.
- The engine is the system `WebView`, updated by the Play Store, not the CEF
  version this repository pins. The status line shows the version the device
  shipped, which is honest but is not the pinned engine: two phones can run two
  different Chromiums.
- The two settings are the start page and the theme. Everything the desktop
  build calls a setting -- the density, the custom CSS, Do Not Track -- has no
  `WebView` equivalent, and per-tab cookies cannot exist while one cookie jar
  serves the whole app, so the settings screen says so instead of faking them.
- The registry client is a Java copy of `fdn-core`'s rules, not the Rust crate.
  The copy is held to the same answers as the Rust and Swift clients by
  `verification/fixtures/registry-contract.txt`; run
  `./scripts/check-registry-contract.sh` after touching `RegistryLayout.java`.
