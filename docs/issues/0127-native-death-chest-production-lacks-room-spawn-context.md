---
id: 127
title: Native death chest lacks actor/script integration
status: resolved
symptom: The source-selected death-chest script family is ready, but the Godot roster does not yet create, interact with, or replace dynamic chest actors.
tags: godot,npc,spawn,death,chest,room,S010,S016
created: 2026-08-30
updated: 2026-08-31
---

## Root cause

FFA does not derive the three death-chest slots from the actors that happen to be alive. A room
script executes `sSET_NPC_TYPES`, selecting one of 109 `NPCSpawnPointers` rows; bank03
`setNpcSpawnTable` then consumes three random bytes and chooses one of four actor IDs for each of
that row's three columns. `processNpcDeath` later scans those retained room-local values.

The current Godot roster is a checked-in set of representative authored actors spread across
multiple rooms. Its source records kind, object ID, position, and direction, but neither the source
room-script spawn-table index nor the three RNG-selected types. Deriving slots from roster order,
first occurrence, or actor kind would therefore manufacture a source input and can select the wrong
chest actor/open-script buffer.

## Required resolution

Add a room-activation/spawn owner that grounds the current room's `sSET_NPC_TYPES` operand, consumes
the shared RNG in source order when that room is activated, retains exactly three selected actor
types, and binds spawned actors to that room context. Only then may production call
`FfaDeathChestConversion.resolve`; interactive chest actors and open-script effects remain a
separate owned boundary.

## Dead end avoided

Do not annotate `native-actors.txt` with guessed spawn slots and do not pass three nonmatching
sentinel values merely to force the source's slot-zero fallback. Both make the visible chest appear
while certifying fabricated provenance.

### Note (2026-08-31)
Added the bounded bank03:$7142 `NPCSpawnPointers` decoder and `FfaNativeRoomNpcSpawns` activation owner.
The versioned private asset bundle now preserves all 109 rows; activation consumes exactly three shared
RNG bytes in source column order and retains their selected types. This removes the missing immutable-data/
transaction seam, but the issue stays open: authored room activation still has no source `sSET_NPC_TYPES`
operand and the representative multi-room roster must not be used as a substitute.

The bundle now also decodes every map-$00 room entry through bank$05:$4000 and bank$08:$4f05 to the
guarded `sSET_NPC_TYPES` prefix. For example, rooms 07,05 and 09,06 respectively identify script
`0040` table 0 and script `0043` table 1 under source condition `$87`. This grounds the operand's
location, but does not decide whether the condition is live: room activation still needs the source
script-flag state, source actor placements, and room-bound spawned actors before it may call chest
conversion in production.

The same bounded column decoder now retains the source min/max count, fixed Y/X prefix, and `$80,$80`
random-placement sentinel that `spawnNpcsFromTable` branches on; a sentinel can follow fixed pairs
and supplies the remaining spawns randomly. The native runtime still must own that count/location
random sequence and bind its resulting actors to the activated room; decoding source records alone
does not make the representative roster faithful.

`FfaNativeRoomNpcContext` now evaluates each cached map-$00 setup candidate against the same
durable progression flags used by native script effects and activates only one matching source row;
an unmatched room consumes no RNG and exposes no types. It still does not construct actors: count/
location rolls and room-bound actor lifetime are the remaining production boundary.

The map-$00 decoder now also retains the ordered `sSPAWN_NPC` columns following each matched setup
prefix. `FfaNativeRoomSpawnTransaction` executes those columns in source order and immediately calls
the room actor factory after each accepted tile, so count/location and the two `spawnNPC` rolls stay
one shared-RNG sequence. `FfaNativeNpcRuntimeFactory` supplies the original empty-room allocation:
slots `0..7` pair with object IDs `$07..$0e` after `initObjects` reserves `$00..$06`, and start south.
`FfaNativeNpcRoster.create_room` owns the resulting room-local collection and clears it as one
lifetime without duplicating actor simulation or presentation state.
The immutable asset bundle now also carries map-$00's static RLE room grids and metatile attributes.
`FfaNativeRoomSpawnPlacement` uses them to reproduce `checkNpcPotentialPlacement`: the two-metatile
collision read, all source collision modes, map-$00's encoding-zero door branch with C still holding
the NPC type, and the four-tile player exclusion. The issue remains open because the production
session still does not activate/present the room roster or manage it across room transitions and
saves; it must not substitute the representative roster.

The native new-game projection now receives all sixteen cleared script-flag bytes from the same
title reset sequence that precedes the opening script; the live oracle poisons and verifies that
bank00:`$2f88` clears them. This grounds initial condition evaluation but does not activate an
arbitrary map-$00 room or create its actors.

The cache now includes every NPC definition/stat row reachable through a cached map-$00 setup
candidate's `sSPAWN_NPC` columns, independently of `native-actors.txt`; a selected source type no
longer fails solely because it is absent from the representative roster.

`FfaNativeNpcRoster.create_room` now owns the completed source transaction through the same runtime
collection that already ticks actors, dispatches death rewards, resolves targets and shield contact,
and adapts optional billboards. It invokes source construction immediately per accepted tile, so the
following count/location roll sees the two `spawnNPC` RNG reads; the old room-only parallel actor
collection was removed. The issue remains open because the production session still needs one owner
to activate/clear this roster on source-room changes and reconstruct it after save restore.

`FfaNativeRoomNpcLifecycle` now owns that production transition: it converts the player's authored
position to its map-$00 room through the world owner, evaluates the room context, clears the old
shared roster, and creates the new source roster only when the source condition is live. The session
calls it before NPC ticks and on durable-state restore. `sIF_FLAG` high-bit conditions require a
clear flag, so the cleared new-game `$87` condition is source-active; a nonmatching room stays empty
without consuming spawn RNG, while a source-active room rebuilds without retaining obsolete actors or
projectiles. The remaining issue scope is the interactive death-chest actor/open-script boundary:
the faithful selected types now reach production, but `FfaDeathChestConversion.resolve` is not yet
wired to a player-visible chest interaction.

The remaining script boundary is now located precisely. `processNpcDeath` at bank03:`$4892-$489e`
resolves the selected NPC_DATA `chest_script_index` through the script-pointer table and writes a
three-byte `call` script into `wOpenChestScript1/2/3`; the chest collision path reaches
`runScriptByIndex`, whose dynamic IDs resolve those buffers before entering the normal interpreter.
The native event runner intentionally executes only authored semantic effects, so treating that
pointer as an immediately completed chest reward would skip the source interpreter and fabricate
state changes.

The source boundary is now decoded into the private asset bundle for all 26 NPC_DATA-reachable
chest programs. `FfaNativeNpcChestScriptRunner` preserves their bounded `sCALL`, `sIF_FLAG`,
`sELSE`, `sRNG`, item/equipment rewards, capacity flags, messages, progression flags, and
`sCHANGE_INTO_EMPTY_CHEST` pause; it fails closed outside that family. The issue remains open:
`FfaNativeNpcRoster` must create/replace the selected dynamic chest actor at its source tile, route
player collision to the runner, and connect the runner's explicit message and conversion
acknowledgements to native presentation. Until that is wired, production still must not show a
chest.

The same asset bundle now retains NPC_DATA definitions `$0c..$0f`: the three dynamic death-chest
selectors and the empty replacement. The definition decoder resolves normal metasprite pointers
through bank 03 and fixed-ROM pointers below `$4000` through bank 00, which is required by
`NPC_CHEST_4`'s `chestEmptyMetaspriteTable` at `$2cab`. This completes the actor presentation
inputs, not their room-lifetime or collision/UI integration.

Source tracing also rules out a chest-only proximity trigger. `createObject` and `spawnNPC` scan
their respective object and NPC-runtime tables from the lowest free slot, while `destroyNPC` frees
both records before the replacement is created. `FfaRoomObjectSlots` now preserves that independent
allocation relation, and `FfaNativeNpcRoster` releases a dead source actor from both tables rather
than retaining an inert target entry. `checkNpcsForCollisions` still scans object IDs `$07..$13` in
order, accepts only strict X/Y separations below `$10`, and dispatches a `$80` object through
`playerCollisionHandling`'s script-on-touch branch. `FfaRoomObjectCollision` now carries that
source-ordered strict overlap discriminator, and `FfaPlayerScriptTouch` ports the target snap and
player displacement before the script begins. They are intentionally not chest-only rules.

The source death path now constructs a static `FfaNativeDeathChest` only after it releases the
dying actor's independent object/runtime pair. Both the dynamic chest and the empty replacement use
the same `spawnNPC`-shaped two-RNG initialization; `FfaNativeNpcRoster.replace_dynamic_death_chest`
now ports `scriptOpCodeChangeIntoEmptyChest`'s remove/reallocate operation at the chest's nearest
source tile. The roster exposes chest records only through the generic room-object collision
collection, never through combat targets. The issue remains open: the session still must apply the
generic collision result to the player, start the selected chest runner, present and acknowledge its
messages, then request this already-grounded replacement. Reusing the dying actor's array index or
adding a chest-only distance test would still fabricate source behavior.

`FfaNativeRoomSpawnCoordinates` now also preserves `createObject`'s bank00:`$0aae-$0abb` runtime
coordinate conversion: raw DE spawn tiles become `(E + 1, D + 2) * 8` source pixels. The previous
direct tile projection misplaced every source-spawned actor and made a death chest drift northwest;
the shared coordinate owner now rejects raw tiles that source `createObject` cannot keep inside the
20×16 runtime room.

`FfaMessageDecoder` now decodes the source `sMSG` byte stream used by the chest runner: both
bank00:`$3f1d` dual-character ranges, direct glyphs, icon tokens, dynamic names, and the exact
open/close/wait/newline/clear controls. Unsupported source bytes fail rather than appearing as
invented text. Presentation and input acknowledgement remain separate: this decoder is the data
owner that the pending native dialog controller must consume.

`FfaNativeRoomSpawnCoordinates.runtime_pixels_to_authored_xz` now separately projects an existing
runtime X/Y pair after `playerCollisionHandling`; it intentionally does not apply `createObject`'s
spawn-only `(+1,+2)` tile transform a second time and refuses coordinates outside the active source
room. This is the inverse needed before production may apply script-on-touch displacement.

`FfaNativeMessageController` owns the decoded chest `sMSG` acknowledgement boundary and a visible
native dialog overlay. It follows bank00:`$3502-$3519`: a nonzero held button, rather than only a
new edge, releases each wait; `FfaMessageDecoder` preserves each `$1b` clear-delimited page so the
controller replaces the visible text only after the preceding held-button acknowledgement.
`FfaNativeGameSession` reaches it only from the generic source-ordered
room-object collision scan when the target's high collision class is `$80`; it applies the exact
`FfaPlayerScriptTouch` snap/displacement before starting the target's open script. The runner
performs item/equipment/flag effects one instruction at a time and calls the roster's replace
transaction only at `sCHANGE_INTO_EMPTY_CHEST`.

The real-session regression drives a dynamic chest through that production path: source
collision, player touch projection, capacity-gated reward, dynamic-to-empty replacement, visible
message acknowledgement, and completion. This trace exposed two shared source fixes: `sIF_FLAG`
high-bit bytes require a clear flag (bank00:`testScriptFlag`), and `NPC_CHEST_4` loads its four VRAM
slots from noncontiguous graphics tiles 4/2/5/3. The NPC decoder now bounds the graphics span by the
tile-order maximum and invalidates older private asset bundles. The complete actor/script integration
named by this issue is therefore resolved. The delivered boundary now includes clear-control pages and
bank00:`$36c2-$36cf`'s five-fixed-tick text cadence. Instrument I038 now also compares the preceding
`processNpcDeath` transaction live across guest and production, including both chest selection paths,
source slot reuse, chest initialization, and final RNG state.
