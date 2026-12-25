---
id: 259
title: The game ran badly on a phone and froze at New Game and at every new place
status: fixed
created: 2026-12-25
state_items: S017
---

# 0259: The game ran badly on a phone and froze at New Game and at every new place

"Framerate is bad on the phone and hitting new game and submitting name have freezes"; "This should run fine on a Toaster, not require a
flagship phone"; "we don't even need JIT, this is a gameboy game"; "Sound should be native I think" (the user, 2026-12-25).

Causes, each found by a recording, and what was done:

| cause | now |
|---|---|
| Android calls a turned screen's swap chain "suboptimal" on every frame, and the engine built a new one each time | the engine keeps it while its size stays (LÖVE fork) |
| LuaJIT had room for only a small piece of compiled code on arm64 and threw all of it away many times a second | one large area (LÖVE fork) |
| a whole place's geometry was built in one frame, up to 2.7 s | threads build it in pieces, nearest first (`stage_workshop`, `stage_worker`); the screen is black and the game stands still for that short time |
| open ground and water cost as many triangles as cliffs | few triangles (`stage_reach`); 43 million corners over the game became 32 |
| the sound chip was played in Lua inside the game's step | the chip is the engine's (`love.sound.newGameBoyChip`), on a thread of its own (`sound_apart`, `sound_hand`) |
| each scene made its own copies of the graphics programs | one of each, made on the title screen (`shaders`) |
| the world was drawn in all of the screen's pixels, 120 times a second | at most 1080 rows, fewer where a device is late, and the screen is asked to run at 60 Hz (`pace`) |

Measured on a Honor VKJ-NX9 (Adreno 722), the same route before and after: New Game stood for 2.0 s and now for 0.14 s; Topple 2.7 s, now
0.7 s of black without a frame longer than 0.09 s. In 709 frames of the arena the screen showed 700 one beat apart and dropped none; a frame
takes the game about 5 of its 16.7 ms. With the JIT off and only the phone's four slowest cores the median is still 60 a second in the
arena, Topple and the overworld; the arena then has some late frames.

The engine's chip against the Lua one, which stays for tests without an engine: 658,350 samples of songs with effects over them, none
more than one step of 32,768 apart (`love/game/engine_chip_selftest.lua`, run by the project check).

Left: changing the place still takes single frames of 60 to 140 ms, all while the picture changes. Not measured on a really weak phone.
