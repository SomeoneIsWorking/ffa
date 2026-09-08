# RE Frontier — the ordered RE dependency chain toward a faithful FFA port

Tracked by `tools/re_frontier.py` (consult it FIRST; update it in the SAME commit
that changes a step). This is the fine-grained companion to `docs/codemap.md`:
the codemap says *what subsystem exists*, this says *which ordered RE step is
real reverse-engineering vs a hack that jumped ahead*.

**Hard rule (no hacks / no fallbacks):** a `⛔ hack` status is DEBT, never an
acceptable resting state. It marks a shortcut standing in for absent RE and MUST
be removed as its real mechanism lands. `re_frontier.py hacks` is the debt list;
`re_frontier.py next` tells you the next RE-ready step.

**`re-verified` MEANS FAITHFUL to the real target — not "the mechanism runs."** A
step is `re-verified` only when its OUTPUT matches the real game/binary (look /
sound / behavior) on real data. An internal trace ("bytecode reached the call
site", "N rows attached") is a mechanism check, NOT faithfulness — if it runs but
the result doesn't match the real target, it is `re-partial` with the
faithfulness gap named. The user observes the running system; that observation
overrides any internal trace.

**Fail fast & loud:** a failure must surface loudly, never silently fall back —
unless the fallback IS intended behavior of the real target being reproduced.

Statuses: ✅ re-verified · 🟡 re-partial (honest gap) · 🔬 in-progress ·
⛔ hack (debt, must remove) · ✍ authored (a judgement, not RE) · ⬜ todo ·
➖ skip-by-design · ⏸ blocked (computed).

<!-- Machine-edited by tools/re_frontier.py add/set. Format: `## <area>` sections;
     each entry is `### <id> — <title>` followed by `- <field>: <value>` lines. -->

## foundation

### rom-provision — Identify and provision the base ROM + DX patch
- status: re-verified
- deps:
- evidence: SHA-1 verified against known images; DX patch applied in C++ reproduces sha1 1ef57a4e566ad2339ed0a66389f838752df9c071 (1451 records/42594 bytes), confirmed live by --dx on the player's own files. The Godot product uses the same exact base-image identity, accepts a direct path or scans a bounded ZIP for exactly one matching image, transactionally imports ZIP bytes into private user storage, and persists the selection; its four-check setup test rejects invalid replacement and ambiguous exact matches. NOTE: this field cited f47e6ca7 and an 'independent' Python cross-check until 2026-08-11; issue #22 had already retracted both — the $ff-padding bug made 768 KiB of the expanded image wrong, and the cross-check was CIRCULAR because the expected value came from the same faulty applier. src/core/rom_source.h has been right the whole time
- where: src/core/rom_source.cpp, godot/assets/ffa_rom_source.gd, godot/assets/ffa_rom_setup_self_test.gd, godot/app/native_game_shell.gd, love/assets/rom_archive.lua, love/assets/rom_source.lua, love/app/rom_setup.lua
- gap:
- notes:

### disasm-gate — Prove the disassembly describes exactly this ROM
- status: re-verified
- deps: rom-provision
- evidence: scripts/build-rom.sh: rebuilt ROM byte-identical to player's copy; 10,795 symbols emitted. Gate run against both classes (passes on real ROM, exits 1 on a random file).
- where: scripts/build-rom.sh
- gap:
- notes:

## machine

### sm83-core — SM83 CPU + MBC2 + timer + interrupts, byte-exact
- status: re-verified
- deps: disasm-gate
- evidence: Replaced by SameBoy Core (submodule, MIT, unmodified, pinned v1.0.3-5-g213a12c) — a core already verified against hardware test ROMs. FFA boots to a pixel-correct title screen and responds to input.
- where: src/gb/machine.cpp, cmake/SameBoy.cmake
- gap: no CPU yet
- notes: Decision: at Game Boy scale a hand-written core buys nothing but weeks of divergence-chasing. SameBoy also supplies the three hooks this architecture needs: GB_get_direct_access (state view), GB_set_execution_callback (native overrides), and rgbds .sym loading.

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

### timing-surface — Enumerate every way cycle count can leak into game state
- status: re-verified
- deps: disasm-gate
- evidence: See claim C026 for the full enumeration and the method caveat. Six rLY reads (five direct, one indirect via 'ldh A,[C]' with C=$44 at 00:1e0e), six rSTAT mode-0 spin loops (00:0360/0365, 00:1d67/1d6c, 00:1d7c/1d81), no read or write of any timer register in any bank, isrTimer is a dummy handler, DisableLCD called once at boot. Plus the MainLoop vblank catch-up loop (00:1fe7), which decides how many logic ticks run per frame.
- where: third_party/FFA-Disassembly/src/bank00.asm
- gap:
- notes: This bounds the override problem instead of leaving it as folklore. The rLY sites are one-shot deadlines that TRUNCATE work, so a routine that finishes early changes how much the frame gets done — that is the leak. The rSTAT sites are busy-waits that absorb timing differences rather than transmitting them. Claim C023 and issue #35 attribute the observed divergence to processBackgroundRenderRequests, but the two symbols issue #35 cites as first divergences belong to the MainLoop catch-up loop and to vblankGraphicsVRAMCopy; PBRR touches neither and is gated on wVBlankDone==1 exactly, so during catch-up it does nothing at all. The class is right, the named cause is under-determined, and neither larger coupling is recorded there.

## tooling

### symbol-table — rom.sym -> C++ symbol table for hooks and state view
- status: re-verified
- deps: disasm-gate
- evidence: src/gb/symbols.cpp parses rgbds rom.sym: 10,795 symbols, 475 in WRAM, 0 lines rejected. Tested to REFUSE a missing file, an empty file and an unparsable file rather than return an empty table.
- where: src/gb/symbols.cpp
- gap:
- notes:

### write-watchpoint — Watch a guest address and report who wrote it
- status: re-verified
- deps: symbol-table
- evidence: Built as ffa --watch <sym|$hex> (src/probe/trace_points.cpp, src/gb/machine.cpp on_write). SameBoy's GB_set_write_memory_callback, observation only — the callback always returns true so a write is never prevented. Reports only value CHANGES, with the PC that made them. Validated against both classes: an address that is written prints the transitions ($dfff, 1500 writes, 1 change), an address never written prints an explicit NEVER WRITTEN line, and an unresolvable name is refused naming it rather than silently watching nothing. IT ANSWERED THE QUESTION IT WAS BUILT FOR ON THE FIRST RUN: wMainGameState $00 -> $0f by PC~$485f, i.e. windowMenuStartSpecial (bank02:$4852) — issue #37's writer, after execution tracing had failed to find it.
- where: src/probe/ (alongside trace_points.cpp); SameBoy exposes GB_set_write_memory_callback in third_party/SameBoy/Core/memory.h
- gap:
- notes: Read-only in the same sense as trace_points: a write callback observes, it does not alter the guest. Keep it in src/probe/, which is the directory's rule.

## data

### map-extract — Decode map headers, RLE room grids, metatiles + collision
- status: re-partial
- deps: disasm-gate
- evidence: All 1100 rooms in all 16 maps decode. Verified against 34 rooms captured from human play across seven maps and BOTH encodings (29 RLE, 5 template, including a cave): 2717/2720 cells, 32/34 rooms exact. The DX patch touches no records in banks 05-07, so DX-harvested rooms are valid ground truth for the base-ROM decoder.
- where: tools/extract/ffa_rom.py, tools/extract/dump_room.py, scripts/check-extract.sh
- gap: One visited cell still differs from static decoding, so by this document's own rule this
stays re-partial: map $01 (4,7) cell (9,5) is ROM $49 vs game $6c. Claim C040 and the paired trace
identify it as a script `setRoomTile` rewrite, not decoder debt. The map $04/$06 door-pass cells are
reproduced by the entry-direction decoder (claim C047). Claims C007 and C009 asserted the opposite
until 2026-08-11 and are falsified.

  THE LARGER GAP, RESTATED 2026-08-12 because its arithmetic was stale again. 'All 1100 rooms decode'
  is a MECHANISM check — nothing crashed — not faithfulness. The line used to say '51 of 1100 rooms
  have ever been walked'; tools/coverage.py now reports 62, and tools/extract/check_harvest_grids.py
  scores 15677/15680 cells over 196 room-visits on 52 rooms. Either way the shape of the gap is the
  same and it is large: about 94% of the decoder's output has never been compared with anything the
  game produced, because comparison needs a visit and the corpus is where people happened to walk.
  tools/extract/world_census.py is the static counterpart — it says what the world IS (1100 rooms,
  88000 cells, 5 tilesets) without an emulator, but it cannot check the decoder against the game.
- notes: 11-byte map headers (src/data/map/headers.asm), 6-byte metatiles (src/data/metatiles.asm)

### gfx-extract — Decode tilesets, sprite sheets, metasprite tables
- status: re-verified
- deps: disasm-gate
- evidence: Background tilesets decode from the map header gfx pointer and render rooms pixel-identically to the machine (check-extract.sh). CHARACTER sprites are composed from live OAM+VRAM instead: tools/extract/compose_sprites.py rebuilt all 6 on-screen characters of the enemies fixture as 16x16 RGB with correct transparency, from 12 OAM entries, matching the 6 entities the state view reports.
- where: tools/extract/dump_room.py (backgrounds), tools/extract/compose_sprites.py (characters)
- gap:
- notes: This step records the offline extraction instrument, not the shipping renderer. The shipping path now resolves actor ownership and metasprite selection natively at setMetaspriteForObject and never groups OAM. Metasprite tile numbers remain VRAM slots, so the unfinished half is ROM→OBJ-atlas provenance: port addTileGraphicCopyRequest rather than matching live VRAM bytes back to ROM. Static sprite sheets remain useful for authoring HD replacements.

### dx-palettes — Locate and decode the GBC palette tables in the DX image
- status: re-verified
- deps: rom-provision
- evidence: The DX image renders correctly once the IPS expansion pads with $00 (was $ff): title screen exact, gameplay in full colour, 61/64 CGB palette entries programmed and dumpable via --dump-palettes. Verified against SameBoy's own headless tester, which reproduced the garbled output before the fix and the correct picture after. The state view still works on the DX image (OAM cross-check 2/2).
- where: src/core/ips.cpp, src/gb/machine.cpp (Model::kCgb), src/main.cpp --dx --dump-palettes
- gap: Palettes are captured per SCENE. Turning them into per-METATILE colour is the dx-attributes step, which has transcribed the whole chain from room coordinates to a cell's palette and reproduces 320/320 room cells from the ROM; only the $DA00 tile-class table is still read live.
- notes: Real RE work on the patched image, not a lookup. Do not fabricate colours pending it.

### room-overlays — Identify what rewrites room tiles after loading (exits/doors)
- status: re-partial
- deps: map-extract
- evidence: Decompiled loadRoomMetaTilesTemplated (bank00:255d) with Ghidra+SM83. Structure is now readable: a 4-iteration door loop (slot = 4 - counter) that writes TWO metatiles per door through the pointer pair in doorMetatileLocation[slot*8], with the tile values read from a 2-byte entry at index ((doorByte & 3) * 4 + 4 - counter) * 2; then a separate override loop terminated by $ff. getRoomMetaTilePointerYXinA (bank00:2546) confirms the row<<4|col packing.
- where:
- gap: TWO MECHANISMS, BOTH NOW IDENTIFIED. This gap used to end with 'the measurement: reach map $04
  room (4,0) or map $06 room (3,1)... which is what stops this'. Nothing stops it — issue #43 was
  RESOLVED the same day and this text was not updated, so re_frontier.py next kept pointing at a
  solved problem. It cost a re-derivation on 2026-08-12.

  1. SCRIPTS (claim C040, settled). On map $01 room (4,7) all five divergent cells are written by
     scriptOpCodeSetRoomTile (bank00:$0f1e) -> setRoomTile ($2400), traced with five paired hits
     whose DE registers are exactly the five cells known-divergences.json lists. The 'other caller'
     reaching an encoding-0 map is the script interpreter, which needs no encoding. Not decoding
     debt: the static data is right and the game changes it.

  2. THE TEMPLATED DOOR PASS (claim C047, issue #43 RESOLVED). The old hypothesis here — 'the door
     byte is likely RUNTIME door state' — is BACKWARDS, and the listing says so plainly at
     bank00:$255d. The door byte is STATIC (ld A,[HL+] walking the room's own door data), and
     wDoorStates is an OUTPUT of this routine, not an input: $2573 clears it and $25b3-$25b7 ORs in
     getBitValue(4-B) for each door the pass SKIPS. The runtime input is C, which is A passed through
     objectReverseDirection ($29e4) — the ENTRY DIRECTION. 'srl C / jr C' skips the door-value table
     for the side you walked in through, so the template's own metatiles stand there. The two callers
     differ exactly there: $2778 (loadMap) passes $00 so no door is open; $26b9 (room-change) passes
     a live direction. Ported as decode_template_room(entry_dir); check_harvest_grids.py scores
     template maps 2080/2080 cells across five maps.

  WHAT IS ACTUALLY LEFT, and it is C047's own falsifier rather than a decode gap: the entry direction
  was INFERRED from which value reproduces the grid, never observed. No trace confirms C at $26b9 for
  those visits, and every direction with bit 2 set gives the same answer — so the evidence pins the
  AXIS (south), not the exact bitmask the caller passed. Confirming it needs a live trace of $255d in
  either room, which is the reachability problem the old text described; the difference is that this
  would CONFIRM a resolved answer rather than obtain a missing one.
- notes: Denominator, from tools/coverage.py over every room anyone has walked into: 49 of 52 harvested room-visits decode EXACTLY from the ROM. The 3 that do not are all overlay cells and two of the three are the SOUTH door pair (4,7)+(5,7) — map $04 room (4,0) and map $06 room (3,1), both $42/$43 in the ROM and $52/$53 in the running game. The third is map $01 room (4,7) cell (9,5), which is not in doorMetatileLocation at all. So the residue is small, bounded and named rather than a vague 'some cells differ'. Lead: doorMetatileLocation (bank00:221d) writes north (4,0)+(5,0), south (4,7)+(5,7), west (0,3)+(0,4), east (9,3)+(9,4). Two of map $01 room (4,7)'s five divergent cells ARE the north door pair. The other three — (4,1),(5,1),(9,5) — are not in that table, so a second mechanism is involved. loadRoomMetaTilesTemplated runs the door pass only for encoding 1, yet map $01 is encoding 0, so some other caller must reach it.

### template-maps — Decode template-encoded room data (9 of 16 maps)
- status: re-verified
- deps: map-extract
- evidence: check_harvest_grids.py scores the decoder against the 80 metatile indices the GAME loaded on every harvested room-visit: TEMPLATE maps 2080/2080 cell(s) across five maps ($02 320/320, $03 240/240, $04 480/480, $06 160/160, $0d 880/880). Whole corpus both encodings 15635/15680 over 196 room-visit(s), 52 distinct rooms, 10 maps, 0 unparsable lines. Instrument I014, claims C008 and C047. The last defect — the $42/$43-vs-$52/$53 south door on maps $04/$06 — was NOT a decode fault: loadRoomMetaTilesTemplated (bank00:$255d) leaves the door you walked through OPEN ('srl C / jr C' at $257b), so a room entered by scrolling keeps the template's own metatiles. Ported as decode_template_room(entry_dir=...), default 0 = the loadMap path. Proven statically: the bare template already holds $52/$53 in both rooms, and sweeping entry_dir reproduces the game's grid for exactly the bit-2 (north) directions, which reverse to south — the side walked in from. Issue #43 resolved.

  REMAINING LIMIT, stated rather than hidden: this verifies metatile INDICES on rooms real play reached (52 distinct of a much larger world), not pixels and not unvisited rooms. The entry direction is INFERRED from grid matching rather than observed, so it pins the axis and not the exact bitmask (C047's falsifier).
- where: tools/extract/ffa_rom.py decode_template_room
- gap:
- notes: The door-value base was pinned only by disassembling bank00:255d: PUSH DE/PUSH HL then POP DE/POP HL SWAPS them, so DE becomes the map table pointer and +2 lands on room_addr+6. The decompiled C left this ambiguous; the raw instructions settled it.

### metatile-collision — Decode metatile terrain-type semantics
- status: re-partial
- deps: map-extract
- evidence: Mechanism read from checkTileCollision (bank00:190f), whose authored header says A = object collision flags and HL = tile attributes. The object byte & 7 selects a movement mode — .land (1), .air (3), .water (5) are the disassembly own labels — and each masks the tile attribute word: land $30, water $c0, air $400, mode 4 $200, mode 2 $100. Word = attr_a | attr_b<<8. Confirmed by the player and enemies all being mode 1 (bytes $c9 and $91), and by attr_a & $30 drawing a correct walkable interior for map $01 room (4,7).
- where:
- gap: The rule recorded here was the FIRST STAGE only. bank00:1983 shows the land branch is two-stage — (attr & $30)==0 takes a getDoorStatus path that can still pass, and call_00_1a0b (00:1a0b) splits $20 from $10 into a half-tile parity test on the coordinates — and .water (00:1957) has the identical shape with $c0/$80/$40. The full rule is now transcribed in reimpl-tile-collision. This step was marked re-verified on the incomplete rule with no verification against the running game at all — its only empirical support was an eyeballed walkable interior for one room plus a fit that failed at 96.9%%.

  UPDATED 2026-08-12 — WHY THE UNNAMED MODES CANNOT BE VERIFIED THE OBVIOUS WAY. The exact oracle was
  filtered to the player, which was a leftover from the delta-based model and a pure loss for an
  oracle that reads the guest's own registers. Widening it to every object raised mode-1 coverage
  from 1696 player calls to 2160 across all objects, all agreeing. It did NOT retire the unnamed
  modes, and the reason is now measured rather than assumed:

      mode 0: 152 call(s) seen but 0 VERIFIED (no verdict of its own)

  RESOLVED the same day, and 'mode 0' turned out not to be a movement mode at all.
  checkObjectTileCollisions ($18c0) calls checkTileCollision exactly ONCE, at $18d9, then returns;
  the other two call sites ($18f0, $1902) belong to a SEPARATE routine,
  checkProjectileTileCollisions ($18dd) -- 'used for enemy projectiles, player attacks, and spells'
  per the disassembly's own header. Its verdicts sit at $18f3 and $1905, which nothing was
  watching. Those 152 calls a run reach mode 0 legitimately because the $18f6 branch, taken when
  (flags & $f0) == $40, skips the 'and A,$07 / jr Z, noCollision' guard the sibling path applies at
  $18e6.

  With all EIGHT consumer sites watched -- four in bank 00's movement dispatch, two NPC sites in
  bank 03 ($44a0, $550f, bank-qualified because those addresses exist in every bank), and the two
  projectile sites -- every call the game makes is accounted for. Fixtures: mode 0 152/152, mode 1
  342/342 verified of seen, 0 dropped. An 8000-frame explore: mode 1 2537/2537, mode 2 8/8, mode 3
  18/18, 0 dropped. Zero disagreements anywhere. Claim C046.

  STILL UNEVIDENCED: modes 4, 5, 6 and 7. The probe prints CALLED-BUT-NEVER-VERIFIED and DROPPED
  counts every run, so a ninth consumer site or a pairing break announces itself instead of hiding
  as a missing mode.

  MEASURED 2026-08-12 rather than assumed: a LONGER RUN DOES NOT HELP. 30000 frames from dx.state
  with --exercise-parity reaches 8490 calls and still only modes 1 (8416), 2 (56) and 3 (18), all
  verified, nothing dropped. The missing modes are tied to object types the explorer never causes
  to exist, not to a sample size.

  WHERE THE ANSWER LIVES, located so the next attempt does not start from a question. The movement
  mode is the low 3 bits of the object's collision byte, which getObjectCollisionFlags (00:$0c6d)
  reads from wObjectRuntimeData[slot * 16 + 2] — RUNTIME WRAM, so it is written at spawn, not read
  from a table the extractor can walk. Watching that byte names the two writers:

      00:$0a97  spawn        slot 0 <- $40   (mode 0; note $40 & $f0 == $40 is exactly the
                                              projectile branch condition at $18e1)
      00:$0c97  per-object   slot 4 <- $c1 / $c9 toggling (the player, mode 1)

  CLOSED 2026-08-12 — every source of a collision byte in this ROM is enumerated, and for two of
  the modes the answer is that NOTHING uses them. The mode is createObject's C argument
  (00:$0a96 `ld [HL], C`), createObject has exactly SEVEN callers, and that list is complete rather
  than grep-complete: no `jp createObject`, no `dw createObject`, and no raw `$74 $0a` bytes
  anywhere in the listing outside them, on a listing that reassembles byte-identical.

      00:$0c04  initObjects          C = $40                       mode 0
      00:$0ede  specialEffectInit    C = $07                       mode 7
      01:$509e  player creation      C = $c9                       mode 1
      01:$5d71                       C = $40                       mode 0
      04:$43e9  bossCreateObjects    C = $20 (ld C,$20 at $43da)    mode 0
      03:$42da  spawnNPC             npcDataTable[type].byte0      modes 1x178, 3x8, 5x2, 7x3
      09:$426d  spawnProjectile      projectileDataTable[t].byte0  modes 0x7, 2x33

  Both tables are bounded by the next symbol and both divide with ZERO remainder at the stride read
  off the code's own shifts: npcDataTable 03:$5f5a..$7142 = 4584/24 = 191 exactly;
  projectileDataTable 09:$4479..$46f9 = 640/16 = 40 exactly.

  UNION: modes 0, 1, 2, 3, 5 and 7 have an owner. MODES 4 AND 6 HAVE NONE — dead branches in this
  ROM (claim C050). This also explains the last mode that had no static source: mode 2, observed 56
  times live, is the projectile class.

  WHAT REMAINS, small and named. Modes 0/1/2/3 are verified against real play (C046). Mode 5 is
  water, carried by exactly two NPCs (#94, #95) — reachable, so the water branch can get real
  evidence WITHOUT a boat, correcting an assumption recorded twice earlier. AND THE TARGET IS NOW
  A NUMBER: setNpcSpawnTable (03:$444a) indexes NPCSpawnPointers (03:$7142, bounded by
  data_03_73d0, 654/6 = 109 entries exactly) and picks one of four options per slot. Exactly four
  entries offer a water NPC, all on slot 2 and all at 3-in-4 odds:

      index  0 and  8 -> $7518  options [2, 94, 94, 94]
      index 28 and 29 -> $7520  options [3, 95, 95, 95]

  The live index is readable with `--watch $c5ae` (and the rolled types at $c5a8..$c5ad). On
  dx.state the explorer only ever sees index $03 and $32, which is why 30000 frames produced no
  mode-5 call — the water tables are simply not active where issue #41 confines it. So exercising
  the water branch means reaching a room whose spawn index is 0, 8, 28 or 29, and any candidate
  room can be checked in one run without knowing the mapping in advance. Mode 7 is
  specialEffectInit plus three NPCs (#12-#14). Modes 4 and 6 need no evidence because nothing
  reaches them, and the probe prints the per-mode census every run, so if one ever fires C050 is
  falsified on the spot.

  CAVEAT KEPT: each table's length rests on the next symbol marking its end. Reading npcDataTable
  unbounded past that boundary DOES show modes 4 and 6, first at records #197/#199 — the whole
  result turns on the bound, and the zero-remainder division is evidence for it, not proof.

  CAUTION, recorded as issue #46: the first widening produced 98 mode-1 'disagreements' and two
  newly-'verified' modes, ALL of them mispairings — an object's call scored against a different
  object's verdict. The probe now requires wObjectIDCopy to match at both ends and reports dropped
  captures (168 on an 8000-frame explore run) as pairing failures rather than as evidence. Do not
  trust a per-mode figure from a build without that guard.
- notes: Type histograms: outdoor {0:1, 2:1, 4:60, 5:35, 6:2, 7:29}; indoor {0:34, 1:8, 3:1, 4:24, 5:39, 7:2}; caves {0:47, 1:1, 4:11, 5:59, 7:5}. Note the DX patch EDITS metatile tables (bank 08), so collision analysis must use the BASE ROM, not DX rooms.

### dx-attributes — Per-cell CGB palette: derive the DX attribute map from the ROM
- status: re-verified
- deps: dx-palettes, gfx-extract
- evidence: The chain is transcribed and reproduces what the game draws, with no live state at all:

      scene      = (roomX << 4) | roomY
      sel        = image[bank \$11][ (((map & \$7f) + \$41) << 8 | scene) - \$4000 ]   // ATTRIBUTE page
      pal_sel    = image[bank \$11][ (((map & \$7f) + \$61) << 8 | scene) - \$4000 ]   // PALETTE block
      pal_sel    = pal_sel or 31                                      // 0 is a SENTINEL, see gap
      rgb        = image[bank \$10][ \$4100 + pal_sel * \$40 ... +64 ]  // 8 palettes x 4, BGR555
      attr(quad) = image[bank \$12][ ((sel + \$41) << 8 | metatile.tiles[quad]) - \$4000 ]

  The two selectors are SEPARATE tables and this step asserted one for both until 2026-08-12; they
  agree on only 228 of the world's 1100 rooms, so most of the world was coloured from the wrong
  block (issue #53, claim C058 replacing the falsified C038).

  Found by watching each stage's write with bank-qualified traces and reading DX banks \$10-\$13 in
  Ghidra — code the base ROM does not contain, so no disassembly covers it. Claims C034-C039.

  VERIFIED THREE WAYS, each with a different denominator:
    - 1920/1920 cells over six SETTLED scenes, predicted from (map, room, grid) alone.
    - 64/64 palette bytes against CGB palette RAM on six scenes; all 32 selectors give distinct
      blocks and the two seen in play differ in 38 of 64, so the match discriminates.
    - 4952/4960 cells over 62 HARVESTED room-visits spanning ten maps, against the palette a real
      DX run drew — an oracle recorded months before the mechanism was known.

  Negative controls run, including one that did NOT discriminate and is recorded as such: an
  altered metatile scores 316/320; an unsettled frame is refused rather than scored; the wrong
  palette block scores 26/64; forcing page \$46 scores 184/320; but forcing the wrong ROOM still
  scored 320/320, because pages \$42 and \$4a are byte-identical over the 27 tiles that room uses.
- where: tools/extract/dx_attrs.py, docs/info/claims/034,035,036
- gap: **The chain is now DECOMPILED (claim C059), including the bias.** bank \$11:\$4000 computes both
  selectors and its \`add \$20\` to the high byte is why the palette table sits at bias \$61; bank
  \$10:\$4050 turns the selector into \`\$4100 + sel*\$40\`. Both were previously found by fitting and are
  now read out of the patch's own code. Confirmed live: the ROM's own \`[\$dc02]\` equals this
  derivation on 4 of 4 rooms.

  **THE SENTINEL RULE IS WITHDRAWN (2026-08-12, same day).** Every measurement behind "0 means block
  \$1f" was captured while `--goto-script` also ran a redundant synthetic loader call (issue #57).
  Re-measured through the fixed path, the one sentinel room tested programmes block **234**, not 31.
  The decompiled `ld a,\$1f` at bank \$10:\$405e is real code and its `[\$c00c]` condition has never
  been characterised, so a table-zero room is UNRESOLVED, not defaulted. The two-table derivation
  itself re-confirmed clean on three maps (\$00, \$08, \$0e) on rooms where the tables disagree.

  **What is genuinely NOT derivable, and it is a real limit rather than a to-do:** a table entry of
  \$7f routes through bank \$11:\$7f00, which indexes a table at \$7f80 by **live [\$d7d4]** plus a
  per-map base. Six rooms in the world take that path (maps \$02/\$03/\$04, two each) and no amount of
  static analysis can colour them — they get the \$7f table's dominant entry \$5e and are logged as a
  GUESS. The 0 sentinel (109 rooms) is decompiled at bank \$10:\$405e, but its substitution is
  conditional on \[\$c00c\], which has not been characterised. **Map \$0f (3,0) is settled** (issue #54,
  resolved): its table palette IS fetched — \$4050 is called with A=\$2e during the load — and a
  run-time effect then rests the scene on block 234. Blocks >= ~228 are an EFFECTS region (240-243
  run 23.3, 14.2, 8.0, 5.0 in mean luminance, a fade to black), not room palettes, so the static
  derivation is right to answer 46 and an effect over it is not this step's business. Corpus: 19 of 20 settled dumps exact across 13 of the 16 maps.

  The renderer is wired: \`--rom-room MAP:X,Y --diorama <png> --dx\` draws a room the machine has
  never been in, in DX colour, from the ROM alone. Cross-checked against the live path on a room
  that CAN be visited — map \$00 room (10,9) — where both build a 154344-vertex mesh, identical.
  The two pictures differ in 7.13% of pixels, which is the 8 sprite quads the live render has and
  the ROM render structurally cannot (there is no OAM without a machine).

  DENOMINATORS, after widening: the settled check now covers map \$00 (six scenes, pages \$01/\$09)
  and map \$03 (one scene, page \$0a) at 320/320 each with 64/64 palette bytes; the harvest
  cross-check covers ten maps at 4952/4960 cells.

  What remains:

  1. TWO CELLS out of 4960 disagree with what a real run drew: map \$07 room (1,1) cells (7,4) and
     (8,4). That room was captured in wMainGameState \$11, a menu, where the tilemap on screen is
     not the room's — consistent but NOT proven, and claim C039 carries it as the falsifier.
  2. The ROM path draws the STATIC room, so a cell a script or a door has changed is drawn as
     loaded. That is the room-overlays step, now split into a settled half (scripts, C040) and an
     open half (the templated door byte, issue #43). \`--check-rooms\` measures the residue: 32/34
     room-visits exact on the DX fixture, matching the Python reference cell for cell.
- notes: The room render itself is unblocked in principle by this: a room's attributes no longer need the PPU's own tilemap, only the tiles it would load. Do NOT fabricate a class table pending the loader RE.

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
- gap: ONE routine is done, and it is a pure arithmetic helper — no routine that matters to the port's goals (smooth movement, a continuous camera) has been touched. And `verify` proves only that a body COMPUTES the same thing: with =on the game still diverges, because the override costs 16 cycles where the routine cost hundreds and FFA's per-frame tile copying is gated on rLY (claim C023, issue #35). Nothing here is cycle-faithful, so `on` is currently only honest for overrides that are MEANT to change behaviour.
- notes: The seam is the deliverable of this step; the ROUTINES are the reimpl-* steps.

## render

### metatile-placement — Which pictures lie flat and which stand up
- status: authored
- deps: map-extract, dx-palettes, metatile-collision
- evidence: data/diorama/shapes.txt places each metatile FLAT or STANDING, per map, and groups adjacent cells into objects. Both verified rooms are fully placed: map $0d room (0,5) and map $03 room (0,0), 80/80 cells authored, checked against headless renders. `--tune` prints the room grid, the ROM's own class per metatile and what is still unauthored; it caught a real error in the authored data (metatile $16 is a wall corner on map $0d but furniture on map $03, so it cannot be a `*` entry).
- where: data/diorama/shapes.txt, src/world/metatile_shapes.cpp, src/world/diorama_mesh.cpp
- gap: Only two maps of sixteen are placed. Every other map's cells lie FLAT and are counted as unauthored on every render.
- notes: THIS STEP IS NOT REVERSE ENGINEERING AND MUST NOT BE TREATED AS SUCH. The ROM has two bits bearing on form — blocks-land and blocks-air — and no shape table exists to recover: a tree, a cliff and a house wall all block both. So placement is a judgement about what each picture depicts, authored by hand, and marked `authored` rather than `re-verified` on purpose. What IS reverse-engineered here is unchanged: passability (claim C021) still decides collision, and authoring never touches it.

### hd2d-render — SDL3 GPU diorama renderer
- status: re-partial
- deps: state-view, metatile-placement, gfx-extract
- evidence: The SDL3 GPU renderer reconstructs shipping FFA BG art and native actor/OBJ presentation through verified boundaries. `CliffEmbeddingLibrary` decodes all 256 map-$00 rooms before streaming, labels 15 horizontal components, derives 22 acyclic upper/lower relations, rejects orphan plateaus, and assigns ordinal levels 0..4. Pictured facade depth is not height. The authored plateau table covers all 14 elevated components by FFA map-space anchor, spans heights 2..9, and is rejected if it changes the FFA order. Complete source cliff runs interpolate once between those metric endpoints; `world_z = source_z + height` turns them into steep faces and flat shifted caps, while 319 globally owned edge closures make the projected mesh continuous across rooms. `RoomMesh::project_guest` and static props use the same transform. The exact correspondence atlas maps 256/256 FFA rooms to `M0000_xx_yy`; room-owned collision samples cover 13/15 components, visual fallback resolves 15/15, and all 14 authored heights match the mapped medians. Real DX/Vulkan rooms (7,4), (7,5), and (3,3) streamed 25/25 chunks with no clear profile gaps; the corrected 3x3 comparison includes `M0000_07_04` through `_07_06`, 9/9 named cells, and 5,954 triangles.
- where: src/app/scene_assets.cpp, src/world/outdoor_terrain.cpp, src/world/cliff_height_calibration.cpp, src/world/cliff_embedding.cpp, src/world/room_scenes.cpp, src/world/room_patterns.cpp, src/world/terrain_support_geometry.cpp, src/world/diorama_mesh.cpp, src/app/connected_world.cpp, data/diorama/terrain/00.plateau-heights, tools/map_world_correspondence.py, tools/measure_aom_height_reference.py, tools/compare_runtime_aom.py, docs/terrain-generation.md, tests/room_patterns_tests.cpp, tests/world_tests.cpp
- gap: The calibrated embedding is evidenced only for connected outdoor map $00; other maps remain flat. Vine mount/dismount still needs authored 3D climb paths beyond the native on-vine predicate. The AoM visual panel is not one simultaneous Vita framebuffer. Native audio remains outside this renderer step. UI/text presentation is partial: the diorama has semantic RmlUi status, but the original dialog/window tile layer remains unpresented.
- notes: Terrain walls now emit axis-aligned vertical faces on the shared 1/16-cell lattice. The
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

## audio

### audio — GB APU synthesis from ROM channel programs
- status: re-partial
- deps: sm83-core
- evidence: Claims C116/C131/C132/C133 and instruments I043/I044. The byte-identical bank-$0f sound engine selects 37 paired SFX programs and 30 three-track music programs. SFX decoding matches 37/37 requests and 178/178 channel events including termination and loops. Music provisioning resolves the complete reachable bytecode graph plus envelope/wave resources without retaining guest addresses; its native executor matches 1,042,955 ordered pulse/wave/pan writes across 649,606 lifecycle-traced guest frames. Shared native DMG oscillators render finite SFX, statefully stream endless SFX without truncation, and continuously buffer stereo music; production level-up/status flows exercise `$1c`, `$12`, `$1e`, finite/endless SFX suppression, request replacement, and final-lower-status restoration. The semantic `sSET_MUSIC` boundary selects persistent request 0..30, and schema v5 round-trips persistent plus active temporary requests.
- where: third_party/FFA-Disassembly/src/bank0F_soundengine.asm, godot/audio/{ffa_dmg_oscillators,ffa_apu_sfx_decoder,ffa_apu_sfx_stream,ffa_apu_sfx_synthesizer,ffa_apu_music_decoder,ffa_apu_music_sequencer,ffa_apu_music_synthesizer,native_audio,sfx_register_oracle_runner,music_register_oracle_runner}.gd, godot/assets/ffa_asset_cache.gd, godot/app/{native_game_session,native_status_infliction_controller}.gd, src/app/{sfx_register_oracle_main,music_register_oracle_main}.cpp, tools/check_{sfx,music}_register_oracle.py
- gap: Authored story/room scripts do not yet feed `sSET_MUSIC` commands into the semantic event boundary. I044's 17 active requests remain bounded observations at 30,000 frames rather than proofs of a complete global cycle; no selected request reaches the source halt path. Native PCM lacks an acoustic guest comparison.
- notes: Shipping sound never executes SameBoy or the guest sound engine. I043/I044 invoke the guest only as out-of-process oracles and reject register mutations plus incomplete matrices.

## reimpl

### reimpl-tile-collision — Tile collision: pixel->tile conversion and the half-tile walkability rule
- status: re-partial
- deps: metatile-collision, state-view
- evidence: READ, not fitted, and now checked against real play. getObjectPositionAndCollisionInfo (bank00:0678) gives D=(y>>3)-2, E=(x>>3)-1 — stated in the disassembly's own header comment. The four call sites add one directional adjustment each (.south 0719 inc D, .east 074e inc E, .west 0786 dec E, .north 07bd dec D) and checkObjectTileCollisions adds a final inc D (00:18c0) after ANDing the two horizontally adjacent metatile words (HLandDE 00:29b2). getRoomMetaTileAttributes (00:16af) clamps E to 0..19 and D to 0..15 — to the FAR edge when bit 7 is set, the near edge otherwise — then srl each to metatile coords. THE CHECK IS GATED ON 8-PIXEL ALIGNMENT: at each call site 'and A,$07' masks getObjectPositionAndCollisionInfo's return value (x ORed with y) and the call is 'call Z', so FFA tests terrain only when the object sits exactly on an 8px grid point. checkTileCollision (00:190f) dispatches on collision&7: 0 passes everything, 2=$100, 3=$400, 4=$200, 6/7 block; land (00:1983) and water (00:1957) are TWO-STAGE with a half-tile parity second stage (call_00_1a0b 00:1a0b). Since D,E are 8px units and a metatile is 16px, D&1/E&1 select the quadrant. VERIFIED BY DISCRIMINATION, not just agreement: replaying tests/fixtures/enemies.log with the OLD one-stage rule produces 26 disagreements and exit 1 — the player walking north through doorway cells (attr $0008, x=80) that the old rule called blocked — while the transcribed rule produces 0 and exit 0. Branch reach measured over the real ROM by tools/collision_classes.py: 8 of 8 reached across 1864 metatiles.
- where: src/world/collision.{h,cpp}, src/probe/collision_check.{h,cpp}, scripts/check-collision.sh, tools/collision_classes.py, tests/world_tests.cpp
- gap: EVERY BRANCH OF checkTileCollision IS TRANSCRIBED AND VERIFIED ON THE GAME'S OWN CALLS.

    tests/fixtures (maps $01 and $04, both encodings):
      266 player calls -- 266 agreed, 0 DISAGREED, 0 unanswerable
      DOOR PATH: 46 calls, 46 answered, 46 agreed, 0 declined
      of the 46: 27 horizontal ($19bc), 19 vertical ($19f1)
    200k autonomous session (dx.state, encoding-0):
      1163 player calls -- 1163 agreed, 0 DISAGREED, 0 unanswerable
      branches: 282 open, 425 half-tile, 456 door

  Inputs are the guest's own A/HL/D/E/C at $190f; the verdict is the Z flag the game branched on at
  $0720/$0755/$078d/$07c4. Both stages, both encodings, both door sub-branches and the $199c path.

  WHY THIS IS STILL re-partial RATHER THAN re-verified:
  (1) MOVEMENT MODES 0, 2, 4, 6 AND 7 ARE UNNAMED. Their masks are transcribed (0 passes everything,
      2=$100, 4=$200, 6 and 7 block) and mode 1 (land) and 5 (water) are understood, but nothing says
      what the others MEAN. Every verified call above is mode 1 — the other six modes have no
      real-play evidence at all, so "0 disagreements" is a statement about land movement.
  (2) THE WATER BRANCH ($1957) has no real-play calls either. It is transcribed and unit-tested, and
      that is all.
  (3) B, the door's own value, is not modelled: getDoorStatus computes it from wDoorStates and
      wRoomTileDataPointer and nothing in the collision branch reads it. Deliberate, recorded in
      C031's falsifier, and wrong the moment a caller that reads B turns up.
  (4) The rule is verified as a FUNCTION on registers the game supplies. It is NOT usable for a
      hypothetical move — issue #38 measured that and claim C030 explains why.
- notes: Door path READ but not implemented — see claim C027. The key that unlocked it: the C register threaded through checkTileCollision is the object's DIRECTION byte, set by the movement dispatcher at 00:06fc with the same bit layout as Entity::facing(), so every 'bit n,C' on the door path is asking which way the object is moving. On the five RLE maps ($00 $01 $07 $0e $0f) getDoorStatus returns immediately with B=0 and no door table is needed at all; only the eleven template maps reach checkMovingInPossibleDoorLocation. Attribute bit $08 is the door-passability bit, and 124 of the 128 metatiles carrying it have land field $00, the class that consults it. Both paths are exercised in real play: 17 of 26 observed door passes are on map $01 (RLE), 9 on map $04 (template). Replaces the fitting dead end of issue #29 — see that entry for why 96.9%% was the ceiling of a wrong model.

### reimpl-tick — Whole-tick migration boundary: decide and record where the port takes over
- status: authored
- deps: timing-surface, reimpl-tile-collision
- evidence: Claim C042 supplies the number the gap paragraph said was missing: MainLoop's catch-up loop runs a SECOND tick within one frame on 0.8-2.2% of ticks (24, 53 and 65 catch-up ticks per 3000 frames across ffa.state, dx.state and dx-cave.state; real on the base image too). Some frames run ZERO ticks. This is a direct challenge to this step's own 'the cycle problem dissolves by construction' claim: a native tick has no cycle budget and runs exactly once per frame, so it diverges from the ROM on 1-2% of ticks unless it models how long the tick would have taken on a DMG — a cycle model of the code it just replaced. Architecture judgement escalated 2026-08-12; decision NOT yet recorded, and per this step's own note no bank translation starts until it is.
- where: third_party/FFA-Disassembly/src/bank00.asm MainLoop 00:1fd5, mainLoopPreInput 00:217b, mainLoopPostInput 00:2190
- gap: DECIDED 2026-08-12 — see notes. Nothing is blocked on this any more; the terminus is written down and the routine-at-a-time line is closed.
- notes: THE BOUNDARY IS THE TICK, REDEFINED: the native unit is tick(state, input, budget), where 'budget' is the truncation decisions the rLY sites would have made, and the SCHEDULER — how many ticks run per presented frame — moves OUT of the tick and becomes explicit port policy. No cycle model of the replaced code is kept anywhere. During verification the budget is RECORDED from the oracle and injected; in shipping it is an AUTHORED policy. Record-and-inject where fidelity is needed, author where divergence is chosen (the same shape as FFA's record-and-replace presentation rule: never re-derive what the original computed, capture it).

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

## combat

### native-attack-collision — Native first-hit attack collision seam
- status: re-partial
- deps: metatile-collision
- evidence: src/game/native_combat.cpp and native_combat_tests.cpp reproduce the evidenced attack/target classes, strict 16-source-pixel broad phase, inclusive range, self-skip, object-ID order 7-19, and first-hit behavior; native_attack_tests.cpp additionally covers the newly-pressed A/B gate, active-attack/Moog suppression, attack state $02, and dispatcher completion; 30 focused checks pass. `FfaAttackFrameDecoder.decode_item_animation_set` now copies bank01 `$5ddd`'s public item/spell selection (including `$41`'s adjacent zero-byte read), every selected nonzero bank01 `$5e1d` frame header/directional attack program, and any control-bit-3 `+$10` follow-up frame into the private bundle. A retained program records each source `[control, sprite, y, x]` step and its zero-sprite terminator, so a future seven-slot executor has an exact bounded input instead of inferred stream length or ROM access. `FfaPlayerCombatInputs.resolve_magic_power` and `FfaMagicDamageResolver` reproduce bank02/00/03 spell-book selection, two-stage Wisdom AP, magic defense, source weapon-bonus vulnerability, full-Will doubling, charge, and injected RNG. The shipping Fire dispatcher carries those prepared inputs through its decoded mana/Will transaction; on collision it queues the spell damage before replacing `$1c` with `$2c` state 7, whose records anchor to the selected live NPC position. The focused runtime fixture proves both nonimmune queued damage with exactly one RNG advance and the immunity path with no RNG advance. `FfaFireHomingTargetSelector` now reproduces bank01 `$5626-$57eb`: source-facing half-plane priority, object IDs `$07-$13`, `$20/$90/$a0` candidate classes, inactive-direction rejection, wrapped 16-bit weighted distance, and later-ID score ties. `FfaFireHomingSteering` separately reproduces `$581e-$5902`: target-loss removal, halved-byte subtraction, target-direction transforms, high-nibble steering bits, the zero-pattern duplicated direction byte, and `$cf5e`'s unsigned pattern index. The shipping Godot path composes sword ordering with physical/elemental/random damage, deferred target application, the corrected target-to-interactor `npcTestShield` direction, and equipped-shield contact/projectile blocks before RNG (claim C125). Contact blocks then apply bank03's two timers, collision class, speed-scaled push, target direction, and player bit `$40`; instrument I035 matches all four directions and both boundary outcomes 8/8 against the byte-identical guest (claim C126).
- where: src/game/native_combat.{h,cpp}, src/game/native_attack.{h,cpp}, src/app/player_shield_contact_oracle_main.cpp, tools/check_player_shield_contact_oracle.py, godot/assets/ffa_attack_frame_decoder.gd, godot/game/object_collision_direction.gd, godot/game/combat_resolver.gd, godot/game/{spell_attack_dispatch,native_player_attack_runtime,native_player_effects}.gd, godot/game/fire_homing_target_selector.gd, godot/game/fire_homing_steering.gd, godot/game/fire_homing_pattern_motion.gd, godot/game/player_shield_block.gd, godot/game/player_shield_contact_reaction.gd, godot/game/weapon_damage_resolver.gd, godot/app/native_game_session.gd
- gap: State-2 player attacks now execute source-clamped projectile-tile preflight before authored movement. Offensive Fire, Ice, Lit, Nuke, and spell-book selections now spend their decoded resources, execute decoded follow-up frames, and queue shared magic damage; Fire additionally retains its state-4/5/6 homing and state-7 terminal path. Other item/spell effects, other attack-function states, and complete NPC behavior remain open. There is also no live guest-vs-native differential for these attack-object tile verdicts, offensive collisions, or naturally authored shield-bearing enemy.
- notes: The offensive dispatcher covers Fire, Ice, Lit, Nuke, and six offensive spell-book IDs through decoded resource/Will policy and shared magic damage. Ice reaches control $03/state 8; stationary full-Will sword reaches control $01/state 3. Instrument I045 compares normal entry and both continuations across 355 cases/4,367 ticks, real guest special-timer allocation/expiry, and 20 ordinary launch/empty/waiting/retirement lifecycle cases. Ordinary blocked launch restores normal input in its entry frame; continuing attack state schedules its dispatcher even with all slots empty (issue #142). State 3 loops its original eight-record stream and interprets only follow-up bit 3 after entry. `FfaStandingSwordSpecial` owns held-A release/480-tick expiry and completion SFX $22 independently of collision-retired slots. Issue #143 adds source-ordered placement collision events, per-NPC recovering class, delayed HP, and restored hit eligibility; instrument I046 checks 1,241 isolated recovery cases, while the complete guest multi-NPC scan sequence remains unverified. Complete special main-state movement/interruption, tile effects, state-7 collision, and rendered spell art remain open. Shared normal placement uses source sprite-selector direction and wrapped coordinates without the moving states' screen bounds. Keep the C++ collision seam pure; the shipping Godot session composes target state and damage owners. Bank01 attackObjectFunctionNormal dispatches low control $01 to state 3, $02 to Fire auto-target state 4, $03 to state 8, and $05 to flying-sword behavior; control bit 3 starts frame type +$10. `FfaFireHomingTargetSelector` owns only `$5626-$57eb` source-target selection so it cannot be mistaken for generic hit testing: `$01/$02/$04/default` choose X>=/X</Y</Y>= scans respectively, scan order is `$07` through `$13`, a later equal score replaces the prior result, and each scan uses wrapped `(primary >> 1)^2 + secondary^2`. `FfaFireHomingSteering` owns `$581e-$5902`: it converts target/attack half-byte deltas through the source-direction transforms and returns the state-6 control byte plus its pattern index. `FfaFireHomingPatternMotion` owns `$5903-$59c9`: it transforms a decoded E/D table step and returns its terminator back-edge without replacing the source path with a procedural curve. The seven-slot Godot owner retains normal/bit-3 and state-2 gridless motion: jr_01_55a9 takes bit-2 controls such as full-Will holding sword $65, initializes sprite-byte speed and player direction, promotes ordinary collision flags to $4a while preserving $40/$5x, and attackObjectFunction02 advances at half header speed with the record offset. Source screen termination uses raw X >= $a1 and Y > wVideoWY + 8 before mutation. The raw anchor stays separate from authored position. FfaMap00TileCollision owns source-clamped map-$00 object/projectile modes for NPC placement and attacks. FfaAttackObjectTileCollision applies moveGridlessObjects $08 candidate offset and pixel-to-tile transform, rejects a source collision before mutation, then maps the clamped metatile in the anchor room to the authored floor query as final physical occupancy. The full-Will outbound/return lifecycle remains dispatched through this executor; slot position is its absolute source snapshot, not a recomputed player offset.

### godot-npc-alternate-action — Godot collision-gated `$c4-$df` NPC action family
- status: re-partial
- deps: disasm-gate
- evidence: The byte-identical disassembly maps public actions $c4-$df through bank03 wrappers $a4-$bf, $5499, and $5535 into bank01 $7647. All 28 pointer slots $78b7-$78ed, signed X/Y records $7fac-$7ffd, four direction transforms, phase-zero gate/move, phase-one $80 completion, collision-low-nibble clear, source-byte restoration, and room-local-to-authored occupancy translation are independently asserted by Godot self-tests. The mutation-sensitive live oracle additionally compares 224/224 forced action/direction/verdict cases and 1,120/1,120 behavior ticks exactly, including runtime +6 and collision-call multiplicity.
- where: godot/game/npc_collision_adapter.gd, godot/game/native_npc_actor.gd
- gap: The routine fixture forces the collision verdict and isolated records, so natural ROM-metatile-to-authored-floor projection, object-to-object collision, organic selection/spawn, and whole-session timing remain unverified.
- notes: The continuation gap came from using public $c4-$df directly as $7647 pointer indexes; wrappers pass $a4-$bf. The same audit corrected profile-pair axis order and the actor now models temporary collision-low-nibble clear plus terminal restoration.

### godot-npc-cadenced-motion — Godot $90-$9f cadenced NPC motion
- status: re-partial
- deps: disasm-gate
- evidence: The byte-identical bank03 $52a4/$52f8 family uses the exact 68-byte delay stream, runtime +7 counter, recursive zero-delay entry, behavior delays 1/4, phase-zero $5499 preflight over explicit room-local source bytes, public-minus-$20 profile arguments, and modulo-256 $80 toggles of both object coordinate bytes. Exhaustive focused tests pass; the real-ROM default Jellyfish placement selects row $12/action $90 and advances through an allowed authored-room phase-zero tick. The mutation-sensitive live oracle compares 128/128 forced action/direction/verdict cases and 18,464/18,464 behavior ticks exactly, including runtime +6, delay, counter, position, and toggle state.
- where: godot/game/npc_cadenced_motion.gd, godot/game/native_npc_actor.gd, godot/game/npc_high_motion_self_test.gd
- gap: The routine fixture forces the collision verdict and isolated records, so natural collision, object-to-object effects, organic selection/spawn, and whole-session timing remain unverified.
- notes: The underlying $70-$7f wrapper arguments alias the existing $50-$5f profile streams; npc_object_jump.gd remains the single profile authority.

### godot-npc-melee-motion — Godot $b0-$bf melee NPC motion
- status: re-partial
- deps: disasm-gate
- evidence: The byte-identical bank03 $53b7 family uses the exact 35-byte phase table, runtime +3 one-tick pending pose selector, six NPC_DATA pose bytes, phase-zero $5499 preflight over explicit room-local source bytes, public-minus-$20 profile arguments, and modulo-256 coordinate toggles at returned phases 9 and 27. Exhaustive focused tests pass; the real-ROM default Swampman selects row $16/action $b0 and advances through an allowed authored-room phase-zero tick. The mutation-sensitive live oracle compares 128/128 forced action/direction/verdict cases and 17,408/17,408 behavior ticks exactly, including runtime +6, pending pose, position, and toggle state.
- where: godot/game/npc_melee_motion.gd, godot/game/native_npc_actor.gd, godot/app/native_npc_roster.gd, godot/game/npc_high_motion_self_test.gd
- gap: The routine fixture does not observe applied billboard pose and forces the collision verdict/isolated records, so natural collision, object-to-object effects, organic selection/spawn, and whole-session timing remain unverified.
- notes: The underlying $90-$9f wrapper arguments alias the existing $50-$5f profile streams; pose selection is consumed on the next ready tick before the action advances.

## state

### godot-new-game-state — Godot canonical FFA new-game player state
- status: re-verified
- deps: disasm-gate
- evidence: Claim C115: after the byte-identical gate, the SameBoy routine oracle reproduces the zero-status boot precondition, poisons both cleared WRAM ranges, invokes bank02:$6e25, and compares 84/84 bounded inventory/equipped bytes plus every represented scalar exactly against godot/game/new_game_state.gd. A changed Wisdom byte is rejected.
- where: godot/game/new_game_state.gd, src/app/new_game_state_oracle_main.cpp, tools/check_new_game_state_oracle.py
- gap: This verified step ends at deterministic player-state initialization. FFA title RNG seeding is timing/save-register dependent and the native zero-pair is explicit authored policy; authored-world spatial spawn and startup New Game/load UI are separate owners outside this routine-level RE step.
- notes: The raw six-byte equipped region contains two padding bytes that calulateAPDP overwrites with duplicate total AP/DP. Starting gear is equipped directly while all carried inventory arrays remain empty.

### godot-save-load-contract — Godot durable save and transient room reconstruction boundary
- status: re-verified
- deps: disasm-gate, godot-new-game-state
- evidence: Claims C116/C123 map every bank02 `$7266-$7288` write and the derived combat reconstruction: 49 + 50 + 16 durable WRAM bytes, the eight-byte map/room/player/form/music/metatile resume record, and one `$c6` terminator. The byte-identical load path reads those packed bytes, then `$7322-$7405` and `$7a7f-$7aec` derive state and synthesize the room/follower script including `sSET_MUSIC`. RNG `$c0b0-$c0b1`, NPC runtime `$c4e0-$c59f`, projectiles `$c5c0-$c5df`, Will charge `$d858`, and its subpoint `$d880` are outside the save denominator. Production Godot tests mutate the live actor, music, and projectiles, load schema v5, and prove music restoration, fresh actor identity/authored position, empty projectiles, derived combat projections, charge 1, retained subpoint, and exactly twelve current-RNG rolls for six actors.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, godot/game/native_save_store.gd, godot/game/native_save_controller.gd, godot/app/native_game_session.gd, godot/app/native_npc_roster.gd
- gap: The native envelope adapts FFA's map/room/tile resume record to one authored continuous-world position and facing; room streaming and authored story scripts are not yet present, so their future reconstruction inputs remain outside this verified slice.
- notes: NPC runtime and derived combat persistence were the wrong targets. FFA persists durable progression/player fields including `wMusic`, recalculates equipment projections, and recreates room-local actors. Schema v5 preserves persistent/temporary native music requests and excludes cached player defense, RNG, Will gauge, and transient main-state byte; rollback has its own non-reconstructing restore seam so a refused load cannot respawn the room.

## gameplay

### godot-level-up — Godot FFA progression threshold and level-up flow
- status: re-verified
- deps: disasm-gate, godot-new-game-state
- evidence: Claims C117/C133 and instrument I037 plus byte-identical bank02:$48a9-$504e,$531c-$5398,$5880-$5b8b,$6720-$6737,$7693-$7734: supplied-ROM tables and control flow ground 101 thresholds, four growth rows, level/stat caps, confirmation, HP/MP formulas, full recovery, dialog $21 setup/content/hold/restore, the ordered $12/$13/$14/$1a/$15 status chain, $17/$18 replacement, $19 confirmation, the pre-confirmation four-item $12 preview refresh, and post-commit status redraw. The bounded live SameBoy and shipping-Godot Power route matches all 160 ordered presentation/state events and rejects a removed preview-refresh event. The production audio path streams fanfare `$1c` and restores the seeded preceding request `$07` at the same lifecycle boundary as the guest.
- where: godot/assets/ffa_progression_decoder.gd, godot/game/{ffa_window_content_transition,level_up_state,level_up_window_sequence}.gd, godot/app/{native_level_up_overlay,native_game_session}.gd, src/app/level_up_lifecycle_oracle_main.cpp, godot/game/level_up_lifecycle_oracle_runner.gd, tools/check_level_up_lifecycle_oracle.py
- gap:
- notes: The modal now preserves source ordering: recovery and the first status display precede `increaseLevel`; growth choices follow it; excess XP can start the next modal only after post-growth status dismissal.

### godot-npc-death-rewards — Godot FFA NPC death reward transaction
- status: re-verified
- deps: disasm-gate, godot-level-up
- evidence: Claims C118/C122 and instrument I038: byte-identical `processNpcDeath` grounds collision-class eligibility, stat-row XP/gold fields, two independent 0–12.5% bonus rolls, saturated writes, the 1-in-8 chest roll, and the suffix's three-type first-match/default-zero conversion rule. The four-case live SameBoy/production-Godot comparison is exact across normal and saturated rewards, miss, matching-slot and default-slot chest selection, five ordered RNG results, freed object/runtime-slot reuse, chest collision/HP initialization, script slot, nearest tile, and final RNG state. Focused arithmetic/mutation tests, nine conversion checks, the production Rabite path, and the full interactive dynamic-chest regression cover isolated mechanisms and one-shot dispatch through visible acknowledgement and empty-chest replacement.
- where: third_party/FFA-Disassembly/src/bank03_npc.asm, godot/game/{npc_death_rewards,death_chest_conversion,npc_death_reward_oracle_runner}.gd, godot/app/native_npc_roster.gd, src/app/npc_death_reward_oracle_main.cpp, tools/check_npc_death_reward_oracle.py
- gap:
- notes: Eligibility reads the actor's live collision flags, not its immutable definition byte. Ineligible deaths consume no reward RNG; eligible deaths consume XP, gold, and chest bytes in source order.

### godot-crystal-item — Godot FFA Crystal item Will-fill effect
- status: re-verified
- deps: disasm-gate, godot-new-game-state
- evidence: Claim C119 and instrument I039: byte-identical bank02 item-list dispatch and bank00 setWillBarMax ground Crystal ID $32, the exact $40 charge write, and the untouched Will subpoint. The live supplied-ROM SameBoy/shipping-Godot comparison is exact for empty, partial, and already-full charge with subpoints 0, 23, and 255, plus an adjacent non-Crystal control that takes no effect. Focused owner/controller checks and the production real-ROM session exercise native consumption and fixed-tick input dispatch. The native HUD renders bank02:`$65fa-$6655`'s exact 20-tile empty template and `$f9` full/`$fb-$fd` partial substitutions from the supplied ROM at point-filtered target size.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, godot/game/{item_effects,native_player_effects,will_charge,consumable_item_oracle_runner}.gd, src/app/consumable_item_oracle_main.cpp, tools/check_consumable_item_oracle.py
- gap:
- notes: The production fixed tick accumulates the ordinary Will subpoint before dispatching the edge-triggered item use; setWillBarMax itself changes only the charge byte. I039 intentionally compares the effect boundary rather than claiming parity for caller-owned guest inventory consumption or individual HUD tile-write scheduling.

### godot-stat-buff-items — Godot FFA timed stat-buff item family
- status: re-verified
- deps: disasm-gate, godot-crystal-item
- evidence: Claim C120 and instrument I040: byte-identical item tables and timer control flow ground IDs $34-$37, four nibble-mapped bonuses, the $63 cap, one-active backup, $258 + 10*Will-charge duration, save-time base-stat projection, expiry restoration, and pre-level-up clearing. The eight-case generalized live oracle retains Crystal's positive/negative matrix and matches all four buff records across decoded stat results, cap, durations, replacement refusal, the 123-byte guest save write, and clear/restore. Mutation-sensitive owner/controller/level/session tests cover natural expiry, AP refresh, transient load reset, and non-durable rollback state.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, godot/game/{player_stat_buff,item_effects,native_player_effects,level_up_state,consumable_item_oracle_runner}.gd, godot/app/native_game_session.gd, src/app/consumable_item_oracle_main.cpp, tools/check_consumable_item_oracle.py
- gap:
- notes: A second buff item is consumed by the source useItemOrSpell path before the active-timer effect gate rejects replacement; the native controller preserves that ordering.

### godot-npc-status-effects — Godot FFA Mute/Sleep item and spell family
- status: re-verified
- deps: disasm-gate, godot-stat-buff-items
- evidence: Claim C121 and instrument I041: byte-identical item lists, timer setup, immunity scan, and behavior gate ground spell IDs $03/$04, item IDs $13/$14, independent offset-$b + 16*Will timers, per-target bits, and exact action suppression. The four-case supplied-ROM differential executes every spell/item route and matches decoded records, mana/Will changes, four-vulnerable/four-immune writes across all eight slots, timer replacement, five selected-action classes, and retained-bit expiry exactly against the shipping Godot owners. Focused owner/controller/actor checks and the production real-ROM session cover authored targets, pause/expiry, and successful-load reset.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank03_npc.asm, godot/game/{npc_status_effects,native_player_effects,native_npc_actor,npc_status_effect_oracle_runner}.gd, src/app/npc_status_effect_oracle_main.cpp, tools/check_npc_status_effect_oracle.py
- gap:
- notes: Timer expiry disables the global behavior gate without clearing each runtime status byte; recasting replaces only the selected family's timer and marks the currently vulnerable slots. I041 installs controlled runtime/object records backed by real vulnerable and immune ROM stat rows; it does not claim organic spawn selection or whole-frame scheduling.

### godot-player-moogle-defense — Godot FFA player-status consequences
- status: re-verified
- deps: disasm-gate, godot-new-game-state, godot-save-load-contract
- evidence: Claims C127/C128/C129/C130/C133, I042, and issues #135/#136: byte-identical bank02 `$77af-$78ae`, `$78b5-$78c5`, `$79ba-$79d1`, and `$4f79-$4f8f` ground the status window's five-call open, one-bit-per-frame Moogle-to-Poison scan, fresh-input dismissal, five-call top-down close, deferred status/timer application, SFX `$06`, Moogle/ordinary music `$12/$1e`, Moogle save/zero/restore, and active equipment recompute; bank01 `$4a29-$4a38` skips normal A/B actions but continues into d-pad movement; `$48be-$4978` selects eight Moogle poses with `$c0`. The apparent Stone C-bit clear is dead before final animation selection. The 29-case supplied-ROM differential matches the complete DP transaction, four input routes, and all 24 normal/Moogle/Stone direction-phase poses against the shipping owners. Focused status/input/cache/presentation/audio tests and the real-ROM production session cover modal timing, infliction, equipment replacement, snapshot reconstruction, texture swaps, item clearing, natural 480-tick expiry, `$06` SFX, `$12/$1e` streaming, finite/endless-SFX channel suppression, and final-lower-status music restoration.
- where: third_party/FFA-Disassembly/src/bank01_player.asm, third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank08.asm, godot/assets/ffa_player_decoder.gd, godot/app/player_billboard.gd, godot/app/native_status_infliction_controller.gd, godot/app/native_status_infliction_overlay.gd, godot/game/player_status.gd, godot/game/player_status_runtime.gd, godot/game/player_status_infliction.gd, godot/game/attack_state.gd, godot/app/native_game_session.gd, godot/game/player_status_infliction_self_test.gd, godot/game/status_infliction_session_self_test.gd, godot/game/player_status_presentation_self_test.gd
- gap:
- notes: The base DP is always re-derived from current stats/equipment; it is not a second persisted authority. The runtime merely exposes zero while Moogle is active, matching the source's recompute-then-zero order. Neither Moogle nor Stone disables movement. Moogle skips A/B before the d-pad branch; Stone's C-bit clear has no surviving effect on movement or animation.
