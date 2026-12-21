#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Runs the Android shell's library checks on a plain JVM: bookmarks, history,
# the two settings, and the file format, with no SDK, no device and no WebView.
# The same checks run inside the app, where the store is SharedPreferences.
#
#   ./scripts/check-android-library.sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

JAVAC=${JAVA_HOME:+$JAVA_HOME/bin/}javac
JAVA=${JAVA_HOME:+$JAVA_HOME/bin/}java
# macOS ships a javac stub that exists and then fails, so ask it a question.
if ! "$JAVAC" -version >/dev/null 2>&1; then
	echo "-- no working javac, the Android library checks are skipped" >&2
	exit 0
fi

out=$(mktemp -d "${TMPDIR:-/tmp}/android-library.XXXXXX")
trap 'rm -rf "$out"' EXIT

"$JAVAC" -d "$out" \
	mobile/android/app/src/main/java/org/free_domain/browser/Library.java \
	mobile/android/tools/library-checks/LibraryChecks.java
"$JAVA" -cp "$out" org.free_domain.browser.tools.LibraryChecks
