#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Builds the Android shell without Gradle: aapt2, javac, d8 and apksigner from
# the SDK are enough for an app that uses nothing outside the platform.
#
# ANDROID_HOME (or ANDROID_SDK_ROOT) selects the SDK; JAVA_HOME selects a JDK
# 17 or newer. The signed apk lands in mobile/android/build/.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PROJECT="$ROOT/mobile/android"
SOURCE="$PROJECT/app/src/main"
OUT="$PROJECT/build"

SDK=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}
if [ ! -d "$SDK" ]; then
	echo "build-android: no SDK at $SDK; set ANDROID_HOME" >&2
	exit 1
fi

BUILD_TOOLS=$(find "$SDK/build-tools" -maxdepth 1 -mindepth 1 -type d 2>/dev/null | sort -V | tail -1)
PLATFORM=$(find "$SDK/platforms" -maxdepth 1 -mindepth 1 -type d -name 'android-*' 2>/dev/null | sort -V | tail -1)
if [ -z "$BUILD_TOOLS" ] || [ -z "$PLATFORM" ]; then
	echo "build-android: the SDK needs build-tools and a platform" >&2
	exit 1
fi
ANDROID_JAR="$PLATFORM/android.jar"

JAVA=${JAVA_HOME:+$JAVA_HOME/bin/}java
JAVAC=${JAVA_HOME:+$JAVA_HOME/bin/}javac
KEYTOOL=${JAVA_HOME:+$JAVA_HOME/bin/}keytool
command -v "$JAVAC" >/dev/null 2>&1 || {
	echo "build-android: no javac; set JAVA_HOME to a JDK 17+" >&2
	exit 1
}

rm -rf "$OUT"
mkdir -p "$OUT/res" "$OUT/classes" "$OUT/dex"

echo "== resources =="
"$BUILD_TOOLS/aapt2" compile --dir "$SOURCE/res" -o "$OUT/res.zip"
"$BUILD_TOOLS/aapt2" link \
	-o "$OUT/base.apk" \
	-I "$ANDROID_JAR" \
	--manifest "$SOURCE/AndroidManifest.xml" \
	"$OUT/res.zip" \
	--min-sdk-version 29 \
	--target-sdk-version 35 \
	--version-code 1 \
	--version-name 0.1

echo "== classes =="
# The app uses only the platform, so android.jar is the classpath and the only
# dependency; javac refuses -bootclasspath for a target above 8.
# The app plus the checks the README runs, so a device can run them too: they
# are a few kilobytes and they are what -e selftest executes.
"$JAVAC" -source 17 -target 17 -nowarn \
	-classpath "$ANDROID_JAR" \
	-d "$OUT/classes" \
	$(find "$SOURCE/java" -name '*.java') \
	"$PROJECT/tools/library-checks/LibraryChecks.java"

echo "== dex =="
"$BUILD_TOOLS/d8" --lib "$ANDROID_JAR" --min-api 29 --output "$OUT/dex" \
	$(find "$OUT/classes" -name '*.class')

echo "== package =="
cp "$OUT/base.apk" "$OUT/unsigned.apk"
(cd "$OUT" && zip -q -j unsigned.apk dex/classes.dex)
"$BUILD_TOOLS/zipalign" -f 4 "$OUT/unsigned.apk" "$OUT/aligned.apk"

KEYSTORE="$OUT/debug.keystore"
if [ ! -f "$KEYSTORE" ]; then
	"$KEYTOOL" -genkeypair -keystore "$KEYSTORE" -storepass android -keypass android \
		-alias androiddebugkey -dname "CN=Free Domain Browser, O=Free Domain Name" \
		-keyalg RSA -keysize 2048 -validity 10000 >/dev/null 2>&1
fi
"$BUILD_TOOLS/apksigner" sign \
	--ks "$KEYSTORE" --ks-pass pass:android --key-pass pass:android \
	--ks-key-alias androiddebugkey \
	--out "$OUT/free-domain-browser.apk" "$OUT/aligned.apk"

echo "== done =="
ls -lh "$OUT/free-domain-browser.apk"
