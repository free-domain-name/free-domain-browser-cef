#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

# Checks the pages under docs/ without building the browser, and that the
# engine they name is the one the project pins. The Rust CI is skipped for
# pushes that only touch these pages, so this is what keeps a broken page from
# reaching the site; the weekly lint job runs it too, so a bump of the engine
# that forgets the documents fails there.
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"

command -v python3 >/dev/null 2>&1 || {
	echo "check-docs: python3 is required" >&2
	exit 1
}

# The engine the documents name comes from Cargo.lock through one reader.
CEF_VERSION=$("$ROOT/scripts/cef-version.sh")
export CEF_VERSION

python3 - <<'PY'
import os
import pathlib
import re
import sys

docs = pathlib.Path("docs")
errors = []

# Every page has to exist and carry the license header.
pages = sorted(docs.rglob("*.html"))
if not pages:
	errors.append("docs/ has no HTML pages")

for page in pages:
	text = page.read_text(encoding="utf-8")

	if "SPDX-License-Identifier" not in text:
		errors.append(f"{page}: no SPDX license header")

	# Every local file the page points at has to be there.
	for ref in re.findall(r'(?:href|src)="([^"#:]+)"', text):
		if ref.startswith(("http://", "https://", "//", "mailto:", "data:")):
			continue
		target = (page.parent / ref).resolve()
		if not target.exists():
			errors.append(f"{page}: points at a missing file: {ref}")

	# Every copy button has to point at an element that is on the page.
	for selector in re.findall(r'data-copy="#([^"]+)"', text):
		if f'id="{selector}"' not in text:
			errors.append(f"{page}: copy button points at a missing id: #{selector}")

	# The page must not carry a script from a third party.
	for src in re.findall(r'<script[^>]+src="([^"]+)"', text):
		if src.startswith(("http://", "https://", "//", "data:")):
			errors.append(f"{page}: loads a script from elsewhere: {src}")
			continue
		target = (page.parent / src).resolve()
		if docs.resolve() not in target.parents:
			errors.append(f"{page}: loads a script from outside docs/: {src}")

	# Every id has to be unique, or the anchors break.
	ids = re.findall(r'id="([^"]+)"', text)
	dupes = {i for i in ids if ids.count(i) > 1}
	for dupe in sorted(dupes):
		errors.append(f"{page}: duplicate id: {dupe}")

	# A page with an install section has to carry the commands that point at
	# the scripts the site serves, or a copy button would hand out something
	# that does not work.
	# A source build has no installer script to point at, and says so.
	if 'class="install-list"' in text and 'data-install="source"' not in text:
		for command in (
			"curl -fsSL https://free-domain-name.github.io/install.sh | sh",
			"irm https://free-domain-name.github.io/install.ps1 | iex",
		):
			if command not in text:
				errors.append(f"{page}: does not carry the install command: {command}")

# The engine named in the documents has to be the engine Cargo.lock pins, or a
# reader is told about a browser that is not the one that ships. The changelog
# is left out: it records what older builds ran on.
engine = os.environ["CEF_VERSION"]
for path in (
	docs / "index.html",
	pathlib.Path("README.md"),
	pathlib.Path("MIGRATION.md"),
	pathlib.Path("PLAN.md"),
):
	if not path.is_file():
		continue
	text = path.read_text(encoding="utf-8")
	# The engine is named by its CEF version ("CEF 158.0.6") or by the
	# Chromium version it carries ("Chromium 158"). A document may shorten
	# either, so only the first two parts have to agree -- but a document that
	# names another engine is wrong.
	engine_parts = engine.split(".")[:2]
	for kind, named in sorted(set(re.findall(r"(CEF|Chromium) (\d+(?:\.\d+){0,3})", text))):
		named_parts = named.split(".")[:2]
		if engine_parts[: len(named_parts)] != named_parts:
			errors.append(f"{path}: names {kind} {named}, the project pins CEF {engine}")

if errors:
	for error in errors:
		print(f"check-docs: {error}", file=sys.stderr)
	sys.exit(1)

print(f"check-docs: {len(pages)} pages checked, CEF {engine}, no problems found")
PY
