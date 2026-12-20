#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Print the CEF runtime version this project builds against.
#
# The version is not written down twice: it is the build metadata of the `cef`
# crate in Cargo.lock (`version = "158.0.0+158.0.6"`), which is the archive
# cef-dll-sys downloads. The CI asks this script for the version of its cache
# key, and the documentation check compares the engine the pages name with it,
# so the engine, the cache and the pages cannot drift apart.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

lock="$ROOT/Cargo.lock"
if [ ! -f "$lock" ]; then
	echo "cef-version: $lock is missing" >&2
	exit 1
fi

# One package block holds one name and one version, so the first version after
# the `cef` name of a block is the crate's own. The `cef-dll-sys` block does not
# match, because its name line is not `name = "cef"`.
version=$(
	awk '
		/^\[\[package\]\]/ { cef = 0; next }
		/^name = "cef"$/ { cef = 1; next }
		cef && /^version = "/ {
			value = $0
			sub(/^version = "/, "", value)
			sub(/"$/, "", value)
			print value
			exit
		}
	' "$lock"
)

if [ -z "$version" ]; then
	echo "cef-version: Cargo.lock has no cef package" >&2
	exit 1
fi

# The crate version is `<crate>+<CEF build>`; the build metadata is the runtime
# version, which is what the download and the cache key name.
case "$version" in
*+*) version=${version#*+} ;;
*)
	echo "cef-version: the cef entry carries no CEF build metadata: $version" >&2
	exit 1
	;;
esac

printf '%s\n' "$version"
