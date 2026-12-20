#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Checks the iOS shell's bookmarks, history, settings and engine line without a
# simulator.
#
#   ./scripts/check-ios-library.sh
#
# The two lists and the settings file are compiled here with the app's own
# sources and the same `LibraryChecks.run` that `xcrun simctl launch …
# -selftest` runs inside the app sandbox. This half proves the logic on any
# machine with swiftc; the simulator run proves the same code can write its
# files. No Xcode project, device or signing is involved.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

if ! command -v swiftc >/dev/null 2>&1; then
	echo "-- swiftc is missing, the iOS shell checks are skipped" >&2
	exit 0
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/ios-library.XXXXXX")
trap 'rm -rf "$work"' EXIT

echo "== ios library"
# The module cache is kept in the temporary directory: a build machine's own
# cache may be read-only.
swiftc -module-cache-path "$work/swift-module-cache" -O \
	-o "$work/library-checks" \
	mobile/ios/FreeDomainBrowser/Library.swift \
	mobile/ios/FreeDomainBrowser/Engine.swift \
	mobile/ios/FreeDomainBrowser/LibraryChecks.swift \
	mobile/ios/tools/library-store/main.swift
"$work/library-checks"
