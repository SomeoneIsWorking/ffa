---
id: 199
title: Spells of light
status: active
created: 2026-12-25
state_items: S005
---

# 0199: Spells of light

The user: "I was wondering if we can make better looking spells". FFA draws all eight in one ramp of orange, Fire, Lightning and the
Nuke as small pictures.

- Each spell has a palette of its own (data/palettes/colour.txt), a body made of light, sparks it leaves in the air and a glow on the
  ground: a charge that gathers in the hand, a ball of fire, a spear of ice with splinters, a crooked bolt, a boiling sun, and an impact
  for each (`love/render/spell_light.lua`, `love/app/spell_sparks.lua`).
- Mute's and Sleep's pictures are figures, so FFA's drawing stays and takes its own colours and a breath of light about it.
- FFA's own pictures stay as a choice in the options menu ("Spells"), as with vines and fire.
- Where a spell flies, how long it lasts and what it hits do not change.

## Hits and deaths

The user: "Enemy hurt and enemy death effects".

- A struck creature or boss is white for a moment, shakes, and throws a spiked flash and splinters the way the blow drives it.
- A creature that falls lets go of its own pixels, white hot, which fly off, drop and lie a moment (`love/render/shatter.lua`), in a
  breath of light.
- The user: "Don't copy what the game does because it renders pixels missing when getting damaged and dying, you can make better
  effects". So no figure loses a part of itself. The hero no longer blinks out of sight: a blow turns them white, shakes them and throws
  sparks, and they pale in turns while nothing can touch them. A dying boss stands whole in its last living pose, shakes harder and
  harder, bursts into flame here and there, and then every part flies to pieces at once. The level-up window waits for the pieces.
- A script's screen flash is a light that flares up and goes out, for FFA's reversed palettes.
- `love/app/blow_effects.lua` only watches the fight; how long an enemy recoils and when it dies do not change.
- Looked at in colour and in Game Boy shades with the capture scenes `spell-N-TICKS`, `fall-TICKS`, `hurt-TICKS` and
  `bossfall-ID-TICKS` (bosses 0, 5, 9 and 14 fallen).
