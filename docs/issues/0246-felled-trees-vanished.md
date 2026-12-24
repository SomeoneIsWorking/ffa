---
id: 246
title: A felled tree vanished without a sound and left a flat pale square
status: fixed
symptom: The axe clears a tree in one tick, nothing is heard, and FFA's stump lies on the grass as a square picture on its own pale ground.
tags: love,render,audio,attack,S006
created: 2026-12-24
updated: 2026-12-24
state-items: S006
---

The user (2026-12-24): "we can chop trees, I want some animation and sound for tree chopping".

- `love/game/tree_felling.lua` keeps what an axe just cleared for 84 ticks. The tile and the walk change at once, as in FFA.
- `love/render/stage_felling.lua` draws it: chips, the tree that stood there toppling away from the hero, leaves where it lands, and a
  modelled stump where FFA leaves its stump tile.
- `love/game/wood_sounds.lua` makes the knock and the crash (FFA has none) as its machine would, a square wave and shifted noise.
  They play over the music and follow its volume.
- Crystals and bones an axe breaks in caves and towers give the knock alone.

Seen in the scene `felling-104-100-east-TICKS`; tested by `love/game/tree_felling_selftest.lua`.

The user on the sounds: "Tree falling sound is ok but chopping isnt". The chop's sliding square wave blipped. It is now a crack without
hiss, a short knock of the trunk (tones that form no chord) and a few splinters; the crash is unchanged.

The user next: "Also like cutting bushes with the sickle, animation and sound". The only picture a sickle cuts in FFA is `$45`, the marsh's big
leaves (115 of them). The plant now comes apart into its own leaves, which fly, lie and wither among shreds, with a swish and the tearing of
stalks; short stubble stays on the marsh's ground instead of a square of FFA's grass.
"Animation is good but again the sound" (a swish of filtered noise hisses), then of a run of short ringing snaps: "It's like nut cracking sound
not leaves being cut". Leaves are too many small tears for a made-up voice, so these are recordings: three takes of a plant being cut, public
domain (`data/sounds/README.md`), one after the other.
