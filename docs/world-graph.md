# FFA world graph

How the player moves between rooms and maps in Final Fantasy Adventure, decoded from the disassembly
(`third_party/FFA-Disassembly`). It covers every room-load site, the triggers that reach them, the map-$00
regions and gates, the story order that opens them, and how FFA's maps line up with Adventures of Mana
(AoM). Addresses are `bank:address`; rooms are `MM(X,Y)` in hex; cells are metatile cells `c(x,y)`
inside a room (10x8); tiles `t(x,y)` are the 8 px operands of a load.

The analysis was produced by throwaway scripts in `scratch/world-graph/` (gitignored): `world_graph.py`
parses scripts and room tables, `roots.py` expands each trigger into its loads, `graph.py` classifies
cells, `progress.py` runs the story-order fixpoint, and `whynot.py`/`gatepath.py` explain blocks. They
are not maintained tools. Everything below can be re-derived from the cited source.

## Maps

`wMapNumber` $00-$0F; headers at `08:4000` (11 bytes, `MAP_HEADER`). A room table starts
`db encoding, rle_size, height, width`. The third byte is the height. Encoding 0 stores RLE metatile
rooms. Encoding 1 builds rooms from a template plus four door bytes.

| Map | Rooms (w x h) | Enc | Tileset | Content |
|---|---|---|---|---|
| 00 | 16x16 | 0 | outdoor | overworld (AoM M0000, 16x17 rooms) |
| 01 | 8x8 | 0 | outdoor | several separate outdoor areas: the opening arena 01(4,7), Dark Lord 01(1,4), Megapede 01(0,5) |
| 02-06 | 8x8 | 1 | indoor | towers, castles, houses; 02/03/04 rooms (0,0) and (0,1) are the generic interiors |
| 07 | 16x2 | 0 | — | title |
| 08 | 7x8 | 1 | cave | |
| 09 | 5x4 | 1 | cave | |
| 0A | 7x8 | 1 | cave | |
| 0B | 8x8 | 1 | cave | |
| 0C | 5x8 | 1 | cave | |
| 0D | 8x8 | 1 | cave | |
| 0E, 0F | 8x8 | 0 | town | several towns and their surroundings per map; one map is not one town |

## How a room changes

| Mechanism | Where | What it does |
|---|---|---|
| `$F4` `sLOAD_ROOM map, room, tx, ty` | `00:11B7` → `01:4130` | shutter load; room byte is `(x<<4)\|y`; player at `x = tx*8+8`, `y = ty*8+16` (8-bit), facing kept; updates the cleared history, removes NPCs, runs no entry script; the script continues after the operands (traced, issue 0156) |
| `$F3` `sLOAD_ROOM_INSTANT` | `00:11CE` → `01:414C` | same operands and room effects, no shutter or SFX; `showPlayerAtTile` `01:44A5` |
| room entry / exit / all-defeated | `00:2460` / `00:2483` / `00:24a7` | run script `N`, `N+1`, `N+2` from the room's `SCRIPT_IDX N` |
| touch trigger | `tileScriptOrSpikeDamage` `00:1700` | a metatile whose attribute word has bit 15 set looks up its `(Y<<4)\|X` in the room's `SCRIPT_AT_POS` list and runs that script; scripts gate on `sIF_TRIGGERED_ON_BY $c9` (the player's collision byte) |
| template door | `00:07e0` `.blocked` → `getDoorStatus` `00:23b9` → `runScriptAndStopKnockback` `01:51bb` | a move blocked at a door cell runs the door byte as a script index |
| NPC / boss / chest scripts | spawn tables `data/npc/spawn.asm`, `data/boss.asm` | spawned by room scripts; their talk, defeat and chest scripts can load rooms |
| `$EF` `sSET_NEXT_ROOM` | script op | overrides the next scroll target; used only in the waterfall and two cutscenes, and in map 08 exit scripts |
| `$EC` `sRUN_ROOM_SCRIPT` | script op | runs the new room's entry script after a load |

There are no warp items or spells: the 8 spells (Cure, Heal, Mute, Slep, Fire, Ice, Lit, Nuke) and 57
items in `data/items.asm` do not load rooms. The Chocobo/Chocobot change the player's collision mode,
not the room. The save-load script built at `02:7a7f` (`loadSRAMCreateInitScript`) is a `$F4` to the
saved position, not a world edge.

Fixed engine script indices: `$03` new game (from the title, `02:7cf2`), `$07` death, `$0b`/`$0f`/`$13`
WRAM scripts (chest, save-load init, menu chocobo), `$1f` minimap, `$20` default follower.

### Template door bytes

A template room carries four door bytes, E, W, N, S. The low two bits pick the door picture (0 open,
1 closed, 2 wall) and the whole byte is the script index run when the player is blocked there. Counts
are over all encoding-1 rooms.

| Byte | Script | Meaning | Count |
|---|---|---|---|
| 0 | — | open archway | 893 |
| 1 | `script_0001` | closed, opens on push | 319 |
| 2 | `script_0002` (`sEND`) | wall | 1185 |
| 4 | `script_0004` | location return (also the inn reload) | 2 |
| 5 | `script_0005` | Key door, consumes a Key | 44 |
| 8 | `script_0008` | location return | 2 |
| 9 | `script_0009` | "Doesn't open." | 20 |
| 12 | `script_000c` | location return | 9 |
| 13 | `script_000d` | frozen door, opens with `wScriptFlags05.5` | 1 |
| $80, $89 | — | bit 7: no door metatiles | 1, 4 |

`sOPEN_*_DOOR` (`$E0`/`$E2`/`$E4`/`$E6`, `openDoor` `00:235b`) and `sCLOSE_*` (`$E1`/`$E3`/`$E5`/`$E7`,
`closeDoor` `00:22fe`) rewrite `wDoorStates`; door cells come from `doorMetatileLocation` `00:221d`
(S (4,7)(5,7), N, W, E). On encoding-0 maps both return early, so they do nothing there. The invisible
`NPC_INV_OPEN_{NORTH,SOUTH,EAST,WEST}` NPCs open a door when their room's enemies are defeated.

### Generic interiors and the location index

`$C5` (`scriptOpCodeSetLocationFlags` `00:3b66`) sets `wScriptFlags0E = (0E & $C0) | (N & $3F)`.
Flag `0E.k` is bit `7-k`. A touch script that enters a shared interior (02/03/04 rooms (0,0)/(0,1),
plus 03(3,5), 03(4,1), 03(4,7), 04(6,3), 05(0,0), 06(1,7), 06(3,2)) sets the location and loads the
interior. The interior's south door byte (4, 8 or 12) then runs a table that tests the 0E bits and
loads back to the matching exterior. The `$C5` usually precedes the load. `script_03a1` (00(C,7))
issues it after the load, so it still applies. Shops and NPCs in these interiors test the same bits,
so the same room sells different stock per location.

The return mechanism is derived statically from the door bytes and the return tables; it has not
been traced at runtime.

### Totals

427 load ops: 401 `$F4`, 26 `$F3`. The 594 trigger-to-load paths include 571 final loads and 23
transient cutscene loads (a backdrop such as 0F(5,5) shown before a second load). The finals break down
as 427 touch, 83 entry, 8 all-defeated and 51 resolved location returns. The scripts below hold loads
but no room, NPC, door or call references them:

| Script | Target |
|---|---|
| `script_02e0`, `script_02e4` | 01(0,3) t(9,4) |
| `script_02e5` | 01(3,3) t(11,4) |
| `script_02f3` | 02(0,5) t(16,2) |
| `script_0339` | 0F(5,6) t(14,4) |
| `script_033a` | 03(5,6) t(16,2) |
| `script_033e` | 06(4,6) t(16,2) |
| `script_033f` | 02(4,6) t(16,2) |
| `script_0340` | 04(6,7) t(16,2) |
| `script_0341` | 04(6,5) t(16,2) |
| `script_0342` | 06(7,5) t(16,2) |
| `script_0343` | 0F(6,6) t(8,8) |
| `script_0345` | 01(7,4) t(16,12) |
| `script_0346` | 06(5,7) t(16,2) |
| `script_0360` | 0B(1,7) t(9,7) |

## Map $00 edges

Every final load whose source is a map-$00 room. "loc" is the location index the entry sets.

| Room | Trigger | Target | Condition |
|---|---|---|---|
| (0,0) | touch@3,3 `script_0380` | 03(0,0) t(9,12) | loc 11 |
| (7,0) | touch@7,5 `script_028b` | 0E(7,7) t(14,2) | |
| (9,0) | touch@6,3 `script_0381` | 02(0,0) t(9,12) | loc 7 |
| (F,0) | touch@4,4 `script_0270` | 0B(0,7) t(16,12) | equipped Bone Key |
| (5,1) | touch@7,3 `script_0286` | 08(0,3) t(8,8) | |
| (D,1) | touch@2,3 `script_0383` | 02(0,1) t(9,12) | loc 7 |
| (1,2) | touch@6,2 `script_0284` | 09(0,3) t(2,12) | |
| (6,2) | touch@6,3 `script_0384` | 03(0,0) t(9,12) | loc 10 |
| (9,2) | touch@5,2 `script_0288` | 0F(3,7) t(9,12) | |
| (2,3) | touch@5,3 `script_0382` | 02(0,0) t(9,12) | loc 6 |
| (3,3) | touch@6,2 `script_04df` | 02(0,1) t(9,12) | loc 5 |
| (4,3) | touch@8,3 `script_0285` | 0D(7,7) t(16,12) | |
| (7,3) | touch@5,2 `script_0282` | 06(1,7) t(9,12) | loc 1 |
| (D,3) | touch@6,2 `script_0289` | 0D(1,7) t(16,12) | |
| (6,4) | touch@7,3 `script_0272` | 06(3,2) t(9,12) | Bogard's house |
| (5,5) | touch@4,2 `script_0385` | 03(0,0) t(9,12) | loc 9 |
| (9,5) | touch@6,4 `script_039b` | 0D(0,5) t(16,2) | |
| (C,5) | touch@4,3 `script_028a` | 03(4,7) t(9,12) | loc 4 |
| (9,6) | touch@6,1 `script_039c` | 0D(0,7) t(16,12) | |
| (8,7) | touch@4,1 `script_0271` | 0E(0,1) t(14,12) | Topple |
| (C,7) | touch@4,3 `script_03a1` | 02(0,0) t(9,12) | loc 1 (set after the load) |
| (1,8) | touch@4,3 `script_0280` | 0E(1,5) t(7,12) | |
| (3,8) | entry `script_03d6` | 00(2,8) t(11,6) | `!05.0`; poison gas, via 0F(5,5) backdrop (issue 0156) |
| (E,8) | touch@5,1 `script_0275` | 09(3,1) t(16,2) | equipped Bronze Key |
| (4,9) | touch@4,1 `script_027f` | 0E(5,3) t(13,12) | |
| (6,9) | touch@7,0 `script_027c` | 0E(6,2) t(12,12) | `!02.6` |
| (A,9) | touch@5,2 `script_0276` | 03(4,1) t(9,12) | loc 0 |
| (0,A) | touch@7,2 `script_0386` | 03(0,0) t(9,12) | loc 8 |
| (A,A) | touch@7,4 `script_0387` | 04(0,1) t(9,12) | loc 14 |
| (5,B) | touch@4,2 `script_0388` | 02(0,1) t(9,12) | loc 2 |
| (8,B) | touch@6,1 `script_027a` | 0A(1,3) t(16,12) | any Silver sword/armor/shield/helm equipped |
| (9,B) | touch@2,2 `script_0279` | 0A(5,5) t(16,2) | `!0A.4` |
| (D,B) | touch@4,2 `script_0389` | 02(0,0) t(9,12) | loc 8 |
| (2,C) | touch@7,1 `script_0281` | 08(5,4) t(16,2) | |
| (7,C) | touch@4,2 `script_038a` | 04(0,1) t(9,12) | loc 15 |
| (D,C) | touch@4,4 `script_0277` | 0E(1,7) t(11,12) | |
| (4,D) | touch@5,2 `script_038b` | 04(0,1) t(9,12) | loc 10 |
| (8,D) | touch@3,3 `script_027b` | 0A(0,5) t(16,12) | |
| (0,E) | touch@7,2 `script_028c` | 01(1,7) t(16,5) | |
| (0,E) | touch@6,5 `script_028d` | 0B(7,6) t(16,2) | |
| (3,E) | touch@6,3 `script_039f` | 0C(0,6) t(16,2) | |
| (9,E) | touch@8,1 `script_0278` | 0A(6,6) t(16,2) | |
| (A,F) | touch@2,2 `script_038d` | 02(0,0) t(9,12) | loc 3 |
| (D,F) | touch@5,2 `script_038c` | 02(0,1) t(9,12) | loc 8 |

Many of these touch scripts also set a `0B`-`0D` flag when the Chocobo (`0B.0`) is following. That
flag records where the Chocobo was left.

## Map $00 connectivity in FFA

### Walk model

Cells are classed by the land rule of `checkTileCollision` `00:190f` (transcribed in
`src/world/collision.cpp`) on the metatile attribute low byte:

- `$30` open.
- `$10` and `$20` half-tiles: passable by position parity. The strict model blocks them; the
  permissive model opens them.
- `$00` door-dependent. On encoding 0, `getDoorStatus` returns Z at once, so a horizontal move passes
  only when the metatile two tiles ahead (east) or under (west) has attr bit `$08`, with D even. A
  vertical move passes only when E+1 is even and that metatile has bit `$08`. Bridges are `$f0`
  (land `$30` + water `$c0`) and are open. River cells `07c0` have no `$08` neighbour and are closed
  on foot.
- Water `$c0`: passable in collision mode 5, the Chocobot's water mode (`.water` `00:1957`).

Attack-removable tiles (`attackTile` `01:51e1`, class = attr low byte & 7 via `00:18fc`) are gates. The
handler tests the attack animation type, not a specific item (`weaponAnimations` `01:5dcd` indexed by
INV-$42, `itemAnimations` `01:5ddd`):

| Class | Handler | Needs type | Weapons / items |
|---|---|---|---|
| 1 | chain pull `01:5214` | 3 | Chain whip, Flame whip |
| 2 | mattock → tile 0 `01:526d` | 6 | Mattock, Morning Star |
| 3 | mattock → stairs tile 2 `01:527b` | 6 | Mattock, Morning Star |
| 4 | axe → stump tile 1 `01:5289` | 2 | Battle, Were, Zeus axes |
| 5 | axe → tile 0 `01:5297` | 2 | Battle, Were, Zeus axes |
| 6 | sickle `01:52a5` | 4 | Sickle |
| 7 | run script `$0b` `01:5203` | — | |

The game starts with the Broad Sword (type 1), which removes none of them. No `sSET_ROOM_TILE` on map
$00 builds a bridge; the only path-opening tile writes are 00(7,0) (desert cave stone, `06.6`), 00(7,3)
(`script_03e8`, `04.2` and `!02.2`), 00(2,C) and 00(0,E).

### Regions

Free components (no gate crossed), with the AoM components from issue 0161 for comparison:

| Region | FFA strict | FFA permissive | AoM (M0000) |
|---|---|---|---|
| spawn (00(5,6) c(4,4)) | 25 rooms: (5,6) (6,4) (6,5) (6,6) (7,4)-(7,8) (8,5)-(8,8) (9,5)-(9,8) (A,6)-(A,8) (B,7)-(B,9) (C,8) (C,9) | same 25 | 63 rooms (5..14, 5..15) |
| (3,8) | 44 rooms in (0..6, 6..14) | 61 rooms | 55 rooms (0..6, 4..15) |
| (7,3) | 16 rooms: (6,0)-(6,3) (7,0)-(7,3) (8,0)-(8,4) (9,2)-(9,4) | 25 (adds (2..5, 0..2), (A,3)) | 16 rooms (6..9, 0..4) |

FFA's spawn region is smaller than AoM's because class-4/5 trees and a second river cut it. Rooms
(5,6), (5,7) and (6,7) hold both the spawn and the (3,8) region, split by the one-cell `07c0` river
(00(5,6) c(3,5)..c(3,7), 00(5,7) row 1). These are the cells AoM blocks too. The (7,3) mountain is the
same 16 rooms in both games. On foot it is closed by rivers along rooms (5,0)/(6,0) and by trees and
rocks. Wendel's outside, 00(D,C), is south of the river in 00(C,B) row 4. With an axe and every flag
but no water, neither the Wendel outside nor the (3,8) region can be reached on foot.

### Story order

`progress.py` floods every map with the abilities owned so far and fires each reached site whose
positive conditions hold: loads, `sSET_FLAG`, `sGIVE_ITEM`/`sGIVE_EQUIPMENT`, and `sOPEN_SHOP`
(vendor stock at `vendorInventories` `02:64ea`; stored byte + 9 = INV id). Negated flags count as
satisfiable, so it shows what becomes possible, in waves, not the one order a player takes. Strict
model, from New Game:

1. `script_0003`: 01(4,7) t(18,10), boss 16 (`script_00e6`). Its all-defeated script `script_00e8`
   goes through a 0F(5,5) backdrop to Willy's cell 04(4,1) t(10,10). The exit is 04(5,0) touch(8,1)
   `script_02c0` → 01(5,7). `script_00e6` drew the stairs at 01(4,7) c(4,0)/(5,0) and c(4,1)/(5,1)
   (`script_02c4` → 01(3,6)), and 01(4,5) `script_02c6` leads to 01(4,6). Entering 01(2,6) runs
   `script_00ef`; with `!01.1`, `script_0534`-`0536` play the Dark Lord and waterfall cutscene (`01.1`)
   and end with `$F3` to **00(5,6) t(8,8)**, the spawn. The human-play harvest
   (`tests/fixtures/harvest-dx.txt`) visits exactly these rooms.
2. Topple, 00(8,7) → 0E(0,1). Shops in 02(0,0) at location 0 (`script_02a6`) sell the Key and the
   Mattock. 00(9,8)'s boss sets `01.2`, and Willy (04(4,1), `script_026c`) then sets `01.3` and `0A.1`.
   Bogard (06(3,2), `script_0229`) opens his north door and sets `01.4`.
3. Mattock: 00(9,5) → cave 0D(0,5) (class-2 rock) → 0D(0,7) → **00(9,6)**, the east region.
4. **Battle Axe**: 00(C,7) `script_03a1` → 02(0,0) with location 1. `NPC_INV_SALESMAN_1`
   (`script_0260`) calls `script_0549`, which sells the Battle Axe for 150 GP if the player has none and
   `!0F.7`; its line is "It's swampy ahead." This is the first axe. The Were and Zeus axes come from late
   chests.
5. The axe opens the trees. The Chocobo Egg at 00(6,7) (`script_0217`) sets `03.1` and `0B.0` (Chocobo
   follower). Map 01's forest leads to 01(2,4) → 0F(0,4), a tower that alternates 0F/06/05/04 through
   Key doors and enemy-opened doors (04(0,4) … 05(2,1) → 04(2,1)), then 04(1,0) → **01(1,4)**. Dark
   Lord's all-defeated script `script_01bd` ("It's fake!") clears `0A.1` and sets `05.4`.
6. Entering 01(2,6) again with `05.4` and `!03.7` runs `script_0537`-`0539` (Bogard, Sarah). The
   cutscene shows 00(8,2) and 03(0,1), sets `03.7` and ends at **0F(4,6) t(4,10)** (Ish's town).
7. **(7,3) region**: 0F(3,7) touch (4,7)/(5,7) `script_02a1` → 00(9,2) t(10,6). No water is needed.
8. Bowow: 0F(2,6) touch(2,5) `script_02be` → interior 03(0,1) with location 9. Its entry `script_0525`
   → `script_053e` (`03.7`, `!04.1`) makes the Chocobot (`04.1`, `0C.6`) and returns to 0F(2,6).
9. **(3,8) region**: the Chocobot's water mode crosses the river from the spawn region at 00(5,6). In
   the permissive model (half-tiles open) a no-water route also exists. Map 01's west areas lead to
   01(3,0), where `NPC_AMANDA_DEAD` (`script_0228`, `04.7`, `03.4`, `!06.5`) loads 00(2,C) t(14,4).

The Dark Lord (05.4), the Ish cutscene and the Chocobot are the gates. The water and tree cells are the
in-map barriers. This agrees with issue 0161: AoM's start region reaches (3,8) and (7,3) only after
about half the game, through other maps.

## Arrivals in the (3,8) and (7,3) regions

Every final load that lands in either region. "Return" rows send the player back out of an interior
to the room it was entered from, so they are not new arrivals. Region membership is the strict model;
`*` marks permissive only.

| Region | Lands at | From | Trigger | Condition |
|---|---|---|---|---|
| (3,8) | (1,8) t(9,8) | 0E(1,5) | touch `script_029e` | |
| (3,8) | (4,9) t(8,2) | 0E(5,3) | touch `script_029d` | |
| (3,8) | (2,C) t(14,4) | 08(5,4) | touch `script_029f` | |
| (3,8) | (2,C) t(14,4) | 01(3,0) | `NPC_AMANDA_DEAD` `script_0228` | `04.7 & 03.4 & !06.5` |
| (3,8) | (2,8) t(11,6) | 00(3,8) | entry `script_03d6` | `!05.0`, poison gas, sends back |
| (3,8) | (0,A), (4,D) | interiors 03(0,0), 04(0,1) | return | |
| (3,8)* | (3,E) t(12,6) | 0C(0,6) | touch `script_03a0` | |
| (3,8)* | (3,E) t(12,7) | 0E(3,4) | all-defeated `script_01cc` | |
| (3,8)* | (5,B) | interior 02(0,1) | return | |
| (7,3) | (9,2) t(10,6) | 0F(3,7) | touch `script_02a1` | |
| (7,3) | (7,0) t(14,10) | 0E(7,7) | touch `script_04d3` | |
| (7,3) | (7,0) t(14,11) | 04(7,0) | touch `script_040a` | equipped Rusty Sword |
| (7,3) | (6,2), (7,3) | interiors 03(0,0), 06(1,7) | return | (7,3) needs `!06.1` |

The 0E rooms behind 00(1,8) and 00(D,C) are one connected 0E region (rooms (0..2, 3..7)). Wendel's town
side therefore joins the (3,8) region to Wendel's outside. 0E(7,7) is entered from 00(7,0) and from
04(5,7) in map 04's tower. 08(5,4) belongs to cave 08, whose other mouth is 00(5,1), in the permissive
(7,3) region.

## AoM correspondence

The deleted importer (`tools/import_aom_world.py` before commit `aa75665`) had no default archive:
`--archive`, `--aom-repo` and `--output` were required, with `--map-index` defaulting to 0. Its
`aom_vita_geometry.py` loaded `<aom-repo>/tools/asset/mpk.py` and `smdl.py` and read
`sk1/M####_XX_YY.(smdl|scol)`. Older deleted tools read `AOM_VITA_ARCHIVE`/`AOM_REPO`, falling back to
`aom_repo/scratch/raw/assets/sk1/sk1.mpk`. No real path was recorded.

The archive exists on the maintainer machine in two read-only copies. One is the installed Vita3K title
PCSE00905, `assets_psvita/sk1/sk1.mpk` (311,678,464 bytes, plus `sk1patch*.mpk`). The other is
`assets/sk1/sk1.mpk` inside the Android 1.1.4 APK. The APK copy's SHA-256 (3070d1d9…c00e) matches the
header of the generated `data/generated/aom/M0000.aomworld`: magic `FFAAOM3D`, map 0, 16x17 rooms (272),
75,143 collision triangles. The AoM checkout with `mpk.py` is not on the machine.

Maps in the archive are M0000-M0031 without M0009. Room counts / name grid:

| Map | Rooms | Grid | | Map | Rooms | Grid |
|---|---|---|---|---|---|---|
| M0000 | 272 | 16x17 | | M0016 | 38 | 8x12 |
| M0001 | 11 | 4x5 | | M0017 | 31 | 7x8 |
| M0002 | 9 | 8x2 | | M0018 | 38 | 7x9 |
| M0003 | 14 | 12x3 | | M0019 | 12 | 5x3 |
| M0004 | 4 | 2x2 | | M0020 | 22/21 | 8x5 |
| M0005 | 6 | 7x1 | | M0021 | 68 | 11x15 |
| M0006 | 15/14 | 9x4 | | M0022 | 65 | 12x13 |
| M0007 | 11 | 5x4 | | M0023 | 16 | 7x6 |
| M0008 | 6 | 3x2 | | M0024 | 51 | 10x10 |
| M0010 | 18 | 16x3 | | M0025 | 4/5 | 2x3 |
| M0011 | 3 | 1x3 | | M0026 | 20 | 5x8 |
| M0012 | 43/42 | 16x7 | | M0027 | 53 | 10x12 |
| M0013 | 26 | 12x6 | | M0028 | 18 | 10x4 |
| M0014 | 28 | 6x11 | | M0029 | 44 | 10x12 |
| M0015 | 4 | 2x3 | | M0030 | 35 | 12x7 |
| | | | | M0031 | 9 | 3x4 |

Two counts mean the smdl and scol sets differ. Overworld rooms are 10x8 cells; interiors are mostly
11x9. Names from AoM text: M0002 Topple, M0003 Wendel, M0004 dwarves' cave (Watts), M0005 Menos,
M0006 Jadd, M0007 Ish, M0008 Lorimar, M0012 Binket's mansion, M0021 Glaive castle. Weaker hints:
M0010 one-room houses, M0014 mines, M0016 waterfall cave, M0027 Tower of Dime, M0028/29 Mana temple,
M0031 sinking place.

FFA's interior maps hold several AoM maps each, so the match is per overworld entrance room. Where an
FFA map-$00 load room equals an AoM M0000 mapjump room:

| Overworld room | FFA target | AoM map |
|---|---|---|
| (8,7) | 0E(0,1) | M0002 Topple |
| (D,C) | 0E(1,7) | M0003 Wendel |
| (4,9) | 0E(5,3) | M0005 Menos |
| (1,8) | 0E(1,5) | M0006 Jadd |
| (9,2) | 0F(3,7) | M0007 Ish |
| (A,9) | 03(4,1) | M0012 |
| (E,8) | 09(3,1) | M0013 |
| (8,B), (8,D) | 0A(1,3), 0A(0,5) | M0015 |
| (6,9) | 0E(6,2) | M0016 |
| (1,2) | 09(0,3) | M0019 |
| (5,1) | 08(0,3) | M0020 |
| (D,3) | 0D(1,7) | M0022 |
| (F,0) | 0B(0,7) | M0023 |
| (0,E) | 01(1,7), 0B(7,6) | M0023/M0024 |
| (3,E) | 0C(0,6) | M0025 |
| (7,0) | 0E(7,7) | M0026 |
| (7,3) | 06(1,7) | M0027 |
| (9,5), (9,6) | 0D(0,5), 0D(0,7) | M0011 |

The M0004 (9,14) and M0008 (12,6) jumps have no FFA load in the same room. The 17 one-room M0010 houses
correspond to FFA's location-indexed generic interiors.

## Open questions

- Collision is modelled per metatile cell, not per 8 px position. Half-tiles and door-dependent `$00`
  cells are bracketed by the strict and permissive models. Where they disagree (the no-water route to
  (3,8)), the order is unproven. `--check-collision` replays can settle individual cells.
- Water traversal is treated as available once `04.1` is set. The real requirement is being mounted on
  the Chocobot in water mode (`sPLAYER_ON_CHOCOBOT_WATER`), and where the player can mount is not
  modelled. The land Chocobo (`0B.0`) is not modelled as changing collision.
- Negated flag conditions count as satisfiable, so one-shot branches (for example `!03.7` on the
  Chocobo Egg) may appear available after they have closed.
- Gold is not modelled: the Battle Axe needs 150 GP.
- The location index is tracked within one trigger; an interior entered without any `$C5` inherits the
  previous location, and none does after the `script_03a1` fix.
- The 15 unreferenced load scripts above may be dead or reached through a path this pass missed (a
  computed script index).
- Flag meanings beyond those named here are not labelled in the disassembly.
