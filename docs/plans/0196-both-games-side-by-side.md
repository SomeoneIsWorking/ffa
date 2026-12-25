---
id: 196
title: Both games side by side, from New Game to The End
status: active
created: 2026-12-24
state_items: S005, S010
---

# 0196: Both games side by side, from New Game to The End

The user (2026-12-24): "make something where we can see both games side by side from start to end, like an app with a time slider, ofc the
games play differently due to geometry changes so we'd do something like they sync at some places, just to see the whole game compared.
Ofc I mean when you can script the whole game."

The user (the same day): "for puzzles, you can try looking at existing scripted runs of the base game but ofc the run needs to be
glitchless".

The user (the same day): "The reason I asked for a side by side player is to compare every scene".

## Shape

1. **The original plays itself** from somebody's key recording: prieR57's "Warpless" run for the USA cartridge
   (https://tasvideos.org/10461S, CC BY 2.0), fed frame by frame to the user's own ROM in SameBoy (`ffa-original-film`,
   `tools/film_original.py`). It uses no warp or wall glitch; it saves and reloads four times to get off running floors and to pass a
   Chocobo, and takes some blows on purpose. It stays in step to the ending with an offset of -252 frames and one frame less after each
   reload.
2. **Ours is played by the scripted player** inside the shipping App in a hidden window (`tools/film_story.py`, `tools/story/film.lua`),
   a film and a save for each chapter, so a chapter that stops can be filmed again.
3. Both write down each room entered and each story flag set. `tools/compare_games.py` finds the longest common order of these moments.
   Between two of them each side runs at its own pace, and the one that is done first waits on its last picture.
4. **The viewer** is a page (`env-assets/compare/index.html`, opened in a browser): original left, ours right, one slider over the whole
   game with its chapters marked, play, pause, 1x to 8x, last and next moment, a list of chapters, and waiting or stretching time.

5. **Scene by scene**: every room of our game, in our story's order and then those neither player enters, as pictures (the
   original's drawn from the ROM, ours by the shipping App standing in the room, `tools/compare_rooms.py`) or as both films of that room,
   from the moment each hero comes in, over and over.
6. **Adventures of Mana as the third picture** of a scene (the user: "lay all 3 games side by side on all parts and compare"), for what a thing is and
   how high it lies. `tools/compare_rooms.py --aom APK` reads the user's own copy as data (`tools/compare/aom_archive.py`: rooms, what stands in
   them, textures, two of them blended on the ground) and draws each room from our camera's angle (`tools/compare/aom_draw.py`). Which of its rooms
   remakes which of FFA's is in `tools/compare/aom_rooms.txt`: all of map `$00`, 340 of the others. Nothing of it goes into the game or into git.
   Its rooms do not line up with FFA's piece by piece (the lake of `$00` (10,5), the pool of (15,5), Ish's front), as the user knew: FFA alone says
   where things are and what shape a room has; the remake is asked only what a thing is and which ground is high or low.

## Limits

- Films hold the game's pictures: they stay on this PC (`env-assets/compare/`, ignored by git) and are made from the user's ROM.
- Where the scripted player was healed, the page says so.
- No sound yet.

## State

Both films are whole: the original 100 minutes, ours 177, 53 chapters to The End, with 887 shared moments. Our player was healed 829
times, given 1008 gold, its magic filled twice and a save loaded 3 times, so the run proves the way through and not the fairness of the fights.
677 rooms have both films. The room pictures show today's game; the films show the game as it was when each chapter was filmed.

Every room of all sixteen maps has been laid beside the original, and beside the remake where it has one; what was wrong is in issues 0251 and
0253. 115 squares have no picture of ours: 114 are filler in the ROM (the same empty room over and over, blanks, leftover tiles), and `$0E` (4,7) is a
chasm nobody can stand in.

The original's run is prieR57's (TASVideos, CC BY 2.0).
