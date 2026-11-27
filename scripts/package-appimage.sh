#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Build an AppImage from the portable Linux tree.
#
# The AppDir is assembled here: the browser, its helper, the CEF runtime, the
# desktop entry and the icon. appimagetool turns that directory into the
# AppImage.
#
# The AppImage asks for the same system libraries as the .deb package (GTK,
# NSS, GBM, ALSA and the rest), so it does not bundle them. That keeps the
# image small and the build simple, and it matches what the deb already
# declares as its dependencies.
#
# FDB_STAGE_DIR points at the portable tree that scripts/package-linux.sh
# writes. FDB_APPIMAGETOOL points at the appimagetool binary; without it the
# script looks in PATH and in target/tools. The tool has to be built for the
# same architecture as the image.
set -eu
cd "$(dirname "$0")/.."

ARCH="$(uname -m)"
NAME="FreeDomainBrowser-CEF-linux-${ARCH}"
ROOT="target/package"
STAGE="${FDB_STAGE_DIR:-$ROOT/$NAME}"
APPDIR="$ROOT/AppDir"
VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)"

if [ ! -d "$STAGE" ]; then
	echo "no portable tree at $STAGE; run scripts/package-linux.sh first" >&2
	exit 1
fi

# The tool. The AppImage build of appimagetool is downloaded by the CI; a
# machine that has it on PATH does not need the download.
TOOL="${FDB_APPIMAGETOOL:-}"
if [ -z "$TOOL" ]; then
	if command -v appimagetool >/dev/null 2>&1; then
		TOOL="$(command -v appimagetool)"
	elif [ -x "target/tools/appimagetool" ]; then
		TOOL="target/tools/appimagetool"
	fi
fi
if [ -z "$TOOL" ]; then
	echo "appimagetool not found; set FDB_APPIMAGETOOL or put it on PATH" >&2
	exit 1
fi

# The AppDir. Everything the browser needs travels together: the runtime
# next to the binaries, because the launcher points the loader and CEF at its
# own directory.
rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/share/applications" \
	"$APPDIR/usr/share/icons/hicolor/512x512/apps"
cp -R "$STAGE"/. "$APPDIR/usr/bin/"
# The readme of the tarball describes a tarball; the license of the project
# travels with the image, because the image is a distribution too.
rm -f "$APPDIR/usr/bin/README.txt"
mkdir -p "$APPDIR/usr/share/licenses"
install -m 644 LICENSE "$APPDIR/usr/share/licenses/LICENSE"

# The icon of the browser, in the place the icon theme looks at.
install -m 644 assets/icon.png \
	"$APPDIR/usr/share/icons/hicolor/512x512/apps/free-domain-browser-cef.png"
install -m 644 assets/icon.png "$APPDIR/free-domain-browser-cef.png"

# The desktop entry. The Exec line has to carry the name of the AppImage
# itself, because that is the file the desktop integration starts.
DESKTOP="$APPDIR/free-domain-browser-cef.desktop"
cat > "$DESKTOP" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Free Domain Browser
Comment=Browse free domains with registry-first resolution
Exec=$NAME %u
Icon=free-domain-browser-cef
Terminal=false
Categories=Network;WebBrowser;
MimeType=x-scheme-handler/fdn;x-scheme-handler/http;x-scheme-handler/https;
DESKTOP
install -m 644 "$DESKTOP" "$APPDIR/usr/share/applications/free-domain-browser-cef.desktop"

# The AppRun is the entry point of the AppImage. It hands over to the
# launcher of the portable tree, which knows the CEF runtime and the sandbox.
cat > "$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec "$here/usr/bin/free-domain-browser-cef" "$@"
APPRUN
chmod 755 "$APPDIR/AppRun"

# appimagetool is an AppImage itself, and a build machine has no FUSE. The
# environment variable tells it to unpack itself instead. The AppImage joins
# the other packages in target/, flat next to one another, because the CI
# upload collects everything from that one directory.
APPIMAGE_EXTRACT_AND_RUN=1 "$TOOL" "$APPDIR" "$ROOT/../$NAME.AppImage"

chmod 755 "$ROOT/../$NAME.AppImage"
echo "wrote $ROOT/../$NAME.AppImage (version $VERSION)"
