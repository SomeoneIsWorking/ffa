---
id: 192
title: The rest of the game
status: in-progress
created: 2026-12-23
state_items: S005, S015
---

# 0192: The rest of the game

Goal: every room FFA uses is a designed 3D place, and the game plays through them. The user has asked for all of it to be built with several
workers at once and will look at it when it is done, so nothing waits for approval. Plan 0188 holds the design facts in full; this is the working brief.

## Who builds what

| branch | worktree beside this repository | work |
|---|---|---|
| `fan-map01` | `ffa-map01` | map $01, 64 rooms: halls of the cathedral, mountains, castle yards, waterfalls, gorge |
| `fan-map0e` | `ffa-map0e` | map $0E but for Topple and Wendel: the walled town, the airship, the mountain village, ruins, the great vine, ledges and caves |
| `fan-map0f` | `ffa-map0f` | map $0F: sky ledges, ramparts, the great tree, the tower, ship's hold, the second Wendel, sea caves |
| `fan-play` | `ffa-play` | what does not play yet: story commands, enemy actions, bosses, traps |
| `main` | this one | the room kit for maps $02-$06 (castles) and $08-$0D (caves), then those rooms |

## Design rules, all from the user

- Each thing is modelled as the real object it is. FFA's picture tells what it is; it is never stood up, stretched or laid flat on a box. This went
  wrong for beds, tables, jars, a door and walls. Before calling a thing done, put it beside FFA's picture: same proportions, same parts,
  round things round (a pot's belly curves in, it is no cylinder).
- Shape and brightness serve the place: no wide pale empty surface, no two surfaces that meet in the same picture (they read as two walls or as none),
  no thick thing turned into a thin line. The lit place is what is looked at.
- FFA's look on its own scale: pixel art and palettes, chunky, hand-coloured; Game Boy shades must work as well as colour. DX palettes are not used.
- Nothing is taken or measured from Adventures of Mana. Cliffs are vertical; heights that must meet meet in a slope (issue 0223). Rock has a body: a top, a foot, more than one height.
- What FFA leaves out is invented: land goes on past a map's edge, water runs somewhere, a cliff has something above it. Where FFA's rooms
  contradict each other, invent the land between. Places that join on foot are one place; those reached by a door or stair are places of their own (`apart=1`).
- Look at what an entrance's touch trigger leads to before building it (`scratch/ref/maproute.lua`).
- FFA's walk is kept: `love/app/stage_design_selftest.lua` checks each cell. A `decided` record needs a true reason and is rare.
- A place is dressed by hand. Copying the plan of FFA's cells is where the design starts, not the design.

## How to work

- Read `AGENTS.md`, plan 0188's design rules and `data/diorama/stages/README.md` first, then the worked examples: `0e-wendel.stage`, `0e-topple.stage`,
  `00-hillside.stage`, `04-inn.stage`, and the `love/render/stage_*.lua` modules. Reuse them before modelling anything new. New models go into a module of
  their own, not into the shared files, and new records are registered in `stage_records.lua` in as few lines as possible, so branches merge.
- Work in your own worktree and commit there on your branch, small and often. Do not push, do not touch `main`, and do not edit
  `docs/project-state.md`; say in your report what it should say.
- `python3 tools/capture_scene.py place-MAP-X-ROW[-WIDTH] --colour colour` draws a place: look at every room you make, close up and whole, and fix what
  is wrong before going on. At most one capture at a time for each worker. A lua test runs with `luajit scratch/ref/tests.lua love.app.NAME_selftest`.
- The machine has little free memory. Anything over 1 GB goes through `~/repo/shared/re-harness/tools/build_turn.py --memory MB PROJECT COMMAND`.
  Run `tools/check_love_project.py` before you finish a place, not after every edit.
- `cd` is blocked; use absolute paths, `git -C` and `env -C`. Stage by explicit path. A `feat` or `fix` commit carries a line in a plan, an issue or
  the stages README. No asset taken out of the ROM in git; screenshots of our game are fine (`docs/media/`). No attribution lines in commits. Kill only what you started, by its id.
- Files stay under 700 lines.

## The dungeons (maps $02-$06, $08-$0D)

FFA composes these 521 rooms of one shell, four ways out and about fifty kinds of object, so they are built by a kit instead of one stage file each:

- `data/diorama/dungeons/NAME.dungeon` is one dungeon, the rooms that doors and stairs join whichever maps they lie on. It gives the walls, the floor,
  the hour, the palette of each colour role, and room by room what is invented beyond FFA's picture. `data/diorama/dungeons/README.md` has the format.
- `love/render/kit*.lua` builds a room from FFA's **live** tiles, each kind of thing modelled by hand once. A door that opens, a rock that is dug away or
  stairs that a story uncovers are therefore seen at once, and FFA's own tiles alone say where one walks. This is no conversion of FFA's pictures: a tile names a thing, it does not shape one.
- `love/app/dungeon_selftest.lua` holds every room to that; `tools/capture_scene.py dungeon-NAME[-PAGE] --colour colour` draws a dungeon's rooms side by side.

Map $0E is done: `town_reach_selftest` walks its new places from FFA's landings to their ways out.

Progress: the kit and all 68 dungeons' looks are done; every room is dressed by hand.

Caves dressed: bone-crypt, cliff-cave, cliff-hollow, cove-cave, crab-cave, falls-cave, fang-caves, fire-caves, garudas-lair, golems-pass, gorge-cave, ice-caves,
lava-deep, lava-low, ledge-cave, lost-cave, lost-hollow, lost-pit, marsh-cave, mattock-cave, medusas-cave, medusas-deep, mirror-cave, palm-cave, ravine-caves,
red-dragons-caves, root-cave, sea-cave, shore-hole, silver-mine, south-hollow, southern-passage, spring-cave, torrent-caves, torrent-hole, vine-caves, vine-hollow,
waterfall-shaft: every dungeon that lies on maps $08-$0D. Rock is faceted now (`love/render/kit_rock.lua`): a body with ledges, a jagged lit brow.
FFA draws a pit's sides with its wall pictures turned inward; the kit makes them go down (`KitCave.pits`), not stand up as a wall round a hole.

Castles dressed: Kett's and Davias' mansions, Glaive (gate, east, inner, keep, lost floors), the ramparts' keeps, stair and ward, the airship (planked hull), the arena's cells, Bogard's back room, the cathedral, the desert ruins, the Tower of Dime (a trade to each storey), the giants' hollow, the hermit's tower,
and all nine parts of the Shrine of Mana, each with a floor and a theme of its own. That is every dungeon of maps $02-$06.

Corrected by the user: stairs were turned the wrong way, so one met them at their high end. Stairs in a corner climb or sink sideways into the
wall beside them, as FFA draws them; only those before the far wall climb north.

## The overworld once more

- The hills of map $00 were bare blocks. Their high rock now rises in peaks and their low rock lies strewn with blocks and moss (`growth=crags`,
  `growth=rubble` of map $0F); a peak never rises so high that it hides ground the player walks on behind it (`love/render/stage_crag.lua`).
- Corrected by the user: the bridge from west to east had seams and ugly posts, and its first repair, smooth boards with turned posts, moved
  too far from FFA; FFA's own tile laid on it repeated and was flat. It is a bridge of its own after FFA's: uneven round logs, each different, in
  FFA's pixels, a pixel of gap between them, strung on two thin dark ropes that run on in one line near the tops of the logs and come down to small square stakes in the banks (round pegs with disc tops looked wrong), no rail (`love/render/stage_log_bridge.lua`); the north-south bridges are the same logs lying across the way, three to a cell as FFA draws them, without the rail, posts and arch they had (seen from the camera the arch crowded the northern logs and parted the southern ones). A thing given a body still has to resemble FFA's drawing of it, pixels and all.
- The camera leans a few degrees round the hero as a controller's gyro or the mouse turns, and settles back (the options menu switches it off; `love/app/camera_lean.lua`);
  at the user's wish, so the diorama looks solid. East and west sides of cliffs, which the still camera never saw, are built for it (`Builder:side_faces`).
- Beside the chasm's bridge a block of rock stood before the path; FFA's dark rock there is the ledge's southern edge falling away.
  The same went for some 175 more cells, mostly of the overworld: 170 cells of rock south of a path are a step or two lower now, and where a real cliff
  stands before the way (33 cells) the hero's outline shows through it (`SpriteGpu:draw_behind`).
- The vines are custom 3D ones, at the user's wish, after drawn ends were disliked twice and FFA's tile cut free of its rock showed seams and stray pixels:
  two round stems twine out of the turf, over the edge and down to the foot, folded leaves standing off them; a free vine thins to a tip (`love/render/stage_vine.lua`).
  FFA's own vine, also liked, is the other choice (options menu, setting `ffa_vines`): its tile pixel for pixel, the stem round and
  the leaves lifting off the rock (`love/render/stage_ffa_vine.lua`). It is one skin whose pixels share their corners: built of
  blocks it showed lit steps and cracks when the camera leaned.
- Fire burns, at the user's wish (`love/render/stage_fire.lua`, issue 0252); the drawn flames are the other choice (options menu, setting `drawn_fire`).
- Rock tops in a ruled black frame read as dark squares ("don't bring me joy"). Rough rock now ends in its own broken dark pixels under loose stones, turf in dark leaf; only dressed stone keeps the line (`Builder:brink`, `love/render/stage_crag.lua`).
- Rock had been laid over the lower part of four stairs, so the way looked blocked; a stage that
  does so no longer loads (`love/world/stage_records.lua`), and no peak leans over stairs or a path beside it.

## Played by key presses

`tools/play_story.lua` plays the story from New Game by pressing keys (`tools/story/chapters.lua` is its route), counts every healing and
every coin it is given, and stops where the game does. On 2026-12-24 it
reached The End (177 minutes of play; healed 687 times, given 634 gold, magic filled 2 times; played on from its own saves). It has
found issues 0205 to 0222 and 0224 to 0235;
one of its own shortcuts (the mine cart without its oil) is closed too.

`tools/live_play.py` plays by hand from any of those saves or the title screen: some key presses, a look at the picture, the next
presses. It shows what the script cannot see; its first fight found issue 0236.
