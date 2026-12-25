---
id: 254
title: All music and most effects sounded wrong
status: fixed
created: 2026-12-25
state_items: S008
---

# 0254: All music and most effects sounded wrong

"What's that music gibberish" (the user, of the teaser's music). It was every song in the game. What had been checked was which registers
are written when (37 effects, 30 songs, exact). What had never been checked was what is heard: against the original, songs scored 0.13 to
0.24 of 1. The causes, all in our own code:

- `dmg_synth.lua` added a new frequency's low byte to the old one instead of replacing it, so nearly every note had a wrong pitch. It also
  had the sweep's period and shift swapped, ran no volume envelope on channel 2, took the noise's divisor from the wrong bits, started
  envelopes over at their end, and rounded the sound to 45 steps. Its selftest expected the same mistakes.
- `music_voice.lua` sent all of a song's register writes since its start again in every frame.
- `audio.lua` put an effect's samples after the music's instead of mixing them, a frame of one and a frame of the other.
- An effect in a song with no rest yet left channel 1 humming at 64 Hz.

The chip is rewritten to the DMG's rules, and a song and an effect now write to one chip as on the console, so an effect takes channel 1
from the song and gives it back. `tools/check_sound.py` plays the user's ROM in SameBoy and compares the sound itself: 30 songs, 37 effects
and 3 effects over songs, all at 0.9 or more. `love/game/dmg_synth_selftest.lua` holds the chip's rules, worked out by hand.

Left out on purpose: the small pop the original makes when an effect ends and no song is on. Sound is mono, as from the console's speaker;
a song's left and right only count towards how loud a channel is.
