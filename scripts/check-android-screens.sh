#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Proves the Android shell's three screens on a real device image: it boots an
# emulator, installs the apk, runs the library checks inside the app, opens a
# registry name, and takes a screenshot of bookmarks, history and settings.
#
#   ./scripts/check-android-screens.sh [--keep]
#
# It needs an SDK with emulator and a system image (system-images;android-35;
# google_apis;arm64-v8a). Without those it says so and exits 0, the way the
# other checks in this directory treat a machine that cannot run them.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

SDK=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
EMULATOR="$SDK/emulator/emulator"
ADB="$SDK/platform-tools/adb"
AVDMANAGER="$SDK/cmdline-tools/latest/bin/avdmanager"
IMAGE="system-images;android-35;google_apis;arm64-v8a"

for tool in "$EMULATOR" "$ADB" "$AVDMANAGER"; do
	if [ ! -x "$tool" ] && ! command -v "$tool" >/dev/null 2>&1; then
		echo "-- $tool is missing, the Android screen check is skipped" >&2
		exit 0
	fi
done
if [ ! -d "$SDK/system-images/android-35/google_apis/arm64-v8a" ]; then
	echo "-- no arm64 system image, the Android screen check is skipped" >&2
	exit 0
fi

KEEP=${1:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/android-screens.XXXXXX")
export ANDROID_AVD_HOME="$work/avd"
export ANDROID_USER_HOME="$work/home"
mkdir -p "$ANDROID_AVD_HOME" "$ANDROID_USER_HOME"

cleanup() {
	"$ADB" emu kill >/dev/null 2>&1 || true
	sleep 2
	if [ "$KEEP" != "--keep" ]; then
		rm -rf "$work"
	else
		echo "-- kept $work"
	fi
}
trap cleanup EXIT

echo "== avd"
echo no | "$AVDMANAGER" create avd -n fdb -k "$IMAGE" -d pixel_6 --force >/dev/null

echo "== boot"
"$EMULATOR" -avd fdb -no-window -no-audio -no-boot-anim -no-snapshot \
	-gpu swiftshader_indirect >"$work/emulator.log" 2>&1 &
"$ADB" wait-for-device
for _ in $(seq 1 120); do
	if [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then
		break
	fi
	sleep 2
done
if [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != 1 ]; then
	echo "-- the emulator did not boot; last lines:" >&2
	tail -20 "$work/emulator.log" >&2
	exit 1
fi

echo "== build"
JAVA_HOME=${JAVA_HOME:-/opt/homebrew/opt/openjdk@25} ./scripts/build-android.sh >/dev/null
APK="$ROOT/mobile/android/build/free-domain-browser.apk"

echo "== install"
"$ADB" install -r "$APK" >/dev/null
"$ADB" logcat -c

# The checks, inside the app, against real SharedPreferences.
"$ADB" shell am start -W -n org.free_domain.browser/.MainActivity --ez selftest true >/dev/null
for _ in $(seq 1 60); do
	if "$ADB" logcat -d -s FreeDomainBrowser 2>/dev/null | grep -q "\[selftest\]"; then
		break
	fi
	sleep 1
done
"$ADB" logcat -d -s FreeDomainBrowser | grep -E "\[checks\]|\[selftest\]" | tail -4

if ! "$ADB" logcat -d -s FreeDomainBrowser | grep -q "\[selftest\] passed"; then
	echo "-- the checks did not pass on the device" >&2
	"$ADB" logcat -d -s FreeDomainBrowser | tail -20 >&2
	exit 1
fi

# A page that really loads, and the history it leaves behind.
"$ADB" logcat -c
"$ADB" shell am start -W -n org.free_domain.browser/.MainActivity \
	--es start fdn://hello.fdn >/dev/null
for _ in $(seq 1 60); do
	if "$ADB" logcat -d -s FreeDomainBrowser | grep -q "\[library\] recorded"; then
		break
	fi
	sleep 1
done
"$ADB" logcat -d -s FreeDomainBrowser | grep "\[library\] recorded" | tail -1 ||
	echo "-- the registry page did not load (the network may be closed)" >&2

echo "== screens"
"$ADB" shell am force-stop org.free_domain.browser
"$ADB" logcat -c
want_bookmarks='ozkanpakdil.fdn'
want_history='example.com'
want_theme='Start page'
for screen in bookmarks history settings; do
	"$ADB" shell am start -W -n org.free_domain.browser/.MainActivity \
		--ez seedLibrary true --es show "$screen" >/dev/null
	sleep 3
	"$ADB" exec-out screencap -p >"$work/$screen.png"
	"$ADB" logcat -d -s FreeDomainBrowser | grep -E "\[ui\] (bookmarks|history|settings)" | tail -1
	# What is actually on the glass, not just what the app said it built.
	"$ADB" shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1 ||
		echo "-- uiautomator could not dump the window for $screen" >&2
	"$ADB" shell cat /sdcard/window.xml >"$work/$screen.xml" 2>/dev/null || true
	case "$screen" in
	bookmarks) want="Bookmarks $want_bookmarks" ;;
	history) want="History $want_history" ;;
	settings) want="$want_theme Theme" ;;
	esac
	for word in $want; do
		if ! grep -q "$word" "$work/$screen.xml"; then
			echo "-- the $screen screen does not show \"$word\"" >&2
			exit 1
		fi
	done
	echo "   on the glass: $(grep -o 'text="[^"]*"' "$work/$screen.xml" | sed 's/text="/ /;s/"$//' | tr -d '\n' | cut -c1-120)"
	"$ADB" shell am force-stop org.free_domain.browser
	"$ADB" logcat -c
done

for screen in bookmarks history settings; do
	cp "$work/$screen.png" "docs/assets/android-$screen.png"
done

echo "android screens: three screens opened on the emulator, shots in docs/assets"
