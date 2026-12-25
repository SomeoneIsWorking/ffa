#!/usr/bin/env python3
"""Sets the game up on an Android device over adb, with nothing to tap: set_up_android.py DEVICE APK ROM [--start]

Installs the signed APK and leaves the ROM (a .gb file or a ZIP with it) in the app's own folder. The game takes it on its next start and
removes it there. --start does that start now, checks that the ROM was taken and closes the game again; it shows on the device's screen for
a few seconds, so leave it out while someone uses the device. A ROM the game already holds stays, and so do the saves.
"""

from __future__ import annotations

import subprocess
import sys
import time
from pathlib import Path

APP = "io.github.someoneisworking.ffa"


def set_up(device: str, apk: Path, rom: Path, start: bool, app: str = APP) -> None:
    folder = f"/sdcard/Android/data/{app}/files"
    handed = f"{folder}/ffa.gb"

    def adb(*words: str, check: bool = True) -> str:
        done = subprocess.run(["adb", "-s", device, *words], capture_output=True, text=True)
        if check and done.returncode:
            raise SystemExit(f"adb {words[0]}: {(done.stderr or done.stdout).strip()}")
        return done.stdout.strip()

    adb("install", "-r", str(apk))
    adb("shell", "mkdir", "-p", folder)
    adb("push", str(rom), handed)
    print("installed; the ROM waits for the game's next start")
    if not start:
        return
    if adb("shell", "pidof", app, check=False):
        raise SystemExit("the game is open there: not started again")
    adb("shell", "monkey", "-p", app, "-c", "android.intent.category.LAUNCHER", "1")
    try:
        for _ in range(30):
            time.sleep(1)
            if not adb("shell", "ls", handed, check=False):
                print("the game took the ROM")
                return
        raise SystemExit("the ROM is still there: the game holds one already, or did not accept this file")
    finally:
        adb("shell", "am", "force-stop", app)


if __name__ == "__main__":
    words = [word for word in sys.argv[1:] if word != "--start"]
    if len(words) != 3:
        raise SystemExit(__doc__)
    set_up(words[0], Path(words[1]), Path(words[2]), "--start" in sys.argv)
