#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Proves that a fdn:// link handed to the system reaches the iOS shell.
#
#   ./scripts/check-ios-deeplink.sh [simulator-udid]
#
# `xcrun simctl openurl` reaches LaunchServices, which stops at the system's
# "Open in FreeDomainBrowser?" alert and starts nothing until someone taps
# Open. This script runs the UI test that taps it, fires the link at the right
# moment, and then reads the app's own log for the URL it was handed. It needs
# a booted simulator and Xcode; like the other iOS checks, it exits 0 with a
# note when either is missing.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

if ! command -v xcrun >/dev/null 2>&1; then
	echo "-- xcrun is missing, the deep link check is skipped" >&2
	exit 0
fi
if ! xcrun simctl list devices booted 2>/dev/null | grep -q Booted; then
	echo "-- no simulator is booted, the deep link check is skipped" >&2
	exit 0
fi

DEVICE=${1:-booted}
LINK=${FDB_DEEPLINK:-fdn://ozkanpakdil.fdn}
BUNDLE=org.free-domain.browser.ios
work=$(mktemp -d "${TMPDIR:-/tmp}/ios-deeplink.XXXXXX")
trap 'rm -rf "$work"' EXIT

echo "== ios deep link"
xcrun simctl terminate "$DEVICE" "$BUNDLE" 2>/dev/null || true

# The runner needs a pseudo terminal, and xcodebuild refuses to start one when
# its own output is a pipe, so `script` lends it one.
script -q "$work/test.log" \
	xcodebuild test \
	-project mobile/ios/FreeDomainBrowser.xcodeproj \
	-scheme FreeDomainBrowserUITests \
	-destination "id=$DEVICE" \
	-derivedDataPath "$work/derived" \
	>/dev/null 2>&1 &
build_pid=$!

# The test prints this marker once its runner is up and it is watching for the
# alert: firing earlier would put the alert behind the test session's launch.
ready=no
for _ in $(seq 1 240); do
	if grep -q "FDB_READY" "$work/test.log" 2>/dev/null; then
		ready=yes
		break
	fi
	if ! kill -0 "$build_pid" 2>/dev/null; then break; fi
	sleep 1
done

if [ "$ready" = yes ]; then
	echo "-- firing $LINK"
	xcrun simctl openurl "$DEVICE" "$LINK"
fi

status=0
wait "$build_pid" || status=$?

if [ "$ready" != yes ]; then
	echo "-- the UI test never started; last lines:" >&2
	tail -20 "$work/test.log" >&2
	exit 1
fi

# The app logs every URL it is handed under the navigation category.
opened=$(xcrun simctl spawn "$DEVICE" log show --last 5m --info \
	--predicate "subsystem == \"org.free-domain.browser.ios\" AND category == \"navigation\"" 2>/dev/null |
	grep -F "opened $LINK" | tail -1 || true)

if [ -z "$opened" ]; then
	echo "-- the app never logged $LINK" >&2
	tail -40 "$work/test.log" >&2
	exit 1
fi

echo "-- $opened"
if [ "$status" -ne 0 ]; then
	echo "-- the UI test failed; last lines:" >&2
	tail -40 "$work/test.log" >&2
	exit "$status"
fi
echo "ios deep link: $LINK reached the app"
