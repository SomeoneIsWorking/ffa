#!/usr/bin/env python3
"""Makes the packages a player downloads: LÖVE built for one system with the game inside it.

    package.py game OUT.love              the game alone, without tests and tools
    package.py linux ENGINE OUT           ENGINE is LÖVE's AppDir; needs appimagetool on PATH
    package.py windows ENGINE OUT         ENGINE is LÖVE's unpacked Windows ZIP
    package.py macos ENGINE OUT           ENGINE holds love.app; runs on a Mac
    package.py android WRAPPER            prepares a love-android checkout for its Gradle build

The version comes from pyproject.toml. Nothing of the original game is in any of them: the player's ROM is asked for on the first
start. .github/workflows/release.yml builds the engines and calls this.
"""

from __future__ import annotations

import os
import plistlib
import re
import shutil
import subprocess
import sys
import tomllib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ICONS = ROOT / "packaging" / "icons"
APP_ID = "io.github.SomeoneIsWorking.ffa"
ANDROID_ID = "io.github.someoneisworking.ffa"
NAME = "ffa"
#: What the game reads while it runs. Private caches (data/generated) and the tools are not among it.
GAME = ("main.lua", "conf.lua", "LICENSE", "love", "data/diorama", "data/palettes", "data/sounds")
#: What only the player may supply.
FORBIDDEN = {".gb", ".gbc", ".sgb", ".ips", ".bps", ".sav", ".srm", ".state", ".zip"}
TESTS = re.compile(r"(^|/)(selftest|\w+_selftests?)\.lua$|^love/oracle/")
STAMP = (1980, 1, 1, 0, 0, 0)

DESKTOP = f"""[Desktop Entry]
Type=Application
Name={NAME}
Comment=Final Fantasy Adventure in 3D; needs your own copy of the game
Exec={NAME}
Icon={APP_ID}
Categories=Game;RolePlaying;
Terminal=false
"""
METAINFO = f"""<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>{APP_ID}</id>
  <name>{NAME}</name>
  <summary>Final Fantasy Adventure in 3D</summary>
  <metadata_license>CC0-1.0</metadata_license>
  <project_license>MIT</project_license>
  <developer id="io.github.SomeoneIsWorking"><name>SomeoneIsWorking</name></developer>
  <description><p>A remake of the Game Boy game Final Fantasy Adventure as a miniature diorama. It is in development, and it
  needs your own copy of the original game.</p></description>
  <launchable type="desktop-id">{APP_ID}.desktop</launchable>
  <url type="homepage">https://github.com/SomeoneIsWorking/ffa</url>
  <content_rating type="oars-1.1"/>
</component>
"""
APPRUN = """#!/bin/sh
here="$(dirname "$(readlink -f "$0")")"
export LD_LIBRARY_PATH="$here/lib/:$LD_LIBRARY_PATH"
export LUA_PATH="$here/share/luajit-2.1/?.lua;;"
exec "$here/bin/love" --fused "$here/game.love" "$@"
"""


def version() -> str:
    with (ROOT / "pyproject.toml").open("rb") as handle:
        return tomllib.load(handle)["project"]["version"]


def game_files() -> list[str]:
    """The tracked files of the game, so that nothing lying about in a checkout can ship."""
    listed = subprocess.run(["git", "-C", str(ROOT), "ls-files", "-z", *GAME], check=True, capture_output=True, text=True)
    names = sorted(name for name in listed.stdout.split("\0") if name and not TESTS.search(name))
    for entry in GAME:
        if not any(name == entry or name.startswith(entry + "/") for name in names):
            raise SystemExit(f"{entry} is not in the repository")
    if bad := [name for name in names if Path(name).suffix.lower() in FORBIDDEN]:
        raise SystemExit(f"these must never ship: {bad}")
    return names


def write_game(out: Path) -> Path:
    out.parent.mkdir(parents=True, exist_ok=True)
    names = game_files()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name in names:
            archive.writestr(zipfile.ZipInfo(name, STAMP), (ROOT / name).read_bytes(), zipfile.ZIP_DEFLATED)
    print(f"{out}: {len(names)} files, {out.stat().st_size} bytes")
    return out


def linux(engine: Path, out: Path) -> None:
    app = out / "AppDir"
    shutil.copytree(engine, app, symlinks=True)
    for old in ("love.desktop", "love.svg", "love.png", "AppRun", "share/applications", "share/icons", "share/pixmaps", "share/mime"):
        path = app / old
        if path.is_dir():
            shutil.rmtree(path)
        else:
            path.unlink(missing_ok=True)
    write_game(app / "game.love")
    (app / "AppRun").write_text(APPRUN)
    (app / "AppRun").chmod(0o755)
    for place in (app, app / "usr/share/applications"):
        place.mkdir(parents=True, exist_ok=True)
        (place / f"{APP_ID}.desktop").write_text(DESKTOP)
    (app / "usr/share/metainfo").mkdir(parents=True)
    (app / f"usr/share/metainfo/{APP_ID}.metainfo.xml").write_text(METAINFO)
    shutil.copyfile(ICONS / "icon-256.png", app / f"{APP_ID}.png")
    (app / ".DirIcon").symlink_to(f"{APP_ID}.png")
    package = out / f"{NAME}-{version()}-x86_64.AppImage"
    update = f"gh-releases-zsync|SomeoneIsWorking|ffa|latest|{NAME}-*-x86_64.AppImage.zsync"
    subprocess.run(["appimagetool", "-u", update, str(app.resolve()), package.name], check=True, cwd=out,
                   env=os.environ | {"ARCH": "x86_64", "APPIMAGE_EXTRACT_AND_RUN": "1"})
    shutil.rmtree(app)


def windows(engine: Path, out: Path) -> None:
    folder = next(path.parent for path in engine.rglob("love.exe"))
    game = write_game(out / "game.love")
    package = out / f"{NAME}-{version()}-windows-x64.zip"
    with zipfile.ZipFile(package, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        # LÖVE plays the game that is attached to its own program.
        archive.writestr(zipfile.ZipInfo(f"{NAME}/{NAME}.exe", STAMP), (folder / "love.exe").read_bytes() + game.read_bytes(), zipfile.ZIP_DEFLATED)
        for library in sorted(folder.glob("*.dll")):
            archive.write(library, f"{NAME}/{library.name}")
        archive.write(folder / "license.txt", f"{NAME}/LICENSE-LOVE.txt")
        archive.write(ROOT / "LICENSE", f"{NAME}/LICENSE.txt")
    game.unlink()


def macos(engine: Path, out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    app = out / f"{NAME}.app"
    subprocess.run(["ditto", str(engine / "love.app"), str(app)], check=True)
    plist = app / "Contents" / "Info.plist"
    info = plistlib.loads(plist.read_bytes())
    # The icon LÖVE names in its asset catalogue, and its claim on every .love file, are not ours.
    for key in ("CFBundleDocumentTypes", "UTExportedTypeDeclarations", "CFBundleIconName", "CFBundleSignature"):
        info.pop(key, None)
    info |= {"CFBundleIdentifier": APP_ID, "CFBundleName": NAME, "CFBundleDisplayName": NAME, "CFBundleIconFile": "ffa.icns",
             "CFBundleShortVersionString": version(), "CFBundleVersion": version(), "NSHumanReadableCopyright": "MIT; LÖVE under the zlib licence"}
    plist.write_bytes(plistlib.dumps(info))
    resources = app / "Contents" / "Resources"
    write_game(resources / "game.love")
    icons = out / "ffa.iconset"
    icons.mkdir()
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            name = icons / f"icon_{size}x{size}{'@2x' if scale == 2 else ''}.png"
            subprocess.run(["sips", "-z", str(size * scale), str(size * scale), str(ICONS / "icon-1024.png"), "--out", str(name)],
                           check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["iconutil", "-c", "icns", str(icons), "-o", str(resources / "ffa.icns")], check=True)
    shutil.rmtree(icons)
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", str(app)], check=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    package = out / f"{NAME}-{version()}-macos.zip"
    subprocess.run(["ditto", "-c", "-k", "--norsrc", "--keepParent", str(app), str(package)], check=True)
    shutil.rmtree(app)


def android(wrapper: Path) -> None:
    code = sum(int(part) * weight for part, weight in zip(version().split("."), (10000, 100, 1), strict=True))
    settings = {"app.name": NAME, "app.application_id": ANDROID_ID, "app.orientation": "sensorLandscape",
                "app.version_code": str(code), "app.version_name": version()}
    properties = wrapper / "gradle.properties"
    text = properties.read_text()
    for key, value in settings.items():
        text, count = re.subn(rf"(?m)^{re.escape(key)}=.*$", f"{key}={value}", text)
        assert count == 1, key
    properties.write_text(text)
    manifest = wrapper / "app/src/main/AndroidManifest.xml"
    text = manifest.read_text()
    # The game goes nowhere and listens to nothing.
    for permission in ("INTERNET", "RECORD_AUDIO"):
        text, count = re.subn(rf'\s*<uses-permission android:name="android.permission.{permission}" />', "", text)
        assert count == 1, permission
    text, count = re.subn(r'\s*<activity\s+android:name="\.IntentReceiverActivity".*?</activity>', "", text, flags=re.S)
    assert count == 1
    manifest.write_text(text)
    drawables = wrapper / "app/src/main/res"
    for old in drawables.glob("drawable-*dpi/love.png"):
        shutil.copyfile(ICONS / "icon-256.png", old)
    layers = drawables / "drawable-xxxhdpi"
    for layer in ("foreground", "background"):
        shutil.copyfile(ICONS / f"android-{layer}.png", layers / f"icon_{layer}.png")
    adaptive = drawables / "drawable-anydpi-v26"
    adaptive.mkdir(exist_ok=True)
    (adaptive / "love.xml").write_text('<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@drawable/icon_background" />\n'
        '    <foreground android:drawable="@drawable/icon_foreground" />\n</adaptive-icon>\n')
    write_game(wrapper / "app/src/embed/assets/game.love")


def main(arguments: list[str]) -> None:
    kind, *paths = arguments or ["", ""]
    makers = {"game": write_game, "linux": linux, "windows": windows, "macos": macos, "android": android}
    if kind not in makers:
        raise SystemExit(__doc__)
    if len(paths) == 2:
        Path(paths[1]).mkdir(parents=True, exist_ok=True)
    makers[kind](*(Path(path).resolve() for path in paths))


if __name__ == "__main__":
    main(sys.argv[1:])
