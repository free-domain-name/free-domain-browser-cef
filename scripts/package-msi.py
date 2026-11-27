#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
# Copyright (C) 2026 Free Domain Name contributors

"""Build the Windows MSI from the portable tree.

The portable tree that scripts/package-windows.ps1 writes holds the browser,
the helper and the CEF runtime. An MSI cannot take a directory, it takes a
list of files, so the tree is turned into a WiX source file first and WiX
turns that into the package.

The WiX tool is not part of the repository. On a machine that has it
(dotnet tool install --global wix) the package is built here; without it the
source file is written and the script says what is missing.

Usage:
    python3 scripts/package-msi.py [--stage DIR] [--out FILE]
                                   [--ui EXTENSION] [--dry-run]
"""

from __future__ import annotations

import argparse
import hashlib
import pathlib
import re
import shutil
import subprocess
import sys
import uuid
import xml.sax.saxutils as saxutils

ROOT = pathlib.Path(__file__).resolve().parent.parent
DEFAULT_STAGE = ROOT / "target" / "package" / "FreeDomainBrowser-CEF-windows-x64"
DEFAULT_OUT = ROOT / "target" / "FreeDomainBrowser-CEF-windows-x64.msi"

# The package identity. The upgrade code has to stay the same for every
# build of this product, otherwise the installer does not recognise an older
# version of itself.
UPGRADE_CODE = "{6E3B0C1B-3B4E-4C7A-9F0E-5D2A7C4E1B90}"
INSTALL_DIR_NAME = "Free Domain Browser"
MAIN_EXE = "free-domain-browser-cef.exe"
HELPER_EXE = "free_domain_browser_cef_helper.exe"
ICON_FILE = "free-domain-browser-cef.ico"

GUID_NAMESPACE = uuid.UUID("6f6b1d2e-0b0c-5a1e-9a5f-2f2a1c3d4e5f")


def read_version() -> str:
    """The version of the build, straight from the manifest."""
    text = (ROOT / "Cargo.toml").read_text(encoding="utf-8")
    match = re.search(r'^version\s*=\s*"([^"]+)"', text, re.MULTILINE)
    if not match:
        raise SystemExit("could not read the version from Cargo.toml")
    return match.group(1)


def msi_version(version: str) -> str:
    """The version in the shape the Windows Installer accepts."""
    numbers = re.findall(r"\d+", version)[:3]
    while len(numbers) < 3:
        numbers.append("0")
    major, minor, build = (int(n) for n in numbers)
    if build > 255:
        build = 255
    return f"{major}.{minor}.{build}"


def ident(text: str, prefix: str) -> str:
    """A WiX identifier: letters, digits and underscores, and not too long."""
    cleaned = re.sub(r"[^A-Za-z0-9_]", "_", text)
    cleaned = re.sub(r"_+", "_", cleaned).strip("_")
    if not cleaned or not cleaned[0].isalpha():
        cleaned = "x" + cleaned
    digest = hashlib.sha1(text.encode("utf-8")).hexdigest()[:6]
    return f"{prefix}{cleaned[:60]}_{digest}"


def component_guid(relative: str) -> str:
    """A stable GUID per directory, so a rebuild keeps the same identity."""
    return "{" + str(uuid.uuid5(GUID_NAMESPACE, "component:" + relative)).upper() + "}"


def collect(stage: pathlib.Path) -> dict[str, list[pathlib.Path]]:
    """The files of the tree, grouped by the directory they live in."""
    groups: dict[str, list[pathlib.Path]] = {}
    for path in sorted(stage.rglob("*")):
        if not path.is_file():
            continue
        relative = path.relative_to(stage)
        groups.setdefault(relative.parent.as_posix(), []).append(relative)
    return groups


def build_source(stage: pathlib.Path, groups: dict[str, list[pathlib.Path]], version: str,
                 with_ui: bool) -> str:
    """The WiX source of the package."""
    lines: list[str] = []
    add = lines.append
    component_refs: list[str] = []

    def emit_component(directory: str, indent: str) -> None:
        files = groups.get(directory, [])
        if not files:
            return
        component_id = ident(directory if directory != "." else "root", "C_")
        component_refs.append(component_id)
        add(f'{indent}<Component Id="{component_id}" Guid="{component_guid(directory)}">')
        for index, relative in enumerate(files):
            source = stage / relative
            file_id = ident(relative.as_posix(), "F_")
            keypath = ' KeyPath="yes"' if index == 0 else ""
            add(f'{indent}  <File Id="{file_id}" Source="{saxutils.escape(str(source))}"{keypath} />')
        add(f'{indent}</Component>')

    def emit_directory(directory: str, indent: str) -> None:
        # The files of this directory, then the directories below it.
        emit_component(directory, indent)
        for child in sorted(children_of(directory)):
            name = child.rsplit("/", 1)[-1]
            add(f'{indent}<Directory Id="{ident(child, "D_")}" Name="{saxutils.escape(name)}">')
            emit_directory(child, indent + "  ")
            add(f'{indent}</Directory>')

    def children_of(directory: str) -> list[str]:
        prefix = "" if directory == "." else directory + "/"
        found = set()
        for path in groups:
            if path == directory or not path.startswith(prefix):
                continue
            rest = path[len(prefix):]
            if prefix:
                if "/" in rest:
                    found.add(prefix + rest.split("/", 1)[0])
            else:
                found.add(rest.split("/", 1)[0])
        return sorted(found)

    add('<?xml version="1.0" encoding="utf-8"?>')
    add('<Wix xmlns="http://wixtoolset.org/schemas/v4/wxs">')
    add('  <Package Name="Free Domain Browser"')
    add('           Manufacturer="Free Domain Browser contributors"')
    add(f'           Version="{msi_version(version)}"')
    add('           UpgradeCode="' + UPGRADE_CODE + '"')
    add('           Language="1033"')
    add('           Scope="perUser"')
    add('           Compressed="yes"')
    add('           InstallerVersion="500">')
    add('    <MajorUpgrade DowngradeErrorMessage="A newer version of Free Domain Browser is already installed."')
    add('                    AllowSameVersionUpgrades="yes" />')
    add('    <MediaTemplate EmbedCab="yes" />')
    icon = stage / ICON_FILE
    has_icon = icon.is_file()
    if has_icon:
        add(f'    <Icon Id="AppIcon.exe" SourceFile="{saxutils.escape(str(icon))}" />')
        add('    <Property Id="ARPPRODUCTICON" Value="AppIcon.exe" />')
    add('    <Property Id="ARPHELPLINK" Value="https://free-domain-name.github.io/" />')
    add('    <Property Id="ARPURLINFOABOUT" Value="https://free-domain-name.github.io/free-domain-browser-cef/" />')
    if with_ui:
        add('    <UI Id="UserInterface">')
        add('      <UIRef Id="WixUI_InstallDir" />')
        add('      <Property Id="WIXUI_INSTALLDIR" Value="INSTALLFOLDER" />')
        add('    </UI>')
    add('    <StandardDirectory Id="LocalAppDataFolder">')
    add(f'      <Directory Id="INSTALLFOLDER" Name="{INSTALL_DIR_NAME}">')
    emit_directory(".", "        ")
    add('      </Directory>')
    add('    </StandardDirectory>')
    add('    <StandardDirectory Id="StartMenuFolder">')
    add(f'      <Directory Id="{ident("shortcut-folder", "D_")}" Name="{INSTALL_DIR_NAME}">')
    add(f'        <Component Id="Shortcuts" Guid="{component_guid("shortcuts")}">')
    add(f'          <Shortcut Id="StartMenuShortcut" Name="{INSTALL_DIR_NAME}"')
    if has_icon:
        add('                     Icon="AppIcon.exe"')
    add(f'                     Target="[INSTALLFOLDER]{MAIN_EXE}"')
    add('                     WorkingDirectory="INSTALLFOLDER" />')
    add('          <RemoveFolder Id="RemoveShortcutFolder" On="uninstall" />')
    add('          <RegistryValue Root="HKCU" Key="Software\\FreeDomainBrowserCEF" Name="InstallDir"')
    add('                       Type="string" Value="[INSTALLFOLDER]" KeyPath="yes" />')
    add('        </Component>')
    add('      </Directory>')
    add('    </StandardDirectory>')
    add('    <Feature Id="Main" Title="Free Domain Browser" Level="1"')
    add('             Description="Browse free domains with registry-first resolution">')
    for component_id in component_refs:
        add(f'      <ComponentRef Id="{component_id}" />')
    add('      <ComponentRef Id="Shortcuts" />')
    add('    </Feature>')
    add('  </Package>')
    add('</Wix>')
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stage", type=pathlib.Path, default=DEFAULT_STAGE,
                        help="the portable tree to package")
    parser.add_argument("--out", type=pathlib.Path, default=DEFAULT_OUT,
                        help="the MSI to write")
    parser.add_argument("--ui", type=pathlib.Path, default=None,
                        help="the WixToolset.UI extension, for the standard dialogs")
    parser.add_argument("--dry-run", action="store_true",
                        help="write the WiX source and stop")
    args = parser.parse_args()

    stage = args.stage.resolve()
    if not stage.is_dir():
        print(f"no portable tree at {stage}; run scripts/package-windows.ps1 first", file=sys.stderr)
        return 1

    main_exe = stage / MAIN_EXE
    if not main_exe.is_file():
        print(f"{main_exe} is missing from the tree", file=sys.stderr)
        return 1
    if not (stage / HELPER_EXE).is_file():
        print(f"{stage / HELPER_EXE} is missing from the tree", file=sys.stderr)
        return 1

    version = read_version()
    groups = collect(stage)

    # The standard dialogs live in an extension. When it is not there the
    # installer still works, it just has no pages of its own.
    ui_extension = None
    if args.ui is not None:
        candidate = args.ui
        if candidate.is_dir():
            found = sorted(candidate.rglob("*.wixext"))
            candidate = found[0] if found else None
            if candidate is None:
                print(f"no .wixext in {args.ui}; the installer gets no dialogs", file=sys.stderr)
        if candidate is not None and candidate.is_file():
            ui_extension = candidate
        else:
            print(f"{args.ui} is not a .wixext; the installer gets no dialogs", file=sys.stderr)
    with_ui = ui_extension is not None
    source = build_source(stage, groups, version, with_ui)

    source_path = args.out.parent / "installer.wxs"
    source_path.parent.mkdir(parents=True, exist_ok=True)
    source_path.write_text(source, encoding="utf-8")
    print(f"wrote {source_path} ({sum(len(v) for v in groups.values())} files)")

    if args.dry_run:
        return 0

    wix = shutil.which("wix")
    if not wix:
        print("the wix tool is not installed; run: dotnet tool install --global wix", file=sys.stderr)
        print(f"the WiX source is ready at {source_path}", file=sys.stderr)
        return 1

    command = [wix, "build", "-arch", "x64", "-o", str(args.out), str(source_path)]
    if ui_extension is not None:
        command += ["-ext", str(ui_extension)]
    print(" ".join(command))
    result = subprocess.run(command, cwd=ROOT)
    if result.returncode != 0:
        print(f"wix build failed with exit code {result.returncode}", file=sys.stderr)
        return result.returncode
    print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
