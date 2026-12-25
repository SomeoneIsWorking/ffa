# Hand-designed places

One file here is a map someone designed by hand (docs/plans/0188). The outdoor files of a guest map are
sheets of one continuous world (`love/world/stage.lua` joins them); an `indoors=1` file is a room of its own, and an `apart=1` file is an
outdoor place of its own, as a town is (`0e-topple.stage`).
`00-hillside.stage` is the worked example: read it, comments included, before drawing another.

## Coordinates

- `x` east, `z` south, levels up, one cell = one FFA tile. A plan is the view from straight above.
- FFA's picture has columns and rows (0..159, 0..127 on map $00). Actors keep those coordinates. A walked area's `row` says
  where its ground lies: world `z` = picture row + `row`. For ground read by FFA's own rule, `row` = level.
- Walked ground that touches must share level and `row`, or be joined by a climb or a bridge. Of one `row`, it may differ by up to half a level, which is drawn as a slope.
- Stairs of more than two levels need `depth=1`, or the cliff's stones cover them; the ground on top then has a `row` one less.
- A vine, stair or fall N tiles long in the picture is a drop of exactly N.
- The camera looks north and down: only tops, south faces and south-west and south-east diagonals are seen. High ground hides
  what lies directly north of it: a face of N hides about 0.63 N cells of ground behind its top edge.

## The records

`stage NAME map=XX rooms=x0,y0:x1,y1[+more] origin=x,z [colours=SHEET] [indoors=1|apart=1]`,
`colour CLASS $xx…`, `area LETTER NAME level $top row|- walk|water|rock [face=$xx] [growth=sedge|rank|scree|shells|dead|bracken]` (what grows or lies on it: marsh sedge, long grass, broken stone, shell sand, dead mud, the bracken of a wild wood), `plan z LETTERS` (`.` is not this sheet's),
`wedge x z corner LETTER…` (any number to a line), `climb vine|stairs|slope x z top bottom [depth=N] [tiles=N]` (a slope is plain ground falling evenly over N cells; `tiles` where a vine is drawn longer or shorter than its drop, its `depth` the ground from its foot to where walking begins), `bridge x z0 z1 north south row`, `trail x0 x1 row z0 z1 NORTH SOUTH [rows=N]` (one picture row of a mountain path, or N of them, laid over the cells z0..z1, for two grounds whose rows lie apart;
the plan draws its steps as unwalked ground), `fall x0 x1 z top bottom`,
`shade x0 x1 z`, `hut x0 x1 z area door`, `castle x0 x1 z area door [gate=open|shut] [towers=2] [wall=5] [depth=3] [style=palace]`
(z is its front wall's cell; the towers, `towers` cells wide, stand one cell before it; `124-125` is a door two wide; an open gate is walked into; `bell=1` puts a belfry over it and banners beside it; `palace` gives it domes and banners),
`drawbridge x0 x1 z0 z1 north south` (let down over a moat, sloping evenly between its banks), `coping x0 x1 z` (a quay's edge stones),
`grown x z size…` (trees older or younger than the rest),
`footbridge x0 x1 z area [jetty]` (a log bridge from west to east, `29` in the picture), `cave x z [width=N|skull|behind=$xx]` (a mouth in that cell's south face, hidden behind rock while FFA draws tile `$xx` there;
over water the river runs in; needs a `decided` for its picture cell),
`span x0 x1 z area` (a plank bridge on struts, high over water or a chasm), `ivy x z top bottom` (vine in rock nobody climbs, between two heights),
`flowers x z…` (walked through), `gangway x z0 z1 north south row rows=N landing=Z` (a timber stair down a cliff to `landing`, then a hung deck; `z0`-`z1` are
the cells between its two grounds, `row` and `rows` its picture rows), `vault x z` (a shut door in that cell's south face; needs a `decided`), on the sands `ripples|shells|bones|pit x z…` (walked through) and `driftwood|obelisk x z…` (not), plants `tree|fellable|bush|crystal|tusks|palm|deadwood|drift|mound|snowpine|snag|marshleaf|shell|boulder|post|palisade|entrance x z…` in world cells (`StageRecords.PLANTS`), `stone x z size…`,
`pool x z width length…` (a marsh's shallow water, waded through; the sizes are its reach from the middle), `vapour x z size over…` on a chasm's floor (ground below -4 lies in the dark), villages `house|well|sapling`,
towns `townhouse x0 x1 z area door|- [sign=$xx] [storeys=2] [depth=4] [gables=15,17|-]` (z is its front wall's cell; it is three cells deep,
with a gable over either end, unless told otherwise; the sign is FFA's picture of the trade) and `barrel x z`, `townwell x z` (a stone well filling its cell),
`hedge x z…` (clipped low, joined to its neighbours), `drawn KIND $xx` (the picture this town's map draws a plant with), `clearing x row $xx reason` (this picture cell is drawn and walked as another of FFA's tiles: a way that stands for one the design gives up), `decided x row reason` where the
walk leaves FFA on purpose.
on walls and sands (`love/render/stage_works.lua`): `battlement x0 z0 x1 z1 n|s|w|e` (a merlon to a cell along that edge of a wall), `dune x z width length height…` (unwalked).
Of a mountain village (`love/render/stage_cottage.lua`): `cottage x0 x1 z area door|- depth [$sign]`, low stone walls under a hipped thatch.
Of ruins (`love/render/stage_ruin.lua`; `0e-ruins.stage`): `column x z height [broken]`, `facing x0 z height…` (the brick skin a cliff's south face still wears, cell by cell).
Mountain tops (`love/render/stage_peak.lua`): `peak|snowpeak x z width height…` (pinnacles, bare or snowed on; unwalked), `stack|snowstack …` (blunt pillars, as they stand in a chasm).
A ship in the air (`love/render/stage_ship.lua`, `stage_rigging.lua`; `0e-airship.stage`): `hull LETTER fore aft rake x z…` (the water below, the ends of its straight
sides, its stem's rake, and its deck's outline from the bow round by the north; the deck is the areas with `growth=hull`), `mast x z height yard`, `deckhouse x0 x1 z area door|- depth short`,
`gallery x0 x1 z`, `port x z height…`, `bowsprit|lantern|helm|grating|coil x z…`, `hung ladder|chain x z $xx` (in place of a climb's vine; gone when its FFA picture is), `hung plunge x z $xx` (spray at the foot of a fall the hero is dropped down; `0e-great-falls.stage`: its brink and foot are walked areas with `growth=flood`, drawn as water).
`cloud x z height size…` (`love/render/stage_cloud.lua`) lies in the air; its colours are `$0f`'s.
A town's pictures: `$00`-`$7f` are the overworld's, and `$80` + n is picture n of its own map.
A room's walls: `walls plaster|log HEIGHT`, thick, their tops dark, low toward the camera; the room lies in the dark; the plan's rock cells are where they stand.
A room's furniture: `thing KIND x z wide long [on=H]`, `on` where FFA lets the player stand on it, H high. FFA's: `brazier|bed|bedfoot|table|stool|bench|jar|crate|rug|carpet|shutter`.
Invented: `window|shelf|arms` hang on the far wall and are placed on its cells, `wares x z` lie on a counter. `06-bogards-house.stage` and `04-inn.stage` are worked examples.
High places (map $0F, `love/render/stage_heights.lua`, records in `love/world/stage_records_heights.lua`; only for `apart` places):
`parapet x0 z0 x1 z1 s|n|e|w …` (battlements on that side of a run of unwalked cells), `portal x z door|dark|bars|sky [width=N] [high=H] [foot=LEVEL] [sill=1]` (an arched
opening in masonry; a door needs a `decided`), `stairwell x z down|up`, `torch x z…`, `banner x z…`, `giant x z radius height [crown=R]`
(a giant tree; without a crown an ancient broken trunk), `outfall x z height` (a drain's mouth in the wall that pours into the water before it), `fallen x0 x1 z area` (a fallen trunk as a bridge), `span … rope` (a rope bridge), `bridge … rows=N`,
`plug x z $xx` (a block of wall on a walked cell while the room shows picture $xx there) and `planks x0 x1 z area $xx` (a landing a story lays over water).
`creeper z height x row0 row1 …` is ivy the player climbs about in, up, down and sideways, on the face of the rock at z (`height` is that of FFA's picture row 0), and
`perch x0 x1 row` a turfed shelf in it that stands out over whatever is below; walked ground before the rock at its row's height is a ledge of it too.
`growth=sky` is open sky, for ground no lower than -3.9; `growth=crags` (`love/render/stage_crag.lua`) grows peaks out of high rock (`snowcrags`: with snow on their heads) and `growth=rubble` low blocks with moss between; `gloom=1` on the stage line lights a place by its torches alone, its water dark. `lava=1` makes its water lava, which lights the rock from below.
What was built on the ground (`love/world/stage_masonry.lua`), as `KIND x0 x1 z name=value…`; `y=` lifts one off its ground, `high=` is its height:
halls `pillar` (as deep as it is wide, its front at z; `engaged=1` keeps only its front cells), `entablature` (the beam on columns), `rail` (a balustrade), `cornice` (a raised
floor's southern edge), `emblem` (FFA's star), `lattice|window|pennon|pilaster|doorway` (on the wall whose cell is z), `stairhead`, `steps` (over `climb stairs` of the same cells, `drop=` `runs=`);
strongholds `tower` (`roof=cone|bare`), `crenel` (merlons, `side=south|north|east|west`, the last two down to `z1=`), `gatehouse` (`gate=open|shut`, through a wall `high`), `hall` (tiled, `depth=` cells);
mountains `summit` (`high=` `wide=`), `puff` (`size=` `over=`). `growth=marble|chequer|cloud|firn` are their grounds; `colour slate $39` colours roofs, cloth and glass.
`seal MODEL $xx x z…` stands on walked ground as long as FFA draws $xx there, until a story changes it: `portcullis|rubble|unseen`.
Letters belong to one file. Area names belong to the world: the same name in two sheets is the same ground and must be declared alike.

## Designing

- Read the picture first, whole, and say what each thing is; check what an entrance's touch trigger leads to. Then draw.
- Rock is a mountain, a ridge or a cliff with a body: a top, a foot, more than one height. It is not a flat slab
  with FFA's outline. Rock below high ground is that ground's cliff.
- Banks curve by themselves: a wedge between water and land is drawn as an arc, a square corner rounded (`love/render/stage_bends.lua`).
- Cliffs are vertical. Walked ground is level where it can be; half steps between walked areas are drawn as an even slope (`love/world/stage_slopes.lua`). Stairs stand only where FFA has them. Nothing is converted from FFA's picture by a rule.
- Each thing is modelled as the real object it is, never as FFA's picture stood upright or stretched.
- Where FFA's heights disagree, invent the land between: a stream, a wood, a step, a bridge that climbs.
- Water may be pretty, and runs somewhere: a river comes from a spring, a lake or a fall and reaches the sea.
- Nothing is copied or measured from Adventures of Mana, and DX's palettes are not used.

## Checking

- `love/app/stage_design_selftest.lua` lists every place the walk, the plants or the joins differ from FFA.
- `python3 tools/capture_scene.py --colour colour cell-67-36 view-74-34-40` draws the player at a picture cell, and
  40 cells of the world around one.
- `place-0e-7-12` and `place-0e-10-11-30` do the same on another guest map.
