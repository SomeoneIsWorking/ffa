# Port frontier — steps that are about the port, not about the game

What is known of the game itself is in the disassembly we pin: `third_party/FFA-Disassembly/docs/re-frontier.md`. Here are the emulator and tool
steps, the Adventures of Mana data, and the hand-authored look. Run with
`RE_FRONTIER_ROADMAP=docs/port-frontier.md tools/re_frontier.py list`; without the variable the tool reads the game's roadmap.
A dependency kept there is named in `notes` as `cross-roadmap dep`.

Statuses: ✅ re-verified · 🟡 re-partial (the gap is named) · 🔬 in-progress · ⛔ hack (debt) · ✍ authored (a judgement, not RE) ·
⬜ todo · ➖ skip-by-design · ⏸ blocked (computed). `re-verified` means the output matches the real game on real data; a mechanism that
runs is not that. A failure must be loud, never a silent fallback.

<!-- Machine-edited by tools/re_frontier.py add/set. Format: `## <area>` sections;
     each entry is `### <id> — <title>` followed by `- <field>: <value>` lines. -->

## foundation

### rom-provision — Identify and provision the base ROM + DX patch
- status: re-verified
- deps:
- evidence: SHA-1 verified against known images; DX patch applied in C++ reproduces sha1 1ef57a4e566ad2339ed0a66389f838752df9c071 (1451 records/42594 bytes), confirmed live by --dx on the player's own files. The shipping product uses the same exact base-image identity, accepts a direct path or a bounded ZIP containing exactly one matching image, transactionally stores the imported bytes in private user storage, and persists the selection; `love/app/rom_setup_selftest.lua` and `love/assets/rom_archive_selftest.lua` reject invalid replacement and ambiguous exact matches. NOTE: this field cited f47e6ca7 and an 'independent' Python cross-check until 2026-08-11; issue #22 had already retracted both — the $ff-padding bug made 768 KiB of the expanded image wrong, and the cross-check was CIRCULAR because the expected value came from the same faulty applier. src/core/rom_source.h has been right the whole time
- where: src/core/rom_source.cpp, love/ffa_rom_source.gd, love/ffa_rom_setup_self_test.gd, love/native_game_shell.gd, love/assets/rom_archive.lua, love/assets/rom_source.lua, love/app/rom_setup.lua
- gap:
- notes:

## machine

### sm83-core — SM83 CPU + MBC2 + timer + interrupts, byte-exact
- status: re-verified
- deps:
- evidence: Replaced by SameBoy Core (submodule, MIT, unmodified, pinned v1.0.3-5-g213a12c) — a core already verified against hardware test ROMs. FFA boots to a pixel-correct title screen and responds to input.
- where: src/gb/machine.cpp, cmake/SameBoy.cmake
- gap: no CPU yet
- notes: cross-roadmap dep: disasm-gate. Decision: at Game Boy scale a hand-written core buys nothing but weeks of divergence-chasing. SameBoy also supplies the three hooks this architecture needs: GB_get_direct_access (state view), GB_set_execution_callback (native overrides), and rgbds .sym loading.

### ppu-timing — Timing-only PPU (LY/STAT/VBlank) + reference rasteriser
- status: re-verified
- deps: sm83-core
- evidence: Provided by SameBoy Core; its output is the reference picture. Verified by rendering the FFA title screen correctly.
- where: src/gb/machine.cpp (framebuffer)
- gap: THE mGBA REQUIREMENT IS RETIRED, DELIBERATELY, AND THE AUDIT THAT RETIRED IT FOUND THE GATE BROKEN.

  WHAT THE NOTE ASSUMED vs WHAT IS THERE. There is no hand-written rasteriser in the port: the
  reference PICTURE is SameBoy's own framebuffer (src/gb/machine.cpp). The thing that rasterises from
  ROM tables is render_room in tools/extract/dump_room.py, and check-extract.sh already compares it
  against SameBoy's picture pixel for pixel. Those two are independent -- SameBoy runs the real ROM
  code, render_room decodes the tables -- so 'if it and the extraction share a fault the gate agrees
  with itself' does not apply. An mGBA cross-check would test one emulator core against another.

  WHAT THE AUDIT FOUND, by running the gate against BOTH classes rather than reasoning about it: two
  of four rasteriser corruptions PASSED. The only failure condition was the number of differing
  CLUSTERS, and a contiguous corruption is one cluster however large. Offsetting every tile's
  graphics address by one tile gave 300 of 320 differing cells and printed 'OK -- the background
  renders identically except where sprites overlay it'.

  FIXED: the gate now also bounds the differing AREA at 80 cells of 8x8, derived from the hardware's
  40 sprites of 8x16px rather than tuned. All four corruptions are rejected and the clean tree still
  passes. Instrument I008, with a --selftest asserting both directions.

  RESOLVED 2026-08-12 — THE ONE-ROOM DENOMINATOR, AND ITS PREMISE WAS WRONG. This step used to say
  'what is needed is a base-ROM input log that ends parked at scroll 0 on a map other than $01', and
  that was the same misreading main.cpp:910 had already corrected for the diorama: THE SCROLL IS AN
  OFFSET, NOT A REASON TO GIVE UP. A settled room is displayed from the SCREEN origin whatever SCX is;
  SCX only records where in the wrapping 32x32 tilemap the room was written. The 'enemies' fixture
  sits at SCX=$a0, which is tile-aligned, and comparing it needed no new input log at all — just
  deleting the skip. It passes: 20480 pixels compared, 292 of 320 cells identical, the 28 that differ
  being 6 clusters of actual sprites on a fixture named for its enemies. The gate's denominator is now
  TWO fixtures, TWO maps ($00 and $01), two rooms.

  BLIND SPOT FOUND AND CLOSED, same session. Mutation-testing the newly-enabled fixture showed an
  off-by-one-tile offset and a quadrant swap REJECTED but a SINGLE wrong metatile PASSING -- its 4
  cells hiding under the 28 the sprites contribute. Not a threshold to tighten (that would fail
  every frame with a character in it): it was the sprite noise floor. Fixed properly rather than
  left recorded -- check-extract.sh dumps OAM alongside the screenshot and check_extraction.py
  subtracts every cell a sprite could touch, then requires the REMAINDER to be pixel-identical with
  ZERO tolerance. Both fixtures pass exactly: enemies 28 of 28 differing cells under a sprite (11
  sprites, 8x16), ingame 4 of 4, leaving 292 and 316 cells matched with no slack. All four
  mutations are now rejected on both fixtures, including the one that used to pass and a newly
  added SINGLE FLIPPED PIXEL. Instrument I012. The coarse area/cluster bounds remain as the
  fallback when --oam is absent and the tool states which mode it ran in.

  REMAINING BLINDNESS, deliberate: inside the sprite boxes only. The whole bounding box is excluded
  rather than the pixels a sprite paints, because colour 0 is transparent and the priority bit can
  put a sprite behind the background -- over-excluding loses coverage, under-excluding would fail a
  correct rasteriser.

  PARTIALLY CLOSED 2026-08-31: tools/extract/check_vram_screen.py now renders the guest's dumped
  BG tilemap with live SCX/SCY, LCDC tile addressing, window selection, and BGP mapping, then
  compares it against SameBoy's framebuffer while excluding OAM-touched cells. Its selftest covers
  a non-tile-aligned scroll and window composition, and a settled ingame frame (280) compares
  22,784 pixels with zero differences. A real transition capture (frame 330, SCY=$07) exposed
  the remaining timing boundary instead of passing by assumption: BGP and VRAM are rewritten
  during the frame, while the post-frame dump contains only their final values, so a single
  register/VRAM snapshot cannot reconstruct that scanout exactly.

  FORMER GAP ADDRESSED 2026-08-31: `Machine` now attaches SameBoy's LCD-line callback and `--dump-ppu`
  serializes each observed contiguous scanout line's LCDC/STAT/scroll/window/palette registers,
  VRAM, OAM, and CGB palette RAM. `check_ppu_capture.py` validates the binary bounds, line sequence,
  and at-least-144-line denominator; its selftest rejects truncated, wrong-magic, and undersized
  captures. A real 330-frame run produced 153 contiguous records covering all 144 visible lines.

  RE-VERIFIED 2026-08-31: `check_ppu_capture.py --screenshot` now replays each captured line's
  BG/window state and DMG sprite pixels, including colour-zero transparency, OBP mapping, OAM
  ordering, flips, 8x16 tiles, and behind-background priority. The real ingame transition fixture
  at frame 330 (hardware SCY=$07) compares all 23,040 pixels with zero differences; the enemies
  fixture compares another 23,040/23,040 at frame 14,495. The checker selftest rejects malformed
  captures and exercises positive/negative sprite composition. DX/CGB palette rendering remains a
  separate, explicitly unclaimed instrument path.
- notes: render_room (tools/extract/dump_room.py) is an INSTRUMENT for verifying extraction, not the game view. It is validated by comparing it against SameBoy's own picture pixel for pixel in check-extract.sh, and that gate is itself validated against corrupted renders (instrument I008). The former requirement to validate against mGBA is retired: there is no hand-written rasteriser to validate, and SameBoy's picture is already the independent oracle.

## tooling

### symbol-table — rom.sym -> C++ symbol table for hooks and state view
- status: re-verified
- deps:
- evidence: src/gb/symbols.cpp parses rgbds rom.sym: 10,795 symbols, 475 in WRAM, 0 lines rejected. Tested to REFUSE a missing file, an empty file and an unparsable file rather than return an empty table.
- where: src/gb/symbols.cpp
- gap:
- notes: cross-roadmap dep: disasm-gate.

### write-watchpoint — Watch a guest address and report who wrote it
- status: re-verified
- deps: symbol-table
- evidence: Built as ffa --watch <sym|$hex> (src/probe/trace_points.cpp, src/gb/machine.cpp on_write). SameBoy's GB_set_write_memory_callback, observation only — the callback always returns true so a write is never prevented. Reports only value CHANGES, with the PC that made them. Validated against both classes: an address that is written prints the transitions ($dfff, 1500 writes, 1 change), an address never written prints an explicit NEVER WRITTEN line, and an unresolvable name is refused naming it rather than silently watching nothing. IT ANSWERED THE QUESTION IT WAS BUILT FOR ON THE FIRST RUN: wMainGameState $00 -> $0f by PC~$485f, i.e. windowMenuStartSpecial (bank02:$4852) — issue #37's writer, after execution tracing had failed to find it.
- where: src/probe/ (alongside trace_points.cpp); SameBoy exposes GB_set_write_memory_callback in third_party/SameBoy/Core/memory.h
- gap:
- notes: Read-only in the same sense as trace_points: a write callback observes, it does not alter the guest. Keep it in src/probe/, which is the directory's rule.

## data

### aom-archive-inventory — AoM archive location, map ids and FFA correspondence
- status: re-partial
- deps:
- evidence: sk1.mpk in the Android 1.1.4 APK; M0000-M0031 minus M0009 imported; tools/aom_correspondence.py proves 386 of 974 used FFA rooms against AoM windows by door boxes, round trips and touch triggers, 213 likely by continuation and shape
- where: docs/aom-correspondence.md
- gap: 375 FFA rooms without evidence (map $01's forest, maps $04-$07 and $0F are mostly reached by entry/NPC scripts); several AoM map names are inferred
- notes: cross-roadmap dep: world-graph.

### aom-room-placement — AoM engine room placement (roomInfo_NN): per-type room size, grid, record names
- status: re-verified
- deps: aom-archive-inventory
- evidence: libmcfandroid.so MapJump 003c8824 copies roomInfo_<map> (0x910c bytes) to ModeGame+0x9d8; RoomLocalToWorldX/Z 003e3584/003e35b8, MakeRoomMinMax 003e61b8, IsInsideRoom 003e7278 place room (x,y) of type t at x*W_t, y*H_t; every imported map decodes with names matching their index; M0000/M0002 rebuild bit-identical
- where: tools/aom_engine_rooms.py
- gap: the two further type floats (-15 for 330x270 rooms) and the record's second int32 are unread
- notes:

## game

### state-view — Read player/entities/room from WRAM by symbol
- status: re-verified
- deps: sm83-core, symbol-table
- evidence: scripts/check-state.sh replays two recorded sessions on the real ROM and asserts the state view against the running game. Fixture 1 (interior, map $01 room 4,7): 1 on-screen entity, 1/1 matched vs OAM. Fixture 2 (outdoors, map $00 room 6,6, HP 10/19): SIX on-screen entities — player plus five enemies in slots 7-11 (collision $91, speed 2) — 6/6 matched within 16px. Player slot 4 confirmed from the ROM (createPlayerObject 'ld C,$04', collision $c9). Gate refuses when the ROM is absent and when a fixture is truncated, and guards against a vacuous 0-on-screen pass.
- where: src/game/state.cpp, scripts/check-state.sh, tests/fixtures/ingame.log
- gap:
- notes: Entity struct offsets (facing/speed/collision/Y/X/metasprite) now corroborated across 7 distinct objects of 3 kinds. Still unread: bytes 0b-15 of the struct, and the metasprite pointer is captured but not yet resolved to graphics (needs gfx-extract).

### native-overrides — Symbol-keyed native override seam (the mechanism, not the routines)
- status: re-partial
- deps: state-view, symbol-table
- evidence: The SEAM exists and is gated. A routine is named by symbol and has three modes: off (the ROM runs), verify (both run and are compared at the routine's return, every register including F, with counts), and on (the native body runs and the instruction FETCH at the entry point is answered with $c9, so a synthesised ret returns to the caller; the ROM body is never written to and runs again the moment the stub is removed). First routine: MultiplyHL_by_A (bank00 $2b7b), reimplemented instruction for instruction including the flags the final `dec B` leaves — 354 of 354 calls identical to the ROM across both fixture replays (scripts/check-overrides.sh). The gate fails on any disagreement AND on zero calls compared, and both failures were confirmed by mutation.
- where: src/hooks/overrides.cpp, src/gb/machine.cpp, scripts/check-overrides.sh, tests/hooks_tests.cpp
- gap: ONE routine is done and it is a pure arithmetic helper -- no routine that matters to the port's goals (smooth movement, a continuous camera) has been touched. And 'verify' proves only that a body's per-call result matches, NOT that the body is redundant: a CORRECTION recorded 2026-10-04 is that the promotion rule this step implied was backwards. Measured both ways: verify compares 354/354 calls identical (every register including flags), yet with the override on 461 bytes of the whole machine state differ at frame 1500 (two --save-state dumps diffed), because MultiplyHL_by_A costs 16 cycles against ~376 and the frame is gated on rLY / the logic-tick count. So the BODY is redundant while the TIMING is not. 'A routine is only promoted to on after a session in verify with zero mismatches' was false and has been DELETED -- zero mismatches is the condition for a routine being redundant, not for promoting it. Routine now carries changes_behaviour, MultiplyHL_by_A declares false, and set_mode/set_all REFUSE kOn naming the routine, CYCLE, #35 and the alternative, with Overrides::mode_of making the refusal observable instead of silent. Removing the refusal gives 10 failures; check-overrides.sh is untouched and still 354/354.
- notes: The seam is the deliverable of this step; the ROUTINES are the reimpl-* steps.

## render

### metatile-placement — Which pictures lie flat and which stand up
- status: authored
- deps:
- evidence: data/diorama/shapes.txt places each metatile FLAT or STANDING, per map, and groups adjacent cells into objects. Both verified rooms are fully placed: map $0d room (0,5) and map $03 room (0,0), 80/80 cells authored, checked against headless renders. `--tune` prints the room grid, the ROM's own class per metatile and what is still unauthored; it caught a real error in the authored data (metatile $16 is a wall corner on map $0d but furniture on map $03, so it cannot be a `*` entry).
- where: data/diorama/shapes.txt, src/world/metatile_shapes.cpp, src/world/diorama_mesh.cpp
- gap: Only two maps of sixteen are placed. Every other map's cells lie FLAT and are counted as unauthored on every render.
- notes: cross-roadmap dep: map-extract, dx-palettes, metatile-collision. THIS STEP IS NOT REVERSE ENGINEERING AND MUST NOT BE TREATED AS SUCH. The ROM has two bits bearing on form — blocks-land and blocks-air — and no shape table exists to recover: a tree, a cliff and a house wall all block both. So placement is a judgement about what each picture depicts, authored by hand, and marked `authored` rather than `re-verified` on purpose. What IS reverse-engineered here is unchanged: passability (claim C021) still decides collision, and authoring never touches it.

### hd2d-render — SDL3 GPU diorama renderer
- status: re-partial
- deps: state-view, metatile-placement
- evidence: The SDL3 GPU renderer reconstructs shipping FFA BG art and native actor/OBJ presentation through verified boundaries. `CliffEmbeddingLibrary` decodes all 256 map-$00 rooms before streaming, labels 15 horizontal components, derives 22 acyclic upper/lower relations, rejects orphan plateaus, and assigns ordinal levels 0..4. Pictured facade depth is not height. The authored plateau table covers all 14 elevated components by FFA map-space anchor, spans heights 2..9, and is rejected if it changes the FFA order. Its calibration is re-checkable: `tools/measure_plateau_heights.py` re-measures all 14 against the private M0000 cache and re-verified 2026-10-04 that every one still matches the coordinate-locked AoM median (delta 0 on all 14, over 415,608 quarter-cell samples), while `tools/check_plateau_heights.py` checks the cache-free invariants in the gate. Both replaced measurement tools that commit aa75665 had deleted, leaving the heights momentarily unverifiable. Complete source cliff runs interpolate once between those metric endpoints; `world_z = source_z + height` turns them into steep faces and flat shifted caps, while 319 globally owned edge closures make the projected mesh continuous across rooms. `RoomMesh::project_guest` and static props use the same transform. The exact correspondence atlas maps 256/256 FFA rooms to `M0000_xx_yy`; room-owned collision samples cover 13/15 components, visual fallback resolves 15/15, and all 14 authored heights match the mapped medians. Real DX/Vulkan rooms (7,4), (7,5), and (3,3) streamed 25/25 chunks with no clear profile gaps; the corrected 3x3 comparison includes `M0000_07_04` through `_07_06`, 9/9 named cells, and 5,954 triangles. The cache decode and floor sampling are one module, `tools/aom_world_cache.py`, shared with `tools/aom_room_reference.py`, which samples M0000 floors per FFA cell at the 1/16 lattice in the source and world frames, drafts `level-row` grids and compares authored LÖVE rooms: on 2026-10-08 the 48 hand-authored rooms had 2016 of 3758 judged world-frame cells over the 0.5-cell tolerance, and only (7,5) and (7,6) none (issue 0161).
- where: src/app/scene_assets.cpp, src/world/outdoor_terrain.cpp, src/world/cliff_height_calibration.cpp, src/world/cliff_embedding.cpp, src/world/room_scenes.cpp, src/world/room_patterns.cpp, src/world/terrain_support_geometry.cpp, src/world/diorama_mesh.cpp, src/app/connected_world.cpp, data/diorama/terrain/00.plateau-heights, tools/map_world_correspondence.py, tools/measure_plateau_heights.py, tools/aom_world_cache.py, tools/aom_room_reference.py, tools/compare_runtime_aom.py, docs/terrain-generation.md, tests/room_patterns_tests.cpp, tests/world_tests.cpp
- gap: The calibrated embedding is evidenced only for connected outdoor map $00; other maps remain flat. Vine mount/dismount still needs authored 3D climb paths beyond the native on-vine predicate. The AoM visual panel is not one simultaneous Vita framebuffer. Native audio remains outside this renderer step. UI/text presentation is partial: the diorama has semantic RmlUi status, but the original dialog/window tile layer remains unpresented.
- notes: cross-roadmap dep: gfx-extract. Terrain walls now emit axis-aligned vertical faces on the shared 1/16-cell lattice. The
  authored contour remains the topology authority, while fractional spans quantize to voxel
  boundaries and each emitted face samples one source pixel. This supersedes C088's true-quad
  contract; complete room coverage remains a separate gap.

### entity-interpolation — Interpolate entity poses between guest ticks (the smooth-movement want)
- status: skip-by-design
- deps: state-view
- evidence:
- where: src/app/window.cpp (the presentation loop), src/app/gameplay_runtime.cpp (vanilla/enhanced cadence), src/game/state.h (entity identity), src/app/live_scene.cpp (the draw-state seam); NOT camera_rig.cpp, see the gap
- gap: NOT WANTED. The user declined this twice, the second time explicitly ('again I don't want
  interpolation'). It is not a technical block and nothing here is asking to be reconsidered — do not
  re-scope it, do not raise it as the next step, and do not treat the notes below as an invitation.

  Left in the roadmap rather than deleted for one reason only: 'smooth movement' was the stated motive
  for the whole native override table, so a future session finding that motive in some other document
  needs to be able to see that the interpolation route was considered and declined, and not go build
  the override machinery to chase it.
- notes: Kept only as the record of a declined route. Claim C051's project-wide 1:1 presentation
  statement was falsified by the explicit gameplay-mode scheduler: vanilla remains one guest tick
  per presented step, while enhanced consumes the ROM's room-scroll ticks and presents only the
  settled destination. This is a transition-specific cadence change, not entity interpolation and
  not a reason to revive the declined route. The camera's smoothing remains exponential damping
  toward a target, NOT interpolation between ticks (claim C052).

## reimpl

### reimpl-tick — Whole-tick migration boundary: decide and record where the port takes over
- status: authored
- deps:
- evidence: Claim C042 supplies the number the gap paragraph said was missing: MainLoop's catch-up loop runs a SECOND tick within one frame on 0.8-2.2% of ticks (24, 53 and 65 catch-up ticks per 3000 frames across ffa.state, dx.state and dx-cave.state; real on the base image too). Some frames run ZERO ticks. This is a direct challenge to this step's own 'the cycle problem dissolves by construction' claim: a native tick has no cycle budget and runs exactly once per frame, so it diverges from the ROM on 1-2% of ticks unless it models how long the tick would have taken on a DMG — a cycle model of the code it just replaced. Architecture judgement escalated 2026-08-12; decision NOT yet recorded, and per this step's own note no bank translation starts until it is.
- where: third_party/FFA-Disassembly/src/bank00.asm MainLoop 00:1fd5, mainLoopPreInput 00:217b, mainLoopPostInput 00:2190
- gap: DECIDED 2026-08-12 — see notes. Nothing is blocked on this any more; the terminus is written down and the routine-at-a-time line is closed.
- notes: cross-roadmap dep: timing-surface, reimpl-tile-collision. THE BOUNDARY IS THE TICK, REDEFINED: the native unit is tick(state, input, budget), where 'budget' is the truncation decisions the rLY sites would have made, and the SCHEDULER — how many ticks run per presented frame — moves OUT of the tick and becomes explicit port policy. No cycle model of the replaced code is kept anywhere. During verification the budget is RECORDED from the oracle and injected; in shipping it is an AUTHORED policy. Record-and-inject where fidelity is needed, author where divergence is chosen (the same shape as FFA's record-and-replace presentation rule: never re-derive what the original computed, capture it).

  CORRECTION TO THIS STEP'S OWN EARLIER WORDING: 'the cycle problem dissolves by construction' was wrong and claim C042 is the counterexample — the catch-up loop runs a second tick on 0.8-2.2% of ticks, and those ticks are NOT idempotent (mainLoopPostInput ticks all timers with A=$ff, runs updateStatusEffects, animateTiles, playerHousekeeping every time; catch-up is the constant-game-speed mechanism). What is true is weaker and still decisive: at tick granularity the cycle problem COLLAPSES FROM AN UNBOUNDED SURFACE TO TWO INJECTABLE SCALARS PER TICK — the values the <=6 rLY reads return, and the catch-up count. C023 says at ROUTINE granularity every instruction's cycle count is load-bearing; C026 says at TICK granularity nothing else gets through (rSTAT loops absorb, there is no timer). That reduction survives C042 intact.

  GATE A — per-tick lockstep with budget injection. THE verification gate, and it can genuinely go green. Run SameBoy over the replay fixtures; at each 00:$1fde snapshot WRAM+HRAM+OAM and record what each rLY site returned during that tick plus wVBlankDone at entry. Feed the identical snapshot, input and recorded rLY sequence to the native tick; require byte-identical WRAM+OAM (HRAM minus the I/O shadow) at tick exit, every tick, whole corpus, denominator reported. This verifies the TRANSLATION, which is the only thing that can actually be wrong, and it makes the work incremental: a wrong instruction fails at the first tick that executes it, not 1500 frames later as 202 mystery bytes (issue #35).

  GATE B — the authored divergence, marked as authored, NOT a bit gate. Shipping runs one tick per presented frame with a never-truncate budget. Claim to record alongside: given C026 holds and Gate A is green, shipping behaviour differs from the hosted game only through those two knobs — a theorem conditional on the enumeration, whose falsifier is C026's falsifier. Claim C043 sizes the risk and it is small: the rLY deadline truncates real work 0-3 times per 3000 frames, so never-truncate means 'a few tiles land a frame earlier'.

  EXPLICITLY REJECTED: free-running whole-state A/B equality against SameBoy, which this step used to ask for. C042 makes it structurally unattainable, and specifying it would be writing down a gate designed to fail.

  WHEN TO ACTUALLY DO IT: not yet, and not for the number. Translating 59,531 lines as an end in itself finishes in a state that behaves exactly like what already ships. The one thing it buys is THE ABILITY TO CHANGE THE SIMULATION AT ALL — today the port is read-only behind the glass, because the only mutation seam that exists is the one C023 killed. Start translating when a specific gameplay-touching feature demands it, not before. The preconditions stay good in the meantime: 256 KiB of SM83, four banks pure data, 1,692 unidentified lines, byte-identical rebuild.

  INFERENCE BOUNDARY: that recorded-rLY injection is a COMPLETE interface rests entirely on C026's enumeration. If C026 falls, Gate A's interface is incomplete and this decision inherits the wound.

## presentation

### native-reference-colour — Hand-authored native colour grade
- status: authored
- deps: rom-provision
- evidence: src/app/native_reference_palette.cpp and native_reference_palette_tests.cpp define eight hand-authored four-colour banks; base-ROM-only native Vulkan renders differ from --colors dmg; no DX image or palette-table input
- where: src/app/native_reference_palette.{h,cpp}, src/app/native_player_presentation.cpp, src/app/native_authored_world.cpp
- gap: This is a visual reference judgement, not byte-faithful DX reconstruction.
- notes: DX palette implementation remains isolated to the embedded oracle path; native runtime uses the authorial mode by default and DMG mode as an explicit comparison.
