---
id: 188
title: A hand-designed 3D overworld that reads as FFA, starting at the hut and the waterfall
status: in-progress
created: 2026-12-22
state_items: S005, S015
---

## Request

Asked for in October 2026 and again on 2026-12-22, when the user wanted a fresh attempt by a separate
agent after judging that the October one could not do it. Reworded:

- A 3D world that is a believable, playable place and is recognisable as FFA at once: FFA's pixel art and
  colours on every surface, seen as a miniature diorama (tilt-shift, raised three-quarter camera, ~58°).
- Colour is a switch between Game Boy shades and palettes authored by hand. DX is inspiration only; its
  palettes are never extracted or patched in.
- Cliffs are vertical. Walked ground is level wherever it can be; where two heights must meet it is an even slope, never low steps, and stairs stand only where FFA has them (the user, issue 0223).
- The map is tile blocks, one simple shape per (x, layer, z) cell: a cube, a low cube, a wedge cut
  corner to corner (an angled cliff), and a slope from a top edge to the opposite bottom edge (a roof).
  They are geometry carrying FFA's pictures, not voxels. A hut is one wall block and a roof block.
- Heights are read from FFA's picture (row = z - y): a vine or waterfall N tiles long is an N-cell drop,
  and that count is exact. FFA draws one waterfall, not AoM's two tiers.
- AoM is for ideas only and is not to be copied.
- 2026-12-22, while the design was under way: FFA's map does not join up as one place (the waterfall's
  beginning, for one, is missing), so the map needs invention of its own. The user doubted that following
  even AoM's 3D map would settle it, since a one-to-one copy is not wanted either.
- 2026-12-22: the water may be made pretty, beyond what FFA draws.

## What is ruled out

Converting FFA to 3D by rule failed every time and the user expects it always will: rules over FFA's
picture, un-projection, geometry derived from AoM, automatic rock fill (see issue 0187). They gave rock
in front of the hut, a waterfall with no source, pits and teeth. No editor or pipeline in place of a map.
Tools that draw or check a layout someone designed are fine.

## Design

`data/diorama/stages/00-hillside.stage` is the map: a plan of areas with levels, angled cliffs, climbs,
falls, huts and plants, with its reading of FFA's picture and its decisions written at the top. It covers
map $00 rooms x 6-8, y 3-5, the area that does hold the hut, the vines and the waterfall.

- What stands in it is `love/render/stage_models.lua` (hut, conifers, desert plants, vines, steps,
  boulders, grass) and `love/render/stage_furniture.lua` (indoors), each modelled as the thing it is.
- The desert (11) is the high ground and every rock below its edge is a cliff going down from it: 5 to
  the top ledge and the lower hut's ledge (6), 9 to the eastern ledges (2), 12 to the river. Only the upper
  hut's hill (16) stands above it. Its edge lies where FFA draws it, zigzag included.
- The hill obeys row = z - level exactly: ledges at 6, 5, 4, 2, 2 and 0 over a landing at 0, and all
  nine vines in view (6, 4, 2, 1, 3, 3, 2, 2, 3 tiles) agree, as does the 12-tile fall.
- Invented: a lake in the desert, level with it, that feeds the fall (FFA's bump in the edge is its bay);
  the wood behind the top ledge and the ravine below the zigzag, which fill the four rows FFA has no room
  for; a pool the fall lands in, set back beside the hut's hill; a two-high step
  with stairs in the south-east meadow, because two of FFA's vines put its two ends at -1 and -3, with a
  two-high fall in the narrow river beside it; a bank wall below the landing.
- Changed: the desert is one level, so the cliffs behind the ledges are taller than FFA draws them.
- `06-bogards-house.stage` is the room behind the hut's door, with Bogard in it. Before it, entering the
  door stopped the game.
- Actors keep FFA's own picture coordinates and the stage places them in 3D (`Stage:lift`), so walking,
  triggers and spawns stay FFA's. The walked ground agrees with FFA's collision in all but 6 of 720 cells.

## Phases

1. Read FFA's picture and decide what each part is. Done.
2. Design the areas and heights by hand in a tracked file. Done.
3. Render at the game's camera, review as a player would, fix. Done
   (`tools/capture_scene.py hill-whole hill-hut ...`).
4. In the game, with the player walking it. Done: the New Game spawn stands in its meadow, and
   `love/app/hillside_walk_selftest.lua` climbs to the hut.
5. Show the user one result beside FFA's picture; take corrections as design facts, below.
6. The land south of the hill, rooms (6..8, 6..7): done 2026-12-22, in the same stage file. The wood on its
   low cliff, the lake and its stream, the pond, the shrubs, Topple behind its palisade, and the river
   with a bridge. FFA's heights disagree by two between the strip under the vine (-3) and the meadow (-1);
   the river is three wide there and the bridge climbs.
7. One world out of many files. Done 2026-12-23: the outdoor stage files of a map are sheets of one place, drawn and
   built in chunks near the camera (30 chunks of the hillside, 50 ms each on average, 3 ms of each frame ahead of the
   player). `seam` and `join` are gone: a step between a designed room and an AoM-drafted one has no height to climb.
   `love/app/stage_design_selftest.lua` holds every designed room to FFA's collision, steps and plants, and the sheets to
   each other. `data/diorama/stages/README.md` is the guide for drawing one.
8. The rest of the overworld, sheet by sheet, each drawn by hand by one designer and reviewed as a player would:
   - first the four round the hillside: north (desert, rooms 6-9, 0-2), east (9-12, 3-7), south (4-8, 8-10), west (3-5, 2-7);
   - then outward to the coasts. The AoM-drafted rooms go as they are covered.
   - South done 2026-12-23, `00-south.stage`, rooms (3..8, 8..10): the great lake with its islands and rivers, Menos behind its
     palisade, the sands with their pool and palms, and the vine's shelf. FFA's black band is a chasm: its room's script and the
     people of Menos tell of a valley full of poison gas, so vapour lies on its dark floor (`love/render/stage_chasm.lua`, record
     `vapour`; palms in `love/render/stage_grove.lua`). The chasm goes on north into the west sheet at x 39-40. The hillside's
     `pond` is now -1.25, level with the rivers it joins. The vapour does not yet clear with script flag 05.0. No east-west
     bridge lies in these rooms; the nearest is at row 92.
   - The castle (`love/render/stage_castle.lua`, record `castle`) is a model for every castle front of FFA's overworld: brick wall, two round
     towers, battlements, a deck with a hall, and an arched door or a gate with a portcullis. Width, towers, height and gate follow the record.
   - The snowfield is one ground (`snowfield`, level 11, row 4): 1380 connected cells of FFA's snow, no climb on any of them. `love/render/stage_snow.lua`
     draws the wind's ripples on it and FFA's bare dead stump (`deadwood`).
   - North, `00-north.stage`, built 2026-12-23: the desert to its sea cliff, the mountain behind the upper hut, the crags and the gorge, the
     snow hut, and the castle, which is the gatehouse of Ish (its door loads $0F(3,7)). The planks in the bay are the Chocobot's landing, built
     as a pier. High rock north of a walk is no trouble; rock south of one stays under 1.6 levels a cell, or it hides the player.
     Ish has no authored rooms and the pier's `script_0474` uses Chocobot modes that are not ported, so both stay closed:
     `RoomTouch.is_open` holds the player at the threshold of any place that is not built, and it opens by itself once it is.
     Beaches and ledges can leave a room one free tile for its actors: the spawn draw goes on until it finds it, as the original's
     loop at $454b does, instead of stopping the game after 256 draws (found walking onto the southern jetty).
     The gangway between snowfield and upland is walked both ways; its story showed that scripts ended at their first loop (issue 0191).
   - East done 2026-12-23 (`00-east.stage`): the desert's end over the gorge, the lake and its streams, two caves, the upland (level 4, row 3),
     the snowfield's southern end, the castle on its plateau (9, row 7) and the hut's field. The low river (-3.25) now ends: it goes under the
     mountain through a cave. New records: `cave`, `footbridge`; snow lips, snowy shrubs and pines are `love/render/stage_frost.lua`.
     Open: FFA's shrubs now block as they do in FFA, so the way from the meadow to Topple goes round through rooms (11,8), (10,8) and (9,8), which
     the south-eastern sheet holds.
   - West done 2026-12-23, `00-west.stage`, rooms (3..5, 2..7): the western mountains by FFA's own counts, from the low land
     (-1) to the top meadow (24), with the second great fall (18) out of an invented tarn at 17, the plank bridge under it
     (record `span`), two huts on their ledges, the cave, the lake and the chasm's head. The vine to the hut by the river is
     three tiles longer than its drop: where FFA moves it sideways it is a balcony. The top meadow's south-east corner is given
     up for the hut below it. Thistles, flowers, ivy and the bridge are `love/render/stage_highland.lua`.
   - Far south done 2026-12-23, `00-farsouth.stage`, rooms (3..8, 11..15): the southern plain with its ridges, the forest maze on
     one-high banks, three huts, the pool, the rivers with their bridges, the palm coast with its jetty, and the sea, which goes on
     six cells past FFA's last row. The two eastern caves are skulls (`cave x z skull`, `love/render/stage_skull.lua`); a `jetty`
     may now have its bank on either side. Open: the caves, huts and the jetty were not tried in play.
   - North-east done 2026-12-23, `00-northeast.stage`, rooms (10..12, 0..2) and (13..15, 0..4): the snowfield with its ridges, the gorge, the shell
     beach and the island off it. FFA's planks at x 106 are the snowfield's one way on foot: a timber stair down the cliff and a hung deck to the
     upland (`love/render/stage_gangway.lua`, record `gangway`). $49 is shell sand (`beach`, -1, `growth=shells`) and $1b an ammonite (plant
     `shell`), both in `love/render/stage_shore.lua` with the boulder ($3b) and the shut door of (154, 4) (record `vault`, wants the Bone Key).
     Given up: the snow's rows 37-38 at x 130-136, which lie on the world cells of the beach's rows 42-43; the next sheet starts there at z 41.
     The mountain between beach and snow climbs in terraces low enough to see a player over; on row 22 (x 132-138) his legs are still hidden.
     Open: the Chocobot's landings (x 143, rows 7-9; x 157, row 21), and no test yet breaks a boulder on a stage.
   - South-east done 2026-12-23, `00-southeast.stage`, rooms (9..12, 8..11): the shrub fields, the end of the shelf, Kett's manor (its door loads
     map $03) in its overgrown garden, the marsh east of the river, the hut, the two ledges and the marsh cave. FFA's $24 is wild wet ground
     here: sedge with invented pools the player wades through, cattails, and $45 as a big-leaved plant (`love/render/stage_marsh.lua`, records
     `pool` and `marshleaf`, area option `growth=`). Topple is walked to again, over FFA's 25 rooms; `authored_reach_selftest` now
     runs room (9,8)'s exit story (a music change) instead of refusing it, and the walk through the whole App reads that room's cry for help.
     `cave_route_selftest` now enters the Mattock cave at 00(9,5), as FFA does: its shrubs close 00(9,6)'s mouth to the spawn.
     Open: Kett's and the Cave of Marsh have no authored rooms, so their doors stay closed.
   - East coast done 2026-12-23, `00-eastcoast.stage`, rooms (13..15, 5..10): the river's square bends round their green, the marsh's
     eastern half and the green strip by the sea. The river now begins: the snow's water falls twelve from a pool at the snowfield's edge
     (two cells of the north-eastern sheet) and passes under a log bridge; row 42 (x 131, 135-138) is given up for it and the cliff's terraces.
     The marsh's parts differ: open water, reeds round an island of firs, dead mud before the cave, lily pools (`love/render/stage_mire.lua`:
     `growth=dead` and the plant `snag`). FFA's $3b at x 142-148 are boulders. Open: the cave (145, 65) to map $09 and the Chocobot's
     landing (135, 52) hold the player outside; the shell beach is reached only by that landing. The ridge at x 131-137, z 87 (3, south
     sheet) hides the player on the marsh's row 86.
   - North-west done 2026-12-23, `00-northwest.stage`, rooms (0..5, 0..1) and (0..2, 2..7): the shore tableland (4) with its hut and the
     cove below it, the northern alp (17, west's own), the croft (4), the open western grass (-1) with its beach and crags, and the
     head of the south-western ledge. FFA joins the alp to the top meadow by a pass although they lie 7 levels and 12 picture rows apart: record `trail`
     lays each of the pass's nine rows over two or three cells, so the walker covers the ground there about twice as fast. The small wood west of the
     top meadow is given up, as it would hide the croft,
     and so is the grass right behind the palace (x 11-19, rows 60-62), which its domes hide.
   - Southwest done 2026-12-23, `00-southwest.stage`, rooms (0..2, 8..15): the palace in the sands (0E(1,5)) at the end of its paved avenue of
     palms, the western sea with its landing, the shop under the rock, the mesas, the oasis, and the far island with its cave and shaft.
     The castle has a `style=palace` (`love/render/stage_palace.lua`: glazed domes, banners); what lies on the sands is
     `love/render/stage_sands.lua`. In play the palace and the shop open; the island's cave and shaft and the landing hold the player outside.
     Open: the cave at (27, row 97) that the figure of eight round two palms opens has no mouth in the rock when the story draws it.
   - Far south-east done 2026-12-23, `00-farsoutheast.stage`, rooms (9..15, 12..15) and (13..15, 11): the fir wood on banks grown with bracken,
     its trees out of line and of all ages; Wendel (its gate loads $0E(1,7)) on a quay in its moat, with a drawbridge on chains, slate roofs, banners
     and a bell (`love/render/stage_moat.lua`, `love/render/stage_forest.lua`; records `drawbridge`, `coping`, `grown`, castle option `bell=1`);
     the crags with their scree and boulders; the beach below the stairs; the range on the world's southern edge.
     On designed ground a step of up to a half is walked over (`love/world/terrain.lua`): the knoll before the beach stairs and the drawbridge
     use it. Wendel and the three huts are entered; the cave and the landing hold the player, since what they lead to is not built.

### Heights across the world (2026-12-23)

Counted over FFA's whole overworld: 80 separate walkable grounds, 37 vines and stairs between them, and only one place
where the counts contradict each other, which the climbing bridge already settles. So the heights are chosen, by these rules:

- All low land is one ground: level -1, row -1 (`plain`), from the hillside's meadow to the southern and eastern coasts.
  Rivers run in it at -1.25 to -1.5.
- The desert is 11, row 4, everywhere.
- The western mountains climb by FFA's own counts to about 24 above their foot.
- Where grounds of different `row` meet north to south, the rock between them in FFA's picture is the room for the shift.

   - All twelve sheets joined 2026-12-23: every room of map $00 is drawn, all picture cells are checked together, every room was entered.
     Open in the look: boxy hills on the south shore and the west coast, plain high walls (x 30-33 in the west, the long ridge at
     x 149-150), grass meeting sand in square steps, the deep shadow on the shell coast's west, the huts' outside (parked by the user).
9. The insides, place by place: Topple and Wendel first, then the castles and caves. Until then an unbuilt door stays shut.
   Done: Topple (`data/diorama/stages/0e-topple.stage`) and the six rooms all villages' houses share (`02-*`, `03-*`, `04-*`), whose drafted
   rooms are gone. A room no larger than FFA's screen is shown whole and the camera stays still. Wendel (`0e-wendel.stage`): walled, in its
   moat, the cathedral's front standing north of the wall. Next: the cathedral's inside (map $01 room (1,5) on), then the town at 0E(0..2,3..5) and Jadd.
   Corrected by the user: beds (FFA's bed picture laid flat on a box). A bed is a bedstead with a head and a foot, a pillow, a turned-down
   sheet and a blanket; tables and stools are boarded wood. No furniture wears FFA's top view of itself as a lid.
   Corrected by the user, four times: a room's walls. What failed: one brick picture on top and face (two walls), thin cut walls (thick walls
   made into lines), broad pale capstones (the brightest and emptiest thing on screen, the colour of the background). What stands: thick walls whose
   tops are dark masonry sinking into a dark surround, a lit timber along their inner edge, and a tall warm far wall, plaster and timber in a
   village house and logs in a hut. The lit room is what is looked at (`walls`, `love/render/stage_room.lua`).
   Corrected by the user: Bogard's back door (FFA's shutter picture pleated like a curtain). It is a double door of oak in a stone arch.
   And the jars (tall narrow vases): FFA's are wide squat pots, pale, stepped up to a broad open mouth, the belly rounding
   in to a small foot (not a cylinder), a dotted band on its front.

### Map $01, place by place (2026-12-23)

- Halls, porch and temple: `01-star-hall`, `01-*-gallery`, `01-cathedral-porch`, `01-temple-front`.
- Mountain ledges: `01-two-caves`, `01-three-doors`, `01-stair-ledges`, `01-ravine-path`, `01-snow-ledge`, `01-sand-bowl`.
  Their high rock is `growth=crags`, their low rock `growth=rubble`, as on the overworld.
- Mountain meadows and arenas: `01-peak-pass`, `01-den-hollow`, `01-vine-arena`, `01-cloud-ridge`; the cavern `01-kraken-bridge`.
- Castle tops and gardens: `01-wall-walk`, `01-tower-top`, `01-pond-garden`, `01-floor-of-falls`.
- `01-glaive-castle` is twelve rooms in one place, `01-gate-arena` the court behind its gate. Room (6, 6) has no script and nothing loads it: not built.
- `stage_story_selftest` holds the landings and the tiles its stories change; the drafts of its eight rooms are gone.

## Review notes, 2026-12-22 (another agent's, not the user's)

- Enemies started on the river bank with their bodies over the water. Fixed: on a stage a random spawn
  passes FFA's own test of the object's lower half (`love/game/room_spawn_placement.lua`).
- Rock tops and faces looked alike. Fixed: tops are a shade lighter, with a dark edge above a drop.
- The south-west trees stood on flat ground. Fixed: low ledges with a front cliff, as FFA draws them.
- The hut's one-block wall is squashed by the camera. A stretched wall was shown to the
  user and rejected (below).

## The user's corrections

- 2026-12-22: the taller-wall picture was rejected as a flat, static answer. The hut has to be understood
  as what it is and built that way, and the same goes for everything in the map. Taken as the rule: each
  thing is designed as a real object with its own depth, parts, scale and behaviour, and FFA's picture
  tells what it is; a picture stood upright or stretched is not a design. Done for the hillside and
  Bogard's house on 2026-12-22.
- 2026-12-22: the rock between the two upper ledges and the desert, with the zigzag right edge, is a cliff
  going down from the desert, not a wall standing above it. The user said that of the part they circled;
  reading FFA's picture the same holds for the whole band south of the desert (the straight stretch, the
  bump, the peaks by the last ledges), so all of it was rebuilt. The upper hut's hill is a real rise: its
  stairs climb from the desert.
- 2026-12-22: the user still did not like the hut's exterior; they did not say what. Judged against FFA's
  picture: the roof read as red corrugated metal and was twice the wall, it hid the round top of the door,
  and the logs read as black stripes. Rebuilt as a log cabin with about as much wall as roof, the whole
  round-topped door in view, honey-coloured logs on a stone footing and two lapped courses of red-brown boards.
- 2026-12-22: the hut can wait; the user will come back to it. The vines were to be reworked, then the rest of
  the game built. The vines were spikes mixed with a flat, pale cut-out. Now: FFA's winding stem with one
  round leaf to the right and one to the left in each tile, standing off the rock with their shadow on it.
- 2026-12-22: the hatched strip behind the palisade in room (8,7), first built as a grain field with a gate, is
  a village entrance: put a small overworld village there, Final Fantasy style. Built as Topple, which the gap
  loads: four houses smaller than the hero with Topple's roofs, kettle, INN and sword signs, a well, an arch.
  Taken as a rule: before building a thing, look at what its touch trigger leads to.
- 2026-12-22: the small Topple is liked ("looks cute").
- 2026-12-22: the user holds that FFA's map cannot practically be reshaped to interconnect, though the result so
  far "isn't horrible". Splitting the world into separate dioramas with transitions at natural borders was
  proposed and refused. The world stays one continuous place; where FFA contradicts itself, invent the land
  between, as with the lake, the wood and the climbing bridge.

## Doubtful looks put right (2026-12-26)

- Iflyte's hall stands over a lake of lava (`lava=1`, palette `magma`), as deep as the two rows of rock FFA draws under its floor.
- In the overworld's north-west the rock beside the paths climbs in smaller steps; the ruin in the Mana wood has its merlons again; the sand
  bowl's two rocks have a point each, as FFA draws them; creepers hung where FFA has none are gone; a lone piece of fence runs the way
  of the fence it was left of.
- Looked at in colour: the lava hall, the sand bowl, the north-west and the ruin. The smaller changes to single cells were not.
