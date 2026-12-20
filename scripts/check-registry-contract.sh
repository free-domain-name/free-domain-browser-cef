#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Holds the three registry clients to one answer.
#
#   ./scripts/check-registry-contract.sh
#
# The desktop core, the Android client and the iOS client each read the same
# registry, and each has its own copy of the layout and of the status mapping.
# This reads verification/fixtures/registry-contract.txt three times: once from
# cargo, once from javac and once from swiftc. A toolchain that is not
# installed skips its half and says so; a client that disagrees fails the run.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

FIXTURE="verification/fixtures/registry-contract.txt"
if [ ! -f "$FIXTURE" ]; then
	echo "check-registry-contract: $FIXTURE is missing" >&2
	exit 1
fi

failed=0
work=$(mktemp -d "${TMPDIR:-/tmp}/registry-contract.XXXXXX")
trap 'rm -rf "$work"' EXIT

# --- the desktop core ------------------------------------------------------
if command -v cargo >/dev/null 2>&1; then
	echo "== fdn-core"
	if ! cargo test -q -p fdn-core --test registry_contract; then
		failed=1
	fi
else
	echo "-- cargo is missing, the core half is skipped" >&2
fi

# --- the Android client ----------------------------------------------------
if command -v javac >/dev/null 2>&1 && command -v java >/dev/null 2>&1; then
	echo "== android"
	android="mobile/android/app/src/main/java/org/free_domain/browser"
	if javac -d "$work/android" "$android/RegistryLayout.java" \
		mobile/android/tools/RegistryContract.java &&
		java -cp "$work/android" org.free_domain.browser.RegistryContract "$FIXTURE"; then
		:
	else
		failed=1
	fi
else
	echo "-- javac is missing, the Android half is skipped" >&2
fi

# --- the iOS client --------------------------------------------------------
if command -v swiftc >/dev/null 2>&1; then
	echo "== ios"
	# The module cache is kept in the temporary directory: a build machine's
	# own cache may be read-only.
	if swiftc -O -module-cache-path "$work/swift-module-cache" \
		-o "$work/registry-contract" \
		mobile/ios/FreeDomainBrowser/RegistryClient.swift \
		mobile/ios/tools/registry-contract/main.swift &&
		"$work/registry-contract" "$FIXTURE"; then
		:
	else
		failed=1
	fi
else
	echo "-- swiftc is missing, the iOS half is skipped" >&2
fi

exit "$failed"
