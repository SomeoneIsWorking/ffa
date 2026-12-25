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

- A tap shorter than a frame is held for the one frame that takes it (`love/input.lua`).
- The naming screen says which button keeps the name, and A on a full name keeps it: FFA leaves a new player to guess Start.

## Tried on the tablet (Huawei BKY-W09, 2800 x 1840, 60 Hz), 2026-12-25

Choosing a file with an accented name, the title, both names and the first fight by touch; Home and back. LÖVE crashed whenever Android
took its window (the file chooser, Home): fixed in our fork (`Graphics::recreateSwapChain` waits for the app to be back). In the first
arena a frame takes 18.7 ms on average and one in eight is late, so it is just short of a steady 60.

## Released: 0.1.0, 2026-12-25

The released files themselves were tried:

- Windows, under Wine, as a user and from a folder named `Łukasz`: title, naming, into the first fight.
- Linux AppImage with OpenGL: the same screens, into the first fight.
- Android, signed, on the tablet: naming by taps, into the arena.
- macOS: built, never started.

## Released: 0.1.1, 2026-12-25

The speed work of issue 0259, the title music, landscape, the new naming screen and the minimal status bar. The released files were tried:

- Windows, under Wine with Vulkan, as `Łukasz`: title, naming, the first fight won. (With Vulkan switched off this Wine's DXVK crashes
  before the game starts, so its test needs Vulkan.)
- Linux AppImage: OpenGL into the first fight; Vulkan through the fight to Willy in the cell.
- Android, signed, over 0.1.0 on the tablet: title, naming by taps, into the arena.
- macOS: built, never started.

## Released: 0.1.2, 2026-12-26

Spells of light, hits and falls, Expert difficulty, the bigger pack, and the issues found by playing by hand (0261 to 0284). The whole
project check passed, and the released files were tried:

- Windows, under Wine with Vulkan, as `Łukasz`: title, naming, the first fight won.
- Linux AppImage, with Vulkan: through the first fight to Willy in the cell.
- Android, signed, over 0.1.1 on the tablet: title, naming by taps, into the first fight.
- macOS: built, never started.

## Setting a device up from the PC

"Agents should be able to remotely set up the games also on the phone without needing GUI" (the user).
The shared `android-port` does it for every game: `android_port.py set-up --serial DEVICE --package io.github.someoneisworking.ffa --apk APK
--file ffa.gb=ROM [--start]` (its `docs/remote-setup.md`). The game takes the ROM on its next start (`love/app/rom_setup.lua`). Version 0.1.0
looks for `files/ffa.gb` instead of `files/handed/ffa.gb`.

## Not done

- The Mac app is signed by nobody (no Apple account), so macOS asks before the first start.
- The phone's own gyro leads the camera like a controller's (`love/app/camera_lean.lua`, the options' "Camera leans"); a stand-in tests the
  four ways the screen can lie, no real phone has.
