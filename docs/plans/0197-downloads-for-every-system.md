---
id: 197
title: Downloads for every system, and buttons on a phone's screen
status: in-progress
created: 2026-12-25
state_items: S017
---

# 0197: Downloads for every system, and buttons on a phone's screen

"No bro, make releases, Android, macOS, Windows, Linux" and "Add touch controls too, for mobile" (the user). Until now a player had to
build the engine.

## How a release is made

1. Raise the version in `pyproject.toml` (and `uv.lock`), commit, push.
2. `gh workflow run release.yml`. Each job builds our LÖVE fork by LÖVE's own recipe for that system, from pinned commits, and
   `tools/release/package.py` puts the game in. The game is only tracked files, without tests; nothing of the ROM can get in.
3. Download the run's files (`gh run download`), sign the APK with `tools/release/sign_android.py`, and try each package: Linux and Windows
   (under Wine) here, the APK on a device.
4. `gh release create vX.Y.Z --draft`, upload the files, publish.

## Buttons on the glass

- A finger presses the key its button stands for, so the game's rules know nothing of it. The pad also works where the thumb comes down
  beside it. In menus and talks the buttons are A and B only, and the hints name those.
- A keyboard or controller sends them away; the next touch brings them back and does nothing else.
- Android's back gesture opens the options. The file chooser hands over a `content://` name, which LÖVE's `openNativeFile` reads.

## Not done

- The Mac app is signed by nobody (no Apple account), so macOS asks before the first start.
- The phone's own gyro does not move the camera yet; a controller's does.
