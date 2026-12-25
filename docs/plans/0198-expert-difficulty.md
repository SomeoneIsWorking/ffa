---
id: 198
title: Expert difficulty with a curve that climbs
status: active
created: 2026-12-25
state_items: S017
---

# 0198: Expert difficulty with a curve that climbs

The user offered it: "you can add expert difficulty that buffs enemies but the game's difficulty curve is not smooth, early on the bee
enemies are a menace for example while late game is a breeze", "and the ghost jellies and the flowers that poison you, early game menaces,
also if you get "mog"ed it's like a death sentence since you have 0 armor and can't heal".

- A row in the options menu: Difficulty, Normal (FFA's own numbers, untouched) or Expert.
- Expert does not raise everything alike. Early enemies stay as they are, and the named early menaces (bees, ghost jellies, the flowers
  that poison) hit a little less hard; from the middle of the story on, enemies and bosses gain health and strength step by step.
- The Moogle spell is the same death sentence at any time: in Expert it wears off sooner or leaves some defence.
- What an enemy gains is by where it lives in the story, never by the hero's level, so growing stronger always helps.

## Built

`love/game/difficulty.lua`; the row "Difficulty" in the options menu, which may be changed at any time.

- FFA's own tables say how far on an enemy lives: the experience it gives, for a boss how hard it hits.
- An early enemy's blow takes a third of the player's health at most; poison takes half as much and never the last health; a Moogle keeps
  half its defence and is itself again in half the time.
- From there the climb: the last enemies hit with half again the power and bear four times the damage, the last bosses with a quarter
  more power and half again the health.

Worked out from FFA's tables and the hero of our story saves, not played. One early shot takes 25 of a new hero's 19 health in Normal and 7
in Expert. At level 40 nearly every enemy falls to one blow in Normal and to three or four in Expert, and its touch takes a quarter to two
fifths of the health instead of an eighth to a fifth.

Left: a person playing it.
