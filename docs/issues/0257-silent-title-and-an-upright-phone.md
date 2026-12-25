---
id: 257
title: The title screen was silent, and a phone showed the game upright
status: fixed
created: 2026-12-25
state_items: S017
---

# 0257: The title screen was silent, and a phone showed the game upright

"There is no music at title screen, also the game should be landscape by default, right now it's portrait for me" (the user, on the phone).

- **Music.** FFA's title asks for song 1 (`startTitleScreenMusicScript` 02:7b9c). Ours asked for none, and the sound only ran with the
  game's own steps, which start after New Game. `SessionLifecycle.open_title` asks for the song and `AudioSession:play_on` keeps it going
  on the title and behind the options, which also silenced the game before.
- **Upright.** The package says landscape, but SDL asks Android again when it makes the window, and for a window that can change its size
  it asks for any direction. `conf.lua` makes the window fixed on a phone; Android then reports `SENSOR_LANDSCAPE` for it.

Checked: the title's song by a test that listens for it; the direction by what Android reports on the tablet, which lies flat.
Neither has been seen or heard on the user's phone yet.
