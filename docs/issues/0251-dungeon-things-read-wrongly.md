---
id: 251
title: Coffins, creepers, tusks, braziers, wells and more had been read wrongly in dungeons and towns
status: fixed
created: 2026-12-24
state_items: S005
---

# 0251: Coffins, creepers, tusks, braziers, wells and more had been read wrongly

Found by laying the rooms of maps `$02`-`$09` beside Adventures of Mana (plan 0196). FFA draws these in 16 pixels, and the kit had guessed.

| picture | was | is |
|---|---|---|
| cave `$47` | heap of rocks | broad-leaved plant, which FFA's sickle cuts |
| cave `$5c` | skull and bones | creeper, which FFA's axe cuts |
| cave `$5a` | thin dark spikes | tusks |
| cave `$4f` `$5f` | sharp stalagmites | two round-headed lumps of rock |
| cave `$5e`, castle `$2e` | stone post with iron rings | wooden post |
| castle `$44`, `$6a` | six-sided button | coffin; `$6a` only its lid, in the floor |
| castle `$37` | stone pyramid | crystal pyramid |
| castle `$22` `$23` | dead briar | sparks between the pyramids |
| castle `$56` `$57` | desk two cells wide | one tablet standing across two cells |
| castle `$2f` `$0a` | floor tiles | one woven carpet |
| castle `$3b` `$5e`, `$01` | ice crystals, rubble | fir, and the stump an axe leaves |
| cave `$0b` | mud, ooze or lava | water |
| cave `$22` `$23` | ooze in three dungeons | lava everywhere |
| cave `$41` | rubble | a heap of bones |
| cave `$44` | rubble | flowers |
| both `$16` | wide fire bowl on three legs | standing brazier: foot, slim column, flared cup, tall flame |
| town `$0a` | barrel of rainwater | stone well (record `townwell`) |

Cracks in a floor no longer show through the carpet on it, and a rail that ends against another meets it.

The user on the first of these pictures: the sparks looked wrong (they read as barbed wire), and the old bowls "look like BBQ things". FFA has two
pictures of its sparks, a four-pointed star and a small eight-pointed one; both are in every cell now and take turns, so they twinkle
(`StageModels.TURNS`). The brazier has the shape the user showed for what FFA aimed at.

On map `$00`, from the same comparison: rocks invented in the northern sea stood on the southern shore, since the world is round (z -7 is drawn at
z 121): taken away or made low. The river along the wood at rows 86-88 no longer hides behind crags. Crystals invented outside the desert are
shrubs or stones.

Map `$0F`, laid beside the original alone (few of its rooms are matched in Adventures of Mana): the leafy lumps on the strand below the
sea cliff ($1a, Wendel's hedge) had been built as firs and are shrubs now.

The same tile in the towns (`$1a`: Wendel, Jadd, Menos, the cathedral's porch and garden gallery) had been built as clipped hedges. Adventures of
Mana has beds of flowers in those places, so a `hedge` is a low bed of leaves with blossoms standing over it now.
