---
id: 50
title: raise= on a shaded object makes a comb, and the worst-looking cells were mis-read tiles
status: resolved
symptom: The overworld diorama looked awful — every tree a bundle of stalks, every cliff a forest of grey pillars with daylight between them, and water standing up out of the lake.
tags: hd2d,authoring,shapes,voxel,models,outdoor,town
created: 2026-08-12
updated: 2026-08-21
---

## The symptom

Rendered `map $00 (0,8)` and `(5,6)`: the cliff masses were combs of separate pillars, the `$47`
trees were hairbrushes, and low brown stumps stood along the shore. Screenshots in
`scratch/screenshots/weave/base-*.png` (before) and `w2-*.png` (after).

## Two distinct causes, and neither is "the voxel technique is wrong"

**CORRECTION, measured after the fact.** This section originally said all of these were combs —
that every one of them had daylight punched through it. That is true of the CLIFFS and false of
the tree, the spire, the cone and the boulder. `comb_check.py` (instrument I018) scores the raised
mask of outdoor `$47` at 1 component and 0 HOLES: it was a solid prism, not a bundle of stalks.
Re-authoring `$47` back to `voxel h=1.15 raise=1,2,3` and rendering map $00 (15,13) shows what it
really was — a solid canopy standing on a streaked skirt
(`scratch/screenshots/weave/ab-47-old-crop.png`). **There are two defects, not one**, and the
woven models were the right fix for both; the reason given below was only right for the first.

  1. a fragmented mask — real daylight through the object. Cliffs `$41` (35 holes), `$31` (58),
     and the flame `$16` (8 components, 4 loners).
  2. a SOLID prism 1.15 cells tall whose vertical sides are `paint=tile` smearing the top pixel
     downwards. Nothing is wrong with the mask; the object is simply a striped stump. `$47`,
     `$4f`, `$37`, `$3b`.

**1. `raise=` assumes the tile's colour indices split into OBJECT and FLOOR. On a shaded object
they do not.** `raise=1,2,3` leaves index 0 flat. That is right for a tree drawn over plain grass,
where index 0 *is* the grass. It is wrong for a craggy cliff face, where index 0 is the SUNLIT TOP
of each crag — scattered right across the tile. Dropping it punches holes through the middle of
the object and leaves the rest standing as separate columns. No choice of `raise=` fixes it,
because the tile's light and dark are **shading**, not object-and-floor. Issue #49 already proved
the mask cannot be derived; this is the stronger statement — for a shaded solid there is no
correct mask at all, and the height has to be authored as a model.

Hand-woven replacements, all `paint=tile` so the surface is still the game's own pixels:

    cliff.vxt      a plateau, top broken a voxel or two, IDENTICAL in every copy so
                   adjacent cliff cells butt together without a seam
    broadleaf.vxt  a broad crown, blunter than conifer.vxt and taller than bush.vxt
    boulder.vxt    a squat dome with a shoulder — the one thing about a rock that a
                   top-down tile cannot say is that it is round
    barrels.vxt    two cylinders with a rim proud of the lid, not touching
    thicket.vxt    a rosette, falling in NOTCHED steps so the blade gaps survive

**2. Three tiles were authored from a guess at what they depict, and the guess was wrong.** Looking
at them (contact sheet, `metatile_sheet.py --map 00 --room 0,8`) settled all three in one glance:

    $5b  authored 'low growth', voxel h=0.30    it is WATER — blue ripples.  151 cells were
                                                standing up out of the lake
    $7c  authored 'low scrub',  voxel h=0.40    it is plain grass with a few tufts
    $4f  authored 'stones',     voxel h=0.40    it is two barrels standing on grass
    $64  authored 'canopy',     voxel h=1.20    it is a cliff face with a grass fringe

`$51` had no outdoor line at all and fell through to the `*` room-border block, which drew 665
cells of solid cliff as a 0.34 kerb — the same shape of mistake as issue #48, in the other
direction.

## The same mis-reading in the town tileset ($0e/$0f)

Rendering one town room found the identical class of bug, twice over:

    $79 $06 $07 $16 $17   authored 'wall', h=1.15   they are WATER. The river through
                                                    map $0e stood up as a blue slab
    $64                   authored from a colour    it is SKY. $53/$54/$63/$64 are a 2x2
                          histogram, h=1.15         cloud block, the void past a
                                                    battlement. 519 cells, a step in mid-air
    $53 $54               no town line at all       fell through the `*` room-border block
                                                    and drew clouds as 0.34 kerbs

Town does not use `$50..$55` as room borders either — in this tileset they are black filler,
brick, cloud and a grass slope. That is now the SECOND tileset where the `*` block reached into
indices that mean something else (issue #48 was the first), and the pattern is worth stating:
**the `*` block is only safe for indices whose STRUCTURAL role is the same everywhere, and
whether that holds has to be checked per tileset, by looking.**

The black tiles ($03 $0c $11 $12 $21 $22 $23 $2f $30 $3f $40..$42 $50 $51) were checked too and
left alone: rendered in the blackest town room, map $0e (4,6), they read as a flat dark void
beyond the wall, which is what they are.

## The cliff had no corners

`$30 $32 $33 $40 $52 $53 $60 $61 $62 $63` — about 1900 cells — were `flat`, so a cliff plateau
stopped dead at the last full-rock cell and the diagonal tiles beside it stayed on the ground. The
mass had a straight edge wherever the map turns a corner, which is every corner it has.

Three wedges, `cliff_nw` / `cliff_se` / `cliff_sw`, each **masked from `cliff.vxt` rather than
re-carved** so a wedge butted against a full cliff cell continues the same broken crown with no
seam. No `floor=`: half the cell IS the ground the cliff stands next to, so its own picture belongs
underneath. Not a ramp — the collision data has no way up, and a slope would invent one.

**The orientation was run against both classes, not reasoned about.** A wrong mask raises the
GRASS half instead of the rock half, and because `paint=tile` colours each column from the pixel
above it, that shows as green vertical faces standing out of the lawn. Deliberately flipping
`cliff_sw` to the NE half and re-rendering map $00 (15,0) produced exactly that — 23629 of 691200
pixels changed, green wedges along the bottom edge and bottom-left. The shipped orientation raises
only grey. Restoring the file reproduced the pre-flip PNG to 0 differing pixels.

## $0c and $1c are one urn, not two objects

88 cells each, authored as two unrelated 1.15-high extrusions, so every jar in the interiors had a
seam across its middle. In every room that has them the `$1c` sits directly below the `$0c` —
checked before carving, 4 of 4 in map $02 (7,5) — which is the same two-cell arrangement as the
bed's `$0f`/`$1f`. `vessel.vxt` is a 16-wide by 32-DEEP height grid placed with `group=urn`.

The first carve pinched the body to a half-width of 3 and rendered as a standing LAMP: a thin dark
stalk under a bright flared cap. A jar's body is not much narrower than its shoulder; the taper is
gentle and it is the FOOT that pinches. That is now written into the plan, because it is invisible
in the text grid and obvious in the render.

At the time, compact height grids topped out at 15 voxels because each height was one hexadecimal
character. The authoring format now also accepts whitespace-separated decimal heights up to 256,
the `.vox` XYZI coordinate limit. The urn remains wide-and-low because its rendered silhouette,
not the old text-format limit, calls for it.

## A duplicate slipped in, and the warning caught it

The cliff-corner commit added `00,01 $32` and `$33` lines claiming those tiles had none. They both
did. `--diorama` printed `re-authors map $00 metatile $33 (first at line 172) — the later entry
wins` on the next run and the placement loader's duplicate counter is now back to 0. The lesson is
narrow but real: `grep` for the tile in the whole file before adding a line, not just in the block
being edited — the same index can appear in a themed block and again in a generated worklist block
hundreds of lines away.

## --tune and --weave were reading the wrong room

Found while starting this work and worked around instead of fixed, which was the wrong call — it
cost a plan file headed `Map $07` for a map $00 tile before I noticed. With `--rom-room MAP:X,Y`:

* `report_tuning` printed the SCENE's grid under the MACHINE's room name, and classified every
  metatile against the machine's map table — "74 metatiles defined for this map" is map $07's
  count printed over map $00's room, and every `walkable`/`water`/`wall-like` beside it was the
  wrong map's collision byte.
* `--weave` searched `snap.room.tiles` — the machine's grid — for the requested metatile, then
  indexed the position it found into `scene.art`, the ROM room's art. The plan could be seeded
  from a cell that is not that metatile at all.

Fixed in `src/main.cpp` by building a `subject` snapshot whose room identity and tiles come from
the scene when `--rom-room` is in play. Verified: `--rom-room 00:0,8 --tune` now says
`map $00 room (0,8) — 128 metatiles` and `--weave '$47'` writes `# Map $00 metatile $47`.

## What to take from this

* **A discriminator has to be scored against renders, not against beliefs.** Validating I018 I
  labelled five tiles "renders fine" from memory; two of them were not fine and one, `$16`, is a
  flame that had been extruded 0.30 high with its bright core standing out as a separate chip. It
  is now `upright face=camera`, which is what the placement exists for. The tool disagreeing with
  me was right twice and wrong four times, and I could only tell which by rendering each one.
* **A `raise=` subset is a claim that the tile is an object ON a floor.** If the tile is a shaded
  solid that fills its cell, the honest answers are `raise=0,1,2,3` (a block) or a woven model —
  never a subset.
* **Look at the tile before authoring a name for it.** Four of the outdoor lines carried a comment
  naming something the picture is not, and each wrong name produced a wrong shape.
* Coverage stayed at 100.0% of the playable world through every one of these bugs. The census
  counts placements, not whether a placement is right, and says so — but it means a number that
  looks finished is worth nothing as evidence about how it looks.

### Resolution correction (2026-08-21)

The map-wide plateau/corner family was the same automated error in a different file: repeating one
near-solid cell wherever a cliff-like tile occurred produced wall blocks and could turn unrelated
castle art into cliffs. It is gone from the shipping path. Exact room `(5,6)` now names three
independently cut north ledges and four room-specific side strips. The first revision put short
one-cell blocks inside the facade cells, leaving the raised trees unsupported. The next revision
reached back under the trees. Its models had the correct depths, but all seven placements then
shifted those models one cell north, to the BACK boundary of each cliff-art cell. That exposed each
facade cell as lower grass; at the west bend it produced a whole bogus tile between cliff and river.
The AoM `M0000_05_06.smdl` cliff draw range supplies an independent room-layout reference: its
interior face is a zero-footprint boundary at z=2 across the north, steps through z=3 and z=4, and
the west face ends at z=5 exactly where its water draw begins. The room placements now put the
existing seven hand-authored solids on those forward boundaries. No AoM vertices or textures enter
the port, the seven pieces still meet into one stepped plateau, and Game Boy collision is unchanged.

That boundary correction exposed a separate omission: AoM's room object table places a conifer at
local cell centre `(0.5,4.5)`, level 1, on the west terrace immediately above the river. The first
FFA room-scene format allowed only one placement per cell, and cell `(0,4)` already belonged to the
west cliff, so the tree silently disappeared. Baking it into the cliff would make both assets worse
and prevent either from being reused. The format now has an explicit `prop` overlay whose named
model shares the cell with its support. The room adds `conifer` at `(0,4)`, level 1, and explicitly
takes its live colours from metatile `$37`; the cliff remains its own model and no second ground tile
is created. The shipping geometry path and exact anchor, height, footprint, and palette source are
covered by `tests/world_tests.cpp` and the perspective render
`scratch/screenshots/layout-tree-prop-perspective.png`.

Exact room `(10,9)` names a broad west cliff, two projecting towers and a recessed crenellated keep.
Its first revision omitted the fourth tower-art row, leaving two loose shapes on the ground, and
chamfered the towers away from the keep; those cells now belong to the tower groups and the tower
backs attach squarely while their fronts remain octagonal. A later keep plan invented eight rows of
stair voxels in front of `$2e`, but that source art is a door: all stair voxels are removed and the
door remains painted on the vertical wall.

The first 27-layer conifer revision fixed the occupancy but still used `paint=tile`, wrapping the
old top-down tree pixels around large solid branch discs. It was technically voxel geometry and
still read as the same muddy sprite. The current `conifer.vxt` is an 11x11x27, 581-voxel tree with
a visible trunk, explicit gaps and four separately reflaring tiers. Its l/m/d/t assignments use
`paint=game`: manually assigned voxel shade indices resolved through the live DMG/DX palette, not
source pixels projected onto the shape.

The three `$69/$6e` cells at `(2,2)`, `(1,3)` and `(1,4)` were also misdiagnosed as harmless flat
grass shadows. They are correct for the original top-down picture but point in that picture's fixed
direction after the cliff stands in 3D, producing the misaligned wedges in the 2026-08-21 crop.
Those exact cells now say `flat floor=$00`, borrowing this room's live grass artwork; the renderer
supports that explicit flat replacement generally and a unit test proves it actually changes the
surface. There is no metatile-wide shadow removal rule.

The original pixels still paint cliff surfaces through `paint=front`/`top=` and change with the
live DMG/DX palette.
AoM/Vita3K views and stable mesh bounds were used only as reference for proportions and the
`M0000_05_06` cliff/river boundary; no remake asset is tracked or used at runtime. The reviewed views are
`scratch/screenshots/cliff-voxel-tree-green-{front,yaw35}.png`,
`scratch/screenshots/cliff-voxel-tree-shadow-fix-top.png`, and
`scratch/screenshots/castle-voxel-tree-final-yaw35.png`. The boundary correction was checked in
`scratch/screenshots/layout-{before,after}-{top,perspective}.png`.
