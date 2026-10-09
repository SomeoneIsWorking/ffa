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
➖ skip-by-design · ⏸ blocked (computed · computed by the tool, never written by hand).

`✍ authored` is a real status in this document and means "a judgement, not reverse-engineered" — it is
used by `metatile-placement`, `reimpl-tick` and `native-reference-colour`, where the value came from
hand-authoring rather than from the binary. The shared `re_frontier.py check` does not yet accept it in
its `VALID_STATUS` vocabulary, so those three entries are reported as `invalid status 'authored'`. That is
a vocabulary gap in the shared harness, not a defect in those records, and the checker is not wired into
this repository's `scripts/verify.py`. Recorded here so the divergence is not mistaken for three broken
entries; the fix belongs in the shared tool.

<!-- Machine-edited by tools/re_frontier.py add/set. Format: `## <area>` sections;
     each entry is `### <id> — <title>` followed by `- <field>: <value>` lines. -->

<!-- Machine-edited by tools/re_frontier.py add/set. Format: `## <area>` sections;
     each entry is `### <id> — <title>` followed by `- <field>: <value>` lines. -->

## ## foundation

### rom-provision — Identify and provision the base ROM + DX patch
- status: re-verified
- deps:
- evidence: SHA-1 verified against known images; DX patch applied in C++ reproduces sha1 1ef57a4e566ad2339ed0a66389f838752df9c071 (1451 records/42594 bytes), confirmed live by --dx on the player's own files. The shipping product uses the same exact base-image identity, accepts a direct path or a bounded ZIP containing exactly one matching image, transactionally stores the imported bytes in private user storage, and persists the selection; `love/app/rom_setup_selftest.lua` and `love/assets/rom_archive_selftest.lua` reject invalid replacement and ambiguous exact matches. NOTE: this field cited f47e6ca7 and an 'independent' Python cross-check until 2026-08-11; issue #22 had already retracted both — the $ff-padding bug made 768 KiB of the expanded image wrong, and the cross-check was CIRCULAR because the expected value came from the same faulty applier. src/core/rom_source.h has been right the whole time
- where: src/core/rom_source.cpp, love/ffa_rom_source.gd, love/ffa_rom_setup_self_test.gd, love/native_game_shell.gd, love/assets/rom_archive.lua, love/assets/rom_source.lua, love/app/rom_setup.lua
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
- status: re-verified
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

  **THE SENTINEL IS BLOCK \$ea, NOT \$1f — settled 2026-10-04 by decompiling the patch's own bytes.**
  DX lives in patch banks \$10-\$13, which the base-ROM disassembly does not cover, so it was read with
  an auditable SM83 decoder. Two facts settle it. First, `\$c00c` is **not a flag**: `memory.asm` puts
  `wOAMBuffer` at \$c000 as `ds 1` + `._01: ds 7` + `._08: ds 8` + `._10: ds 144` = \$c000-\$c09f, four
  bytes per sprite, so `\$c00c` is OAM shadow entry 3's `Y+16` byte and the `ld a,\$1f` at \$405e is
  gated on live sprite state, never ROM-derivable. Second, bank \$10:\$7f25's `ld a,\$ea` **overwrites
  A**, so both `jr \$7f25` sites — and \$7f00 is the entry a scene load uses with `LCDC=\$e7` — program
  block **\$ea (234)**. Measured with the block read straight from bank \$10: **32 of 32 BG colours
  exact** for block \$ea on rooms \$09 (4,2), \$0b (2,2), \$0c (0,3), \$07 (1,1); block \$1f scores 4 of
  32 and block 0 scores 1 of 32. Coverage is now **1094 of 1100 rooms (99.5%)** answered from the real
  tables, with **0 rooms answered from the wrong block** (was 109) and 6 still logged as a guess.

  **What is genuinely NOT derivable, and it is a real limit rather than a to-do:** a table entry of
  \$7f routes through bank \$11:\$7f00, which indexes a table at \$7f80 by **live [\$d7d4]** plus a
  per-map base. Six rooms in the world take that path (maps \$02/\$03/\$04, two each) and no amount of
  static analysis can colour them — they get the \$7f table's dominant entry \$5e and are logged as a
  GUESS. The 0-sentinel question is closed (block \$ea, above); the 6 \$7f rooms remain uncoloured by
  any static means. Recorded branches that are **not** the derivation, so they are not re-derived wrongly:
  \$7f90 (`A = (BGP ? \$f0-\$f3 : ...) - 10 : - 6`, needs live state, reachable only at `LCDC
  \$10-\$3f`) and \$7f60 (keyed on `wVideoBGP`, the darkness system, not room identity). **Map \$0f (3,0) is settled** (issue #54,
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

### world-graph — World graph: every room load, its trigger, and map-00 regions
- status: re-partial
- deps: map-extract, template-maps, metatile-collision
- evidence: All 427 load ops (401 $F4, 26 $F3) traced from their triggers (touch, entry, exit, all-defeated, door byte, NPC/boss/chest) to 571 final loads plus 23 transient cutscene loads; map-00 free components derived from checkTileCollision 00:190f; the (7,3) region equals AoM's 16-room mountain
- where: docs/world-graph.md
- gap: Per-cell walk model brackets half-tiles and door-dependent $00 cells (strict vs permissive); Chocobot water mounting not modelled; 15 load scripts have no static referrer; no runtime replay of the crossings
- notes: Derived by unmaintained scratch/world-graph scripts

### aom-archive-inventory — AoM archive location, map ids and FFA correspondence
- status: re-partial
- deps: world-graph
- evidence: sk1.mpk in the Android 1.1.4 APK; M0000-M0031 minus M0009 imported; tools/aom_correspondence.py proves 386 of 974 used FFA rooms against AoM windows by door boxes, round trips and touch triggers, 213 likely by continuation and shape
- where: docs/aom-correspondence.md
- gap: 375 FFA rooms without evidence (map $01's forest, maps $04-$07 and $0F are mostly reached by entry/NPC scripts); several AoM map names are inferred
- notes:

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

### location-returns — Generic interiors: $C5 location index and door-byte return tables
- status: re-partial
- deps: world-graph, template-maps
- evidence: $C5 scriptOpCodeSetLocationFlags 00:3b66 sets 0E low 6 bits; door bytes are script indices run via 00:07e0 -> getDoorStatus 00:23b9 -> runScriptAndStopKnockback 01:51bb; bytes 4/8/12 run return tables script_0004/0008/000c; 51 returns resolved
- where: docs/world-graph.md
- gap: Static derivation only; no runtime trace of a return
- notes:

### story-progression — Story order that opens the map-00 (3,8) and (7,3) regions
- status: re-partial
- deps: world-graph, location-returns
- evidence: Fixpoint over loads, flags, gifts and vendor stock (vendorInventories 02:64ea): Mattock (Topple) -> east region; Battle Axe sold by script_0549 in 02(0,0) loc 1 -> map 01 tower -> Dark Lord 01(1,4) sets 05.4 -> script_0539 to 0F(4,6) -> 0F(3,7) script_02a1 reaches (7,3); Bowow script_053e sets Chocobot 04.1 for the water to (3,8)
- where: docs/world-graph.md
- gap: Negated flags optimistic, gold not modelled, water mode treated as flag 04.1; no-water (3,8) route only in the permissive model
- notes:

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
- evidence: The SDL3 GPU renderer reconstructs shipping FFA BG art and native actor/OBJ presentation through verified boundaries. `CliffEmbeddingLibrary` decodes all 256 map-$00 rooms before streaming, labels 15 horizontal components, derives 22 acyclic upper/lower relations, rejects orphan plateaus, and assigns ordinal levels 0..4. Pictured facade depth is not height. The authored plateau table covers all 14 elevated components by FFA map-space anchor, spans heights 2..9, and is rejected if it changes the FFA order. Its calibration is re-checkable: `tools/measure_plateau_heights.py` re-measures all 14 against the private M0000 cache and re-verified 2026-10-04 that every one still matches the coordinate-locked AoM median (delta 0 on all 14, over 415,608 quarter-cell samples), while `tools/check_plateau_heights.py` checks the cache-free invariants in the gate. Both replaced measurement tools that commit aa75665 had deleted, leaving the heights momentarily unverifiable. Complete source cliff runs interpolate once between those metric endpoints; `world_z = source_z + height` turns them into steep faces and flat shifted caps, while 319 globally owned edge closures make the projected mesh continuous across rooms. `RoomMesh::project_guest` and static props use the same transform. The exact correspondence atlas maps 256/256 FFA rooms to `M0000_xx_yy`; room-owned collision samples cover 13/15 components, visual fallback resolves 15/15, and all 14 authored heights match the mapped medians. Real DX/Vulkan rooms (7,4), (7,5), and (3,3) streamed 25/25 chunks with no clear profile gaps; the corrected 3x3 comparison includes `M0000_07_04` through `_07_06`, 9/9 named cells, and 5,954 triangles. The cache decode and floor sampling are one module, `tools/aom_world_cache.py`, shared with `tools/aom_room_reference.py`, which samples M0000 floors per FFA cell at the 1/16 lattice in the source and world frames, drafts `level-row` grids and compares authored LÖVE rooms: on 2026-10-08 the 48 hand-authored rooms had 2016 of 3758 judged world-frame cells over the 0.5-cell tolerance, and only (7,5) and (7,6) none (issue 0161).
- where: src/app/scene_assets.cpp, src/world/outdoor_terrain.cpp, src/world/cliff_height_calibration.cpp, src/world/cliff_embedding.cpp, src/world/room_scenes.cpp, src/world/room_patterns.cpp, src/world/terrain_support_geometry.cpp, src/world/diorama_mesh.cpp, src/app/connected_world.cpp, data/diorama/terrain/00.plateau-heights, tools/map_world_correspondence.py, tools/measure_plateau_heights.py, tools/aom_world_cache.py, tools/aom_room_reference.py, tools/compare_runtime_aom.py, docs/terrain-generation.md, tests/room_patterns_tests.cpp, tests/world_tests.cpp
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
- status: re-verified
- deps: sm83-core
- evidence: Claims C131 and C132 record the guest facts. love/assets/apu_program.lua ports bank0F_soundengine.asm's soundEffectPlay (0f:493c), its carry-based dispatch (0f:499c) and the $ef two-address loop; love/assets/music_program.lua plus love/game/music_state.lua and love/game/music_player.lua port musicInitChannels, musicPlayStep and all 33 opcode handlers, dispatched by handler ADDRESS because musicCallOpCode 0f:435b jumps through the table. Re-verified 2026-10-04: sound effects 37/37 requests, 178/178 register events and 36/36 channel-1 restore frames exact; music 30/30 requests and 1042955/1042955 ordered register writes exact with lifecycle 5 finished / 8 looped / 17 active at the 30000-frame bound, both 89.8 MB traces byte-identical apart from the producer string. love/game/dmg_synth.lua synthesises the wave channel (NR32 level shift via SameBoy apu.c:1960, 32-nibble advance at apu.c:990-993, sixteen-byte wave RAM). love/game/channel1_restore.lua owns soundEffectRestoreChannel1 (seven register writes, five WRAM bytes $c124/$c128/$c1c9/$c1ca/$c12a, plus a literal rNR10=$00), fired on the frame that consumes the channel-1 terminator, one past the last register-write frame.
- where: third_party/FFA-Disassembly/src/bank0F_soundengine.asm, src/app/sfx_register_oracle_main.cpp, src/app/music_register_oracle_main.cpp, love/assets/apu_program.lua, love/assets/music_program.lua, love/game/music_state.lua, love/game/music_player.lua, love/game/music_voice.lua, love/game/channel1_restore.lua, love/game/dmg_synth.lua, love/game/audio.lua, love/game/audio_session.lua, love/game/audio_sink.lua, love/oracle/sfx_registers.lua, love/oracle/music_registers.lua, tools/check_sfx_register_oracle.py, tools/check_music_register_oracle.py
- gap: soundEffectMuteChannel4 (0f:4170, the channel-4 terminator: NR42=0, NR43=0, NR44=$80) is still unported. With no music voice the guest reads the same WRAM and writes its reset value where this product keeps the sound effect's registers, a documented divergence rather than an invented value. The DMG has one channel 1 but the product renders it from two DmgSynth instances, so the single physical write is applied to both. Loop detection is the guest producer's repeated-state heuristic rather than a recovered source rule. The DMG length counters are modelled but no sound effect enables one, and sub-cycle APU timing is not modelled.
- notes: Shipping sound must never execute SameBoy or the guest sound engine; the register oracles invoke the guest only out of process and reject register mutations plus incomplete matrices.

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
- evidence: `src/game/native_combat.cpp` and `native_combat_tests.cpp` reproduce the evidenced attack/target classes, strict 16-source-pixel broad phase, inclusive range, self-skip, object-ID order 7-19, and first-hit behavior; `native_attack_tests.cpp` additionally covers the newly-pressed A/B gate, active-attack/Moog suppression, attack state $02, and dispatcher completion; 30 focused checks pass. `love/assets/attack.lua` copies bank01 `$5ddd`'s public item/spell selection (including `$41`'s adjacent zero-byte read), every selected nonzero bank01 `$5e1d` frame header/directional attack program, and any control-bit-3 `+$10` follow-up frame, so a future multi-state executor has an exact bounded input. `love/game/player_combat.lua`'s magic path and `love/game/magic_damage.lua` reproduce bank02/00/03 spell-book selection, two-stage Wisdom AP, magic defense, source weapon-bonus vulnerability, full-Will doubling, charge, and injected RNG. `love/game/combat.lua` composes sword ordering with physical/elemental/random damage, deferred target application, the corrected target-to-interactor `npcTestShield` direction (claim C125), and equipped-shield contact/projectile blocks before RNG. `love/game/damage_reaction.lua` models the hit reaction through the published owner chain, and the guest half of its differential is retained (issue 0146).
- where: src/game/native_combat.{h,cpp}, src/game/native_attack.{h,cpp}, love/assets/attack.lua, love/game/combat.lua, love/game/weapon_damage.lua, love/game/collision_direction.lua, love/game/player_shield_block.lua, love/game/damage_reaction.lua, love/game/target.lua, love/game/attack_runtime.lua, love/game/magic_damage.lua
- gap: State-2 player attacks execute source-clamped projectile-tile preflight before authored movement, and the offensive Fire/Ice/Lit/Nuke/spell-book paths spend decoded resources and queue shared magic damage. What is NOT modelled is the attack-object function state machine: no owner for steerable state 8, the state-3 wrap loop, the seven-slot dispatcher table or the 480-tick special timer, and the placement seam fires twice per tick where the guest calls it once per record application (issue 0153). There is also no live guest differential for the attack-object tile verdicts, offensive collisions, or a naturally authored shield-bearing enemy.
- notes: The banking boundary is the attack-object function state, not the record stream: the retired host's own re-verification only ever covered the normal path, and its 355-case corpus is dominated by states the LÖVE owner does not hold. Keep the C++ collision seam pure; the LÖVE session composes target state and damage owners. Ordinary blocked launch must restore normal input in its entry frame, and a continuing attack state must schedule its dispatcher even with all slots empty (issue 142).

### love-npc-alternate-action — LÖVE collision-gated `$c4-$df` NPC action family
- status: re-verified
- deps: disasm-gate
- evidence: Re-verified 2026-10-04 with a full family census rather than a spot check: bank03 npcActionJumptable at \c55-\e54 is 256 entries with 201 distinct targets, decomposed into 24 named families over \/usr/bin/zsh-\ plus undefined_dispatch_row for \-\. The behaviour boundary is NOT in the behaviour path: npcBehaviorTable \e is 30 rows x 32 = 960 action bytes over 85 distinct actions and every one of the 960 dispatches successfully; the boundary is \ npcDeathAction \e7c, \ call_03_4ef0 and \-\, none of which the table can select. 191 NPC_DATA types exist and 20 reach a high family. tools/check_npc_action_oracle.py exits 0 at 528/528 cases and 37760/37760 ticks with its denominator unchanged and 11 family mutations rejected. Refusal is by family and address, never a silent no-op.
- where: love/game/npc_collision_adapter.lua, love/game/npc_action.lua, love/game/npc_actor.lua
- gap: The action boundary is \ (npcDeathAction \e7c, reached from damageNpc's killed path and owned by the death/lifecycle modules), \ (call_03_4ef0) and \-\ (undefined table rows \e15-\e54). \ef0 is one processPhysicsForObject tick per behaviour tick with a C-1 phase, and npcSpawnProjectileAction \eec falls into it, so \ (45 behaviour-table references) is also wrong today: it completes immediately and never steps. Not ported because the guest producer cannot force \ and the movement is the full per-direction collision path \-\ab that npc_motion.lua models only for the other step path \fb; B is NPC_DATA+\/usr/bin/zshe on the \->\ entry but NPC_DATA[\/usr/bin/zsha + checkStepAnimation] on a fresh selection, while LÖVE carries one constant object_speed. OPEN QUESTION: does processPhysicsForObject need a second model in npc_motion.lua, or should object_speed become the per-tick NPC_DATA[\/usr/bin/zsha + step] byte? The same gap affects \-\/usr/bin/zshd turns, \-\ processDelay and \b, all of which move the guest and do not move here. Also: the organic action corpus is forced-action-only (reserved producer), so no organic selector/spawn case, no whole-session timing and no case for \/\.
- notes: The continuation gap came from using public $c4-$df directly as $7647 pointer indexes; wrappers pass $a4-$bf. The same audit corrected profile-pair axis order, and the actor models temporary collision-low-nibble clear plus terminal restoration.

### love-npc-cadenced-motion — LÖVE `$90-$9f` cadenced NPC motion
- status: re-verified
- deps: disasm-gate
- evidence: The delay index is base(phase)+(counter&1) with the base from dec C/sla C saturating at $42, added to the window base at $5345, so the read stream is the 68 bytes at bank03 data_03_52b4 and the parity is the PRE-increment counter's bit 0 while $5325 gates the speed reset on the POST-increment value. The phase carries forward through call_03_5369, and a terminal step's three-pass dispatch reads index 67. Re-verified 2026-10-04 inside the 528/528-case, 37760/37760-tick NPC action differential.
- where: love/game/npc_cadenced_motion.lua, love/game/npc_action.lua, love/game/npc_actor.lua
- gap: $5356 ld A,C returns the ADVANCED phase while the pop BC immediately before restores the ENTRY C; those two statements do not reconcile from the listing, so the returned phase is behaviour-derived from the guest trace rather than read off the bytes.
- notes: re-frontier's earlier 'exact 68-byte delay stream' wording was falsified: the table was right but the index arithmetic was not, and reading the phase at each level instead of carrying it forward ran extra phases and lost 7310 ticks.

### love-npc-melee-motion — LÖVE `$b0-$bf` melee NPC motion
- status: re-verified
- deps: disasm-gate
- evidence: The byte-identical bank03 $53b7 family uses the exact 35-byte phase table, runtime +3 one-tick pending pose selector, six NPC_DATA pose bytes, phase-zero $5499 preflight, public-minus-$20 profile arguments and modulo-256 coordinate toggles at returned phases 9 and 27. Re-verified 2026-10-04 inside tools/check_npc_action_oracle.py at 528/528 cases and 37760/37760 ticks.
- where: love/game/npc_melee_motion.lua, love/game/npc_action.lua, love/game/npc_actor.lua
- gap: No live differential of its own; it is covered by the 528/528-case NPC action differential. The applied billboard pose is still not observed by any differential.
- notes: Pose selection is consumed on the next ready tick before the action advances.

### love-attack-object-state — LÖVE attack-object function states and special timer
- status: re-verified
- deps: native-attack-collision, metatile-collision
- evidence: The retained guest producer src/app/player_attack_oracle_main.cpp writes 355 cases / 4,367 tick records plus 20 lifecycle rows and 3 special-timer samples. love/game/active_attack.lua owns function states 1/3/8 with one collision query per record application, the bank01 $5383 facing-code direction write and the $5316 A=0/DE=0 steer default; love/game/attack_runtime.lua owns the seven-slot table, the $52b3 dispatcher pass, the launch frame and the 480-tick timer. Re-verified 2026-10-04: 355/355 cases, 4367/4367 ticks, 20/20 lifecycle rows and 3/3 timer samples exact, with 35 injected mutations rejected.
- where: src/app/player_attack_oracle_main.cpp, love/game/active_attack.lua, love/game/attack_runtime.lua, love/game/attack_record_placement.lua, love/oracle/player_attack.lua, tools/check_player_attack_oracle.py
- gap: The state-2 conversion (control bit 2) and the flying sword (control kind 5) still refuse by name rather than running, and issue 142's blocked-launch input recovery is not wired into the session.
- notes: Attack frame `$1D` carries exactly one record per stream, so the 1,353 state-8 ticks are pure steering and cannot be approximated by record replay.

### love-npc-damage-recovery — LÖVE NPC damage recovery and the pre-death action-byte clear
- status: re-verified
- deps:
- evidence: src/app/npc_damage_recovery_oracle_main.cpp writes 1241 cases: 144 processHitNpc entries and 1097 npcRunBehavior ticks. The action bytes are cleared by damageNpc's .killed branch (bank03 $48fb), which runs after subHPNpc writes the HP word and leaves Z set -- processNpcDeath runs later and does not clear them, so issue 0146's original framing named the wrong routine. tools/check_npc_damage_recovery_oracle.py re-verified 2026-10-04: 1241/1241 cases exact, 1093 due recoveries, 349 damage applications of which 168 fatal, 11 mutations and 16 malformed traces rejected. love/game/target.lua:apply_pending_damage owns the clear; with it reverted the comparator exits 1 at 168/1241.
- where: src/app/npc_damage_recovery_oracle_main.cpp, third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/target.lua, love/oracle/npc_damage_recovery.lua, tools/check_npc_damage_recovery_oracle.py
- gap: .zeroDamage (bank03 $48f2) and the multi-hit $8000-marked records are covered only by the unit selftest, not by the corpus, whose initial HP is always 8.
- notes:

## state

### love-new-game-state — LÖVE canonical FFA new-game player state
- status: re-verified
- deps: disasm-gate
- evidence: Re-verified 2026-10-04 at 84/84 bounded inventory/equipped bytes, 16/16 script-flag bytes and 16/16 scalars, with three mutations rejected. Every clause of issue 0111's success condition now holds in the product: data/diorama/native-combat.txt is deleted and unreferenced outside selftests, Wisdom is a canonical stat, no fixture-only Cure grant survives, and love/game/title_screen.lua gates the session behind FFA's own New Game / Continue dialog so Simulation.new has a single construction site. A latent product-wide bug was found and fixed while porting the \ rng script opcode: Progression mapped script flag N to bit N%8, but getScriptFlag \ derives the bit from the COMPLEMENT of the flag number, so all 128 flags were bit-inverted -- invisible to a byte-level oracle because bytes round-trip either way. See issue 0154.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, src/app/new_game_state_oracle_main.cpp, love/game/new_game_state.lua, love/oracle/new_game_state.lua, tools/check_new_game_state_oracle.py
- gap: No session path installs the owner yet: love/app.lua still restates five startup literals, so issue 0112's title-screen New Game/Load selection remains absent. The wEquippedItem $80 sentinel differs from Inventory.EMPTY_ID and is outside the producer's bounded reads.
- notes: The raw six-byte equipped region contains two padding bytes that `calulateAPDP` overwrites with duplicate total AP/DP. Starting gear is equipped directly while all carried inventory arrays remain empty.

### love-save-load-contract — LÖVE durable save and transient room reconstruction boundary
- status: re-partial
- deps: disasm-gate, love-new-game-state
- evidence: Re-verified 2026-10-04, unchanged at 123/123 durable bytes with 0 excluded transients carried. The reconstruction is grounded in bank02 jp_02_71fb/loadSRAMInitGame: getGraphicsAndMusicState writes exactly 8 bytes at wDialogX (\) -- map, room-X, tile-X low/high, player form, music and two metatiles -- which is the whole resume record, and getGraphicsAndMusicState + formatSaveHeader + four writeDEtimesBtoSRAM give 49+50+16+8 = 123 payload bytes plus the \ terminator. The load RECONSTRUCTS rather than restoring: loadSRAMInitGame copies the names, re-primes wWillCharge to 1, rebuilds wKnownMagicSpells from the magic inventory, recomputes wEquipmentInventoryPowers, restarts status timers through startStatusEffects and synthesises a room-load script from the 8-byte record. The product restores 22 durable fields, re-primes will/random/equipment_powers from live state, and clears the transient runtimes. In-game save/load for both slots is reachable from the SYSTEM page with a two-press confirmation and an automatic rollback on a refused load (issues 0100, 0110). A NEW correction from this batch, recorded because it invalidates a CLASS of proof rather than one number: the byte-level oracles (84/84 startup, 123/123 here, 16/16 script-flag bytes) compare BYTES, and bytes round-trip identically whether the bit order inside them is transposed. That is how all 128 FFA script flag indices could mean the wrong bit while every byte-level gate stayed green. See issue 0154: Progression mapped flag N to bit N%8 while getScriptFlag (\) derives the bit from the COMPLEMENT of the flag number. New state assertions must check bit POSITION, not bytes -- progression_selftest.lua now asserts math.floor(progression.script_flags[16] / 2) % 2 for set_rng_bits.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, love/game/save_codec.lua, love/game/save_store.lua, love/game/session_snapshot.lua, love/game/save_controller.lua, love/game/room_npc_lifecycle.lua
- gap: No instrument observes a guest save writer against the LÖVE schema, so its durable/transient split is asserted rather than compared (issue 0149). Rollback has no proven path from `love/game/native_menu.lua`, and the authored continuous-world position is an adaptation of FFA's map/room/tile resume record rather than that record itself.
- notes: NPC runtime and derived combat persistence were the wrong targets. FFA persists durable progression/player fields including `wMusic`, recalculates equipment projections, and recreates room-local actors.

## gameplay

### love-level-up — LÖVE FFA progression threshold and level-up flow
- status: re-verified
- deps: disasm-gate, love-new-game-state
- evidence: Claim C117 and love/assets/progression.lua ground 101 thresholds, four growth rows, level/stat caps, confirmation, and the HP/MP formulas. RE-VERIFIED 2026-10-04: tools/check_level_up_lifecycle_oracle.py exits 0 at 159/159 ORDERED EVENTS EXACT with 22 mutations rejected -- up from 71/159 at the start of this batch. love/game/menu_dispatch_latency.lua ports the dispatcher ladder: gameStateMenu (bank02 \) masks bit 7 off wMenuStateCurrentFunction at \, indexes gameStateMenuJumptable (\c8) and calls through callHL (\); a function publishes its successor into wMenuStateFunctionNew (\) and jp_02_5922 (\/\) copies it at the END of the tick, so every hop is exactly one tick. A function falling into jp_02_5877 keeps running because that falls through call_02_5880 (\/\) into call_02_5895, printing its first text row on the same tick -- that is shares_frame_tick, and it is why \ prints on its eighth frame row while the preview's \a does not. Ladders: level_increment 4 hops (press -> \ latch call_02_56c9 whose .jr_02_56f5 spends a tick on dec [wD860] at \fa -> \ call_02_4cf7 -> increaseLevel \ -> \e call_02_504f); growth_message 1 (windowWaitForAnyButton \d5 writes \ = windowInitMain \); growth_preview 2 (\ latch -> \ -> data_02_4c20 -> jp_02_4f19, whose four-row arithmetic draws its first \ row inside that tick); growth_confirm and route_end sit on \ call_02_4c64 for 8 ticks. \'s window itself: 8 rows and 3 items from windowData.\ at \cf4, the \=150 hold from wLevelUpFanfareDelay (\f7/\f9, decremented \a71/\a74), the 9-step close from dec [HL]/ret NZ at \a74 falling into openLevelUpStatusScreen \ee1.
- where: love/assets/progression.lua, love/game/level_up.lua, love/game/level_up_window.lua, love/game/window_transition.lua, love/game/menu_dispatch_latency.lua, love/game/menu_dispatch_latency_selftest.lua, love/game/level_up_fanfare_selftest.lua, love/app/session_bootstrap.lua, third_party/FFA-Disassembly/src/bank02_player_menus.asm, src/app/level_up_lifecycle_oracle_main.cpp, tools/check_level_up_lifecycle_oracle.py
- gap: 159/159 is reached and nothing is outstanding for this entry. Recorded limits rather than hidden: (1) the unit tests deliberately assert the ladder's TICK BUDGET, not the exact hop -- comparing a measured tick against Latency.effect_ticks is self-referential because that IS the ladder's own hop count, and moving an effect one hop earlier inside the ladder left the assertion green. Which hop carries which effect is the ladder's claim and only the guest can falsify it, which the 159/159 differential does. (2) Three pre-existing selftests encoded the old immediacy (level rose on the press tick, one printed row per tick unconditionally, \ not already printed) and each was corrected to assert the guest's behaviour rather than loosened. (3) The preview's row count must be read from BOTH counters: preview_rows_drawn starts at 1 because jp_02_4f19 draws the first \ row inside the opening tick, and preview_visible_content_items counts only the later rows; the guest prints four (ticks 292-295) as one plus three, so asserting either alone is wrong -- one selftest initially asserted four on the counter that tops out at three.
- notes: The rules are ported: removing the `$21` events makes the first 72 events match exactly and the final state is already correct. The modal must keep source ordering — recovery and the first status display precede `increaseLevel`, growth choices follow it, and excess XP can start the next modal only after post-growth status dismissal.

### love-npc-death-rewards — LÖVE FFA NPC death reward transaction
- status: re-verified
- deps: disasm-gate, love-level-up
- evidence: Claims C118 and C122 with instrument I038: byte-identical `processNpcDeath` grounds collision-class eligibility, stat-row XP/gold fields, two independent 0-12.5% bonus rolls, saturated writes, the 1-in-8 chest roll, and the three-type first-match/default-zero conversion. Re-run 2026-09-30 against the LÖVE host: 4/4 live SameBoy cases exact across normal and saturated rewards, miss, both chest-slot selection paths, five ordered RNG results, freed object/runtime-slot reuse, chest collision/HP initialization, script slot, nearest tile and final RNG state, with the injected mutation rejected.
- where: third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/npc_death_rewards.lua, love/game/death_chest_conversion.lua, love/game/progression.lua, love/game/npc_runtime.lua, src/app/npc_death_reward_oracle_main.cpp
- gap:
- notes: Eligibility reads the actor's live collision flags, not its immutable definition byte. Ineligible deaths consume no reward RNG; eligible deaths consume XP, gold and chest bytes in source order. The instrument's two position fields are located by an authored-terrain search, which is recorded as a known failure mode in I038.

### love-crystal-item — LÖVE FFA Crystal item Will-fill effect
- status: re-verified
- deps: disasm-gate, love-new-game-state
- evidence: Claim C119 with instrument I039: byte-identical bank02 item-list dispatch and bank00 `setWillBarMax` ground Crystal ID $32, the exact $40 charge write and the untouched Will subpoint. Re-run 2026-09-30 against the LÖVE host: 3/3 Crystal cases and the adjacent non-Crystal control exact for empty, partial and already-full charge with subpoints 0, 23 and 255, with the subpoint-reset mutation rejected. `love/game/player_effects_selftest.lua` covers consumption independently.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, love/game/item_effects.lua, love/game/will_charge.lua, love/game/player_effects.lua, src/app/consumable_item_oracle_main.cpp
- gap:
- notes: `setWillBarMax` changes only the charge byte. The instrument compares the effect boundary and deliberately does not claim parity for caller-owned guest inventory consumption or HUD tile-write scheduling.

### love-stat-buff-items — LÖVE FFA timed stat-buff item family
- status: re-verified
- deps: disasm-gate, love-crystal-item
- evidence: Claim C120 with instrument I040: byte-identical item tables and timer control flow ground IDs $34-$37, four nibble-mapped bonuses, the $63 cap, one-active backup, the `$258 + 10*Will charge` duration, save-time base-stat projection, expiry restoration and pre-level-up clearing. Re-run 2026-09-30 against the LÖVE host: 4/4 buff cases exact across decoded nibbles, cap, four Will-scaled durations, replacement refusal, the 123-byte guest save write and clear/restore, with the shortened-duration mutation rejected.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, love/game/stat_buff.lua, love/game/item_effects.lua, love/game/player_effects.lua, src/app/consumable_item_oracle_main.cpp
- gap:
- notes: A second buff item is consumed by the source `useItemOrSpell` path before the active-timer gate rejects replacement; the LÖVE controller preserves that ordering.

### love-npc-status-effects — LÖVE FFA Mute/Sleep item and spell family
- status: re-verified
- deps: disasm-gate, love-stat-buff-items
- evidence: Claim C121 with instrument I041: byte-identical item lists, timer setup, immunity scan and behavior gate ground spell IDs $03/$04, item IDs $13/$14, independent offset-$b + 16*Will timers, per-target bits and exact action suppression. Re-run 2026-09-30 against the LÖVE host: 4/4 spell/item routes exact across decoded records, mana/Will changes, four-vulnerable/four-immune writes over all eight slots, recast replacement, five selected-action classes and retained-bit expiry, with the unsuppressed-Sleep mutation rejected.
- where: third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank03_npc.asm, love/game/npc_status_effects.lua, love/game/player_effects.lua, love/game/npc_action.lua, src/app/npc_status_effect_oracle_main.cpp
- gap:
- notes: Timer expiry disables the global behavior gate without clearing each runtime status byte; recasting replaces only the selected family's timer and marks the currently vulnerable slots. The instrument installs controlled runtime/object records backed by real vulnerable and immune ROM stat rows.

### love-player-status-consequences — LÖVE FFA player-status consequences
- status: re-verified
- deps: disasm-gate, love-new-game-state, love-save-load-contract
- evidence: A correction to the earlier record, from the ROM: the 8-pose Moogle family at bank01 \be-\ is selected by \d-\ adding \ to the wPlayerAnimation value, and playerMetaspriteTable 01:\ gives the east row attributes \ -- bit 5, the DMG X flip -- with west/north/south \/usr/bin/zsh. love/assets/npc.lua already surfaced that byte as pose.attr and sprite_geometry.lua already applied bit 5 per tile; the PLAYER decoder was the broken one, reading it into a duplicated attr_left/attr_right and never as pose.attr, so the east-facing player billboard was never mirrored. Now decoded once into pose.attr, one flip rule with one owner. Re-verified 2026-10-04: 29/29 guest cases exact, 10 mutations rejected, 14 malformed traces refused; dropping pose.attr fails love/game/oam_flip_and_projection_selftest.lua:537.
- where: third_party/FFA-Disassembly/src/bank01_player.asm, third_party/FFA-Disassembly/src/bank02_player_menus.asm, third_party/FFA-Disassembly/src/bank08.asm, love/game/player_status.lua, love/game/status_infliction.lua, love/game/player_combat.lua, love/game/attack.lua, love/render/status_palette.lua, love/render/player.lua, love/render/sprite_geometry.lua, love/render/terrain_art_geometry.lua, love/oracle/player_status_consequence.lua, tools/check_player_status_consequence_oracle.py
- gap: The authored 3D mesh carries no source colour number, so BGP $3f and OBP1 $bf have no literal claim on its vertices and no lighting response is invented; the selftest asserts the mesh is neither rebuilt nor repainted across a Dark transition. Recorded as issue 0134.
- notes: The base DP is always re-derived from current stats/equipment; it is not a second persisted authority. Neither Moogle nor Stone disables movement.

### love-player-shield-contact — LÖVE player shield-contact reaction
- status: re-verified
- deps: native-attack-collision, love-player-status-consequences
- evidence: Re-verified 2026-10-04 and CORRECTED. 8/8 exact with its mutation rejected (push directions \-\, player object directions 65/66/68/72, NPC directions 145-152, collision class \, speed-6 displacement, behaviour delay, damage timer 1). A CORRECTION to the earlier record: the gap did NOT say the right thing. love/game/attack_runtime.lua's return on hit.shielded is CORRECT and must stay -- that flag is the target NPC's directional shield refusing the player's ATTACK OBJECT, the .weapon branch ending at .immune (\eb-\fc) with pending damage cleared, SFX \, return \ and NO push. Wiring the contact reaction there would have pushed NPCs FFA never pushes. The reaction is a different object pair: the player's BODY (object 4, class \) touching a damage-on-touch NPC, via bank02 \ checkNpcsForCollisions -> \a5 .npcDamageOnTouch -> bank03 \ .player -> \-\ decision -> \b-\d0. New love/game/player_shield_contact_session.lua owns that composed pass.
- where: third_party/FFA-Disassembly/src/bank03_npc.asm, third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank02_player_menus.asm, src/app/player_shield_contact_oracle_main.cpp, love/game/player_shield_contact_reaction.lua, love/game/player_shield_contact_session.lua, love/game/player_shield_contact_session_selftest.lua, love/game/player_shield_block.lua, love/game/collision_direction.lua, love/app.lua, tools/check_player_shield_contact_oracle.py
- gap: NOW WIRED into the shipping session, which is what this entry previously recorded as missing. The per-tick call site is in App:update immediately after simulation:tick and before activate_room, because the guest runs the scan from moveObject (\) when the player's body moves. Two facts the session lacked and now owns: (1) a player object-direction byte, where the byte is two independent things -- the facing nibble bank03 \ masks with \/usr/bin/zshf, and bit \, the pushed bit set at \c5-\ce -- so rewriting a facing must keep \ or the player stops reading as pushed the moment they turn. ShieldContactSession.face(record, facing) is the single owner of that algebra and the nibble values are CollisionDirection's, so app.lua restates no encoding. (2) the authored position and floor query, reachable from App via world:room_position / world:source_pixel_position / world:floor_for_step. love/app_selftest.lua asserts the pass holds the session's OWN record (not a parallel copy), the \ class, all four facings, and that \ survives a facing change. Two evidence corrections found in the reserved oracle: bank00 \a's comment says direction b reaches c but the code returns c->b, and \ reads npcStatsTable byte 6 via wNpcRuntimeData+\, not NPC_DATA byte 5.
- notes: A blocked push preserves both object directions and the target position; only a successful push moves the target by its speed. The guest's fixture is in-RAM objects with the three `pushObject` gates stubbed, so the LÖVE leg builds its own authored contact with the same player direction byte and object speed and reports which real gate blocked. The class `$b0` playfield's south edge falls one source pixel past every room's local window, so no authored position projects onto it; that blocked case is produced by the authored floor gate. `love/game/damage_reaction.lua` is the hit reaction and is not substituted.

## love

### love-room-script-opcodes — LÖVE room-script opcode coverage past the setup prefix
- status: re-partial
- deps: disasm-gate
- evidence: Re-measured 2026-10-09 with tools/check_room_script_opcodes.py: 202 of the 256 scriptOpcodeTable entries at bank02 $4576 (indexed opcode*2 by getScriptOpcodeFunction $4567, cross-checked against rom.sym) execute, and 69 are reached by the real corpus over 6941 decoded instructions in 1550 programs (1354 script-pointer entries plus the room scripts of authored maps $00 $02 $03 $04 $0D $0E). The decomposition is asserted in love/game/room_story_opcode_selftest.lua: 48 scriptOpCodeNOP ($3F01), 27 scriptOpCodeFullHealDummyFA ($3947), 72 NPC script-movement and follower rows, and 55 individually ported operations, including the door operations $E0-$E7, sOPEN_SHOP $F6 (scriptOpCodeOpenShop $3C97, love/game/shop_window.lua), sIF_EQUIPED $09 ($3390) and sIF_INVENTORY $0A ($33B0) through findSpellItemOrEquipment $33CF. Runner:start sets script flags 1-4 from A as setDirectionScriptFlags $3C24 does in runScriptByIndex $31B8.
- where: love/assets/room_story_program.lua, love/game/room_story_runner.lua, love/game/room_story_events.lua, love/game/script_events.lua, love/app/room_story_bootstrap.lua, third_party/FFA-Disassembly/src/bank00.asm, tools/check_room_script_opcodes.py
- gap: 54 opcodes still refuse by name, address and guest handler; 151 real programs stop at one of 18 of them, among them the fast-movement pair $88/$89, the name entry $C6, take XP $D3, the text-speed lock $DC/$DD, take equipped item $DE, reset $C8, spawn boss $FE and the eighth NPC movement row of each NPC ($19 ... $79, follower $99).
- notes: A script that reaches an unported opcode stops and names opcode, address and guest handler. The decomposition assertion keeps the headline from drifting. Porting the opcode work exposed issue 0154 (every FFA script flag index meant the wrong bit).

### love-room-script-create-effect — LÖVE room-script $BA special effect (scriptOpCodeCreateEffect)
- status: re-partial
- deps: love-room-script-opcodes
- evidence: bank00 scriptOpCodeCreateEffect $0eb2 is a two-state jumptable on wScriptOpCounter. specialEffectInit $0ece reads A=effect, E=column, D=row; createObject $0a74 places the anchor at ((E+1)*8, (D+2)*8) object pixels ($0aae-$0abb) and returns its id into wScriptOpCounter2; call_00_2f03 -> bank01 call_01_5db6 sets wFireHomingTarget, runs playerAttackDestroy $5d82, writes $0a to wPlayerCurrentAttackTypeAndFacing (stream 0) and wPlayerAttackAnimationFrame=A-$10, then call_01_5c9f launches attackFrames[A] with function $07 and runs attackObjectFunction07 $5bf1 once. specialEffectAnimate $0eef runs runPlayerAttackObjectFunctions each frame and fetches the next instruction only on a Z pass. Function 07 reads only control bit 3 (follow-up frame +$10 via call_01_5c9f, before the record is placed), discards the move verdict ($5c5c), and on the terminator runs damageNpc(wFireHomingTarget)/bossTakeDamage for class $50 then playerAttackDestroy. During a script wMainGameStateFlags bits 2/3 are set ($3206/$31a5), so moveGridlessObject skips the tile check ($091b) and moveObject skips checkNpcsForCollisions ($0973). Frame $10 chains $10 -> $20 -> $30 (record 0 of $20 carries control $58), and the effect holds the script for 29 dispatcher passes. love/game/room_story_special_effect_selftest.lua drives it through the shipping decoder, runner and attack table with the ROM frames; room (7,3)s real story runs to completed through App when its story-spawn wiring is satisfied.
- where: love/game/room_story_special_effect.lua, love/game/active_attack.lua, love/game/attack_runtime.lua, love/assets/room_story_program.lua, love/game/room_story_runner.lua, love/app/room_story_bootstrap.lua, third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank01_player.asm
- gap: Attack slots and the anchor object are not drawn by any LÖVE render owner, so the effect is timing-faithful but invisible. playerUseWeaponOrItem also writes wPlayerAnimation[row]=$ff and the metasprite pointer, which no LÖVE owner models. A bit-3 follow-up into the requesting slot refuses by name.
- notes: One attack table: the effect launches into the same AttackRuntime the player uses, as the guest shares wAttackFrameFunctions.

### love-quest-area-scripts — LÖVE quest areas: exit (N+1) and all-enemies-defeated (N+2) scripts and the cleared-area history
- status: re-partial
- deps: love-room-script-opcodes
- evidence: Read from the disassembly 2026-10-08. Exit: roomExitScreenScrollPrep 01:4B24 calls runRoomScriptOnRoomExit 00:2483 (table entry +1, C=$C9, A=direction&$0F) at 01:4B34. All defeated: mainLoopPostInput 00:2198 -> runRoomScriptIfAllEnemiesDefeated 03:4C30 -> checkAllEnemiesDefeated 03:4BE0, which counts the eight wNpcRuntimeData records (object id != $FF) whose object collision class (&$F0) is $90, $B0 or $10, plus one when wBossFirstObjectID != $FF; an unchanged count answers NZ, a new count is stored in wNumberOfLivingEnemies $C5AF and answers Z only at zero (the checkForFollower branch at 03:4C26 is unreachable). initEnemiesCounterAndMoveFolower 03:4C38 primes it on room entry (01:4533, 01:470F, 01:474E). runRoomScriptOnAllEnemiesDefeated 00:24A7 sets wRoomClearedStatus bit 7 at 00:24AA before runScriptByIndex 00:31AD, which returns without starting when wMainGameStateFlags bit 1 is set. History: clearRoomStatusHistory 00:21B4 fills $C400-$C47F with $FF (initMisc 00:20BE at power-on, script opcode $AB at 00:0D84); getRoomClearedStatusAndUpdateList 00:21BF, called from loadRoomMetaTilesRLE 00:2434 after flag 7 is cleared at 00:242E, inserts the room at the head and shifts down to its old entry, whose map byte becomes the head; a cleared entry found at old index 0-3 (B >= $3D) answers NZ and 00:2439 sets script flag 7, an older one has its bit cleared. love/game/room_cleared_history_selftest.lua, love/game/room_enemy_census_selftest.lua and love/app/quest_area_selftest.lua prove it through the shipping owners: leaving (6,7) and (7,3) runs their real exit scripts (music 20 and 25, skipped when the gate flag is set) before the neighbour loads; killing (7,5)s last enemy marks it cleared and returning sets flag 7 so its setup spawns nothing; (9,8)s $00F7 runs once (music 0, flag 10); (13,10) and (15,2) refuse $C9 by name.
- where: love/game/room_cleared_history.lua, love/game/room_enemy_census.lua, love/game/room_npc_lifecycle.lua, love/app/room_session.lua, love/app/room_story_bootstrap.lua, love/app.lua, love/assets/map00_room_scripts.lua
- gap: No guest-vs-LÖVE differential; the proof is the decoded ROM scripts through the shipping App. Only (6,7) and (7,3) have authored terrain among the exit-script areas and no authored area has a non-empty all-enemies-defeated script, so (9,8), (13,10) and (15,2) run hosted in the start area. The boss term of 03:4BE0, the follower move of 03:4C38, bossClearStatsObjects at 01:4B2B and playerAttackDestroy at 01:4B31 have no LÖVE owner. The reward chests stop at the unported $C9 SetChestOpenScript1. Opcode $AB (clear room history) is ported (love-room-doors).
- notes: The exit script runs to completion with the old areas context, then the neighbour activates; the guest runs it at scroll start and the entry after the scroll.

### love-room-script-room-loads — LÖVE room-script room loads $F3/$F4 and $BC fade to normal
- status: re-partial
- deps: love-room-script-opcodes, world-graph
- evidence: Read from the disassembly and traced on the oracle 2026-10-09 (build/ffa --autopilot, the opening's sLOAD_ROOM 1,$47,18,10). Handlers 00:11B7 ($F4) and 00:11CE ($F3) read B=map, C=room and call a bank01 jump table once per frame on wScriptOpCounter; LoadMapEnd 01:448C clears it and the next instruction after the four operands is fetched. drawRoomFromMap 01:4387 calls loadMap with A=map, E=room>>4, D=room&$0F (traced A=$01 E=4 D=7); showPlayerAtTile 01:44A5 gets B=tx, C=ty and passes E=tx*8+8, D=ty*8+16 (traced 18,10 -> 152,96), facing kept. $F4 adds prepareShutterEffect 01:419C (SFX $24), close 01:41D6 (31 calls), open 01:4205 (30 calls) and SFX $23 at 01:43E2; the traced opening load took 79 calls (VRAM waits 6 and 8). loadMap runs loadRoomMetaTilesRLE 00:242B (history, flag 7); drawRoom 01:474E primes the census before removeNpcObjects 00:0375 in the final setup; no entry script runs ($EC 00:0E73 does). $BC 00:10DC reads the fade rows from $15 down. love/app/room_load_selftest.lua runs (3,8)'s script_03d6 through the App: offstage at 0F(5,5), back to 00(2,8) at source (96,64), poisoned; it fails on HEAD.
- where: love/assets/room_story_program.lua, love/game/room_story_runner.lua, love/game/room_load_sequence.lua, love/game/room_story_visual_effects.lua, love/app/room_load.lua, love/app/room_area.lua, love/app/room_session.lua, love/render/offstage.lua, third_party/FFA-Disassembly/src/bank01_player.asm
- gap: No guest-vs-LÖVE differential of a whole load; the VRAM waits take one call each (guest 6 and 8 on the opening load); the Dark shutter tables and the follower placement have no owner; maps without authored terrain are offstage (only $00, $0E and Topple's five interiors in $02/$03/$04 are authored, 0168); $EC into a room that already holds live NPCs refuses (0169).
- notes: The load and a walk-in install an area through one owner (love/app/room_area.lua). The fade overlay was renormalised so the normal palette draws nothing.

### love-guest-maps — LÖVE guest-map decode (loadMap header, room table, RLE/templated rooms) and the per-map AoM registration
- status: re-partial
- deps: template-maps, metatile-collision, world-graph
- evidence: Read from loadMap 00:26DC and its callees: MAP_HEADER at 08:4000 + map*$0B (gfx word, bank $0B or $0C below $4000; metatile pointer at +3, count at +5, room bank at +6, room table at +7); the table opens encoding, RLE run, height, width; getRoomPointerRLERoom 00:25F6 / getRoomPointerTemplatedRoom 00:25D1 index table+4+4*(y*width+x) (+$1A templated); loadRoomMetaTilesTemplated 00:255D copies the RLE template, then door bytes ordered E,W,N,S picking pair ((b&3)*4+4-B)*2 of the 24 door tiles at table+6 into doorMetatileLocation 00:221D cells, bit 7 none, then (metatile,YX) overrides to $FF. love/assets/map_art_selftest.lua decodes every map but $07 from the ROM (its table names metatile $7F in an unused room) and synthetic RLE and templated maps; script index $FFFF marks an unused room. AoM: M0002 collision is map-absolute and its EvBoxOne door cells equal FFA map $0E's six touch triggers in rooms (0,0) (1,0) (0,1) at the same coordinates, so $0E registers M0002 rooms (0,0) (1,0) (0,1) (1,1) by identity; tools/aom_world_import.py rebuilds M0000's 75143 collision triangles bit for bit.
- where: love/assets/map_header.lua, love/assets/map_collision.lua, love/assets/map_art.lua, love/assets/room_scripts.lua, love/world/world_maps.lua, tools/aom_world_import.py, tools/aom_world_cache.py, data/diorama/terrain/README.md
- gap: Registered against AoM: $00, $0E, the Topple interiors $02 (0,0)->(6,0) (0,1)->(7,0), $03 (0,0)->(5,0) (0,1)->(3,0), $04 (0,1)->(4,0) from M0002, and the Mattock cave $0D (0,5)->(0,0) (0,6)->(0,1) (0,7)->(0,2) from M0011 (touch scripts 039d/039e on M0011 in_1 boxes; AoM has no floor across the cave seams, issue 0175). Map $01 has one lead: 00(0,14) touch (7,2) script_028c to 01(1,7) is AoM M0000_00_14 in_01 to M0023 (5,0) (issue 0177). The other locations sharing $02/$03/$04 have no AoM comparison. AoM room models (`Smd3` .smdl: materials, meshes, primitive groups, one vertex and one u16 index buffer, the string table of material and texture names) are decoded by tools/aom_smdl.py; textures (`.mtex`: a 128-byte header with width, height and log2 size, then RGBA8 with mipmaps) are read only to judge the per-map class tables. Object placements (`.odt`: u32 version 2, u32 count, 192-byte records with u32 1 and the kind number at +56 and the position in AoM units at +64, a 56-byte trailer) are decoded by tools/aom_world_import.py into the surfaces cache; the engine table that resolves a kind to an O-model (`ModeGame::ObjFileLoad`) is not decoded, so each map's surface table names the kinds its authored rooms place, judged from the FFA picture under them (kind 1 and 4 stand on FFA's forest and pines, 3 on shrubs, M0011's 9 on the Mattock rocks). The O/E/W/B/N/C model families are not decoded.
- notes: Map identity is first-class (0168): adding an authored map is terrain files only.

### love-room-script-run-room-script — LÖVE $EC RunRoomScript: run the loaded room's entry script as a nested call
- status: re-partial
- deps: love-room-script-room-loads
- evidence: Read from the disassembly: $EC 00:0E73 reads the entry index from wRoomScriptTable and calls runSubScriptFromScriptByIndex 00:3213, which pushes a kind-2 call frame like sCALL (jumpToScriptAtAddressDE 00:3304) and enters at runScriptFromScriptByIndex 00:31C7, past runScriptByIndex 00:31AD's trigger and facing stores, so the room script keeps the caller's trigger and returns to the byte after $EC; it does not re-enter the cleared history or re-prime the census. Oracle 2026-10-09: walking onto 00(8,7)'s door runs $24F0 with HL=$00FB (Topple entry) and Topple's exit runs it with HL=$0485. love/game/room_story_runner_selftest.lua (nesting, inherited trigger, refusal) and love/app/room_load_selftest.lua (both Topple loads through the App) pass; corpus stops at $EC went from 85 to 0.
- where: love/assets/room_story_program.lua, love/game/room_story_runner.lua, love/game/room_story_events.lua, love/app/room_story_bootstrap.lua, love/app/room_session.lua
- gap: $EC into an area with live NPCs refuses; $ED/$EE (exit and all-killed scripts) and setDirectionScriptFlags are unported.
- notes:

### love-touch-triggers — LÖVE touch triggers: moveObject probe and tileScriptOrSpikeDamage script lookup
- status: re-partial
- deps: love-guest-maps, love-room-script-run-room-script
- evidence: Read from the disassembly: moveObject 00:09C5-0A22 probes only a move ending on the 8px grid, direction from the deltas (y wins: $04 up, $08 down; else $02 left, $01 right), skipped while wMainGameStateFlags bit 1 is set; call_00_1815 probes D=(y>>3)-1, E=(x>>3)-1 with bit 7 marking the tile left; tileScriptOrSpikeDamage 00:1700 reads the live attribute via getRoomMetaTileAttributes 00:16AF (20x16 clamp), bit 15 looks (Y<<4)|X up in the (pos, index) list at script table +2 ending $FF and calls runScriptByIndex with A=B, C=collision flags. Player flags are $C9 (01:5114, 00:0267). Oracle 2026-10-09 (scratch/room-triggers/oracle_round_trip.log): 00(8,7) door at (72,32) HL=$0271 A=$04 C=$C9 D=$14; Topple exit at (120,120) HL=$0291 A=$08 D=$77; standing still no probe; step off A=$88; step on A=$04. love/game/room_touch_trigger_selftest.lua and love/app/room_touch_selftest.lua reproduce the same sequence through App:update.
- where: love/game/room_touch_trigger.lua, love/game/room_metatile_attributes.lua, love/app/room_touch.lua, love/assets/room_scripts.lua, love/game/player_form.lua
- gap: Only the player probes (NPC/follower/pushable moves 03:4383, 00:2D16, 01:5D53 do not); spike damage (0172); the bit-6 skip at 00:09C1. Templated door statuses 00:07E0 are love-room-doors.
- notes:

### love-room-doors — LÖVE templated-room doors: checkTileCollision land door branch, getDoorStatus and wDoorStates
- status: re-partial
- deps: love-guest-maps, love-touch-triggers
- evidence: Read from the disassembly 2026-10-09: processPhysicsForObject probes the tile ahead of a move request (00:0709-07DF); checkObjectTileCollisions 00:18C0 ANDs the word with its right neighbour; the land branch 00:1983-1A0A calls getDoorStatus 00:23B9 and checkMovingInPossibleDoorLocation 00:2385 over doorMetatileLocation 00:221D; .blocked 00:07E0 runs B through runScriptAndStopKnockback 01:51BB with A=C&$7F, C=$C9. loadRoomMetaTilesTemplated 00:256F opens bit-7 doors and the entered door and skips its picture. Door ops: $E0-$E7 call openDoor 00:235B (state |= dir, picture 0 via getDoorLocationPointers 00:225D and drawDoorMetaTiles 00:2281) and closeDoor 00:22FE (state &= ~dir, picture door byte & 3, then call_00_22bb pushes the player x<$18->$18, x>=$89->$88, y<$18->$18, y>=$71->$70 and the follower likewise); both return on an RLE map. Save: jp_02_71fb stores no wDoorStates; loadSRAMCreateInitScript 02:7A7F builds script $0b ($F4 with A=0, two $B0 of the resume metatiles from getGraphicsAndMusicState 02:7735) and loadSRAMInitScriptOpenDoorIfInDoorway 02:7ABF adds $E0/$E2/$E4/$E6 for the (E,D) pairs at 02:7AED. Door scripts branch on script flags 1-4, set by setDirectionScriptFlags 00:3C24. Oracle: from 04(0,1) (80,112) one down press hits 01:51BB with B=4 C=8 and lands at 0E(0,1) (120,56). love/app/room_door_selftest.lua opens the inn's south door with script_0001, keeps it open across a save in the doorway and closed across one at y=$70; love/app/topple_interiors_selftest.lua walks the five Topple houses.
- where: love/game/room_door.lua, love/app/room_door.lua, love/app/room_session.lua, love/assets/map_header.lua, love/assets/room_scripts.lua, third_party/FFA-Disassembly/src/bank00.asm
- gap: The save omits the two resume metatiles and their $B0 restore (issue 0178); closeDoor's follower push refuses by name; only the player probes doors; only the inn return is oracle-traced; the door ops are checked against the disassembly, not a trace; whether the move lands stays the authored world.
- notes: Also ported $AB sCLEAR_ROOM_HISTORY (00:0D83) and fixed $C5 writing flag byte $01 instead of $0E (issue 0174), both on the location-return path.

### love-attack-tiles — LÖVE attack tiles: attackTile classes, FFA gates and the Mattock
- status: re-partial
- deps: love-attack-object-state, love-guest-maps
- evidence: Read from the disassembly 2026-10-09: moveGridlessObject 00:0916-093D skips the probe while wMainGameStateFlags bit 3 is set, else probes (y+8, x+8) through pixelToTilePosition 00:08C4 and calls checkProjectileTileCollisions 00:18DD; for collision class $40 it returns the tile attribute low byte & 7 and the checkTileCollision verdict, and only a pass (NZ) reaches attackTile_trampoline 00:2F76 (class 0 returns). attackTile 01:51E1 takes B = wPlayerAttackAnimationFrame & $0F (written by playerUseWeaponOrItem 01:5B6D) and jumps through 01:51F2: 1 chain needs B=3 (01:5214, pulls the player), 2 mattock B=6 writes 0 (01:526D), 3 mattock-with-stairs B=6 writes 2 (01:527B), 4 axe-with-stump B=2 writes 1 (01:5289), 5 axe B=2 writes 0 (01:5297), 6 sickle B=4 writes 0 (01:52A5), 7 runs script $0b with A=8 C=$48 unless a script runs (01:5203); each write is setRoomTile 00:2400 at (D>>1, E>>1) with an unclamped (D*10+E)&$FF index. The Mattock is item $3E (ITEM_DATA $35: multi-use $80, power 7); useItemOrSpell 02:71A2 spends a use of a $80 item, doSpellOrItemEffect 02:6FB4 finds it in no list, and .do_attack 01:5B11 launches wEquippedItemAnimationType = itemAnimations 01:5DDD[$3D] = $46. weaponAnimations 01:5DCD is 01 02 04 03 01 05 02 06 ... (index wEquippedWeapon-1). love/game/attack_object_tile_collision_selftest.lua and love/app/cave_route_selftest.lua (the Mattock clears 0D(0,5) rock (4,6) and the player walks through; a reload restores it) pass; tools/check_player_attack_oracle.py stays 355/355.
- where: love/game/attack_tile.lua, love/game/attack_object_tile_collision.lua, love/game/attack_runtime.lua, love/game/room_tile_mutation.lua, love/game/player_effects.lua, love/game/item_effects.lua, love/app/world_map_install.lua, third_party/FFA-Disassembly/src/bank00.asm, third_party/FFA-Disassembly/src/bank01_player.asm, third_party/FFA-Disassembly/src/bank02_player_menus.asm
- gap: Weapons launch only the sword frame (weaponAnimations not ported), so the Axe, Sickle, Chain and Morning Star cut nothing; class 1 (chain pull) and class 7 (script $0b) refuse by name; an item frame's hit damage on an NPC raises; attackTile writes are checked against the disassembly, not a SameBoy trace (issue 0176).
- notes: FFA gates (attack class 1-6, not open land) close the authored cell when a room is drawn from the ROM; the authored world keeps AoM's ground there, and an attackTile or $B0 write reopens it until the room is entered again.

### love-vendor-shop — LÖVE vendor window: sOPEN_SHOP $F6 buy and sell
- status: re-verified
- deps: love-room-script-opcodes
- evidence: scriptOpCodeOpenShop 00:3C97 opens wDialogType $0F: the greeting with Buy/Sell/Exit (vendorOptions 02:7D8E), the buy list, the sell list and its Sell/No confirm; windowReturnToScript 02:5638 on Exit. vendorInventories 02:64EA holds 17 vendors x 16 bytes, stock byte + 1 = buy ID, $FF empty; a buy ID + 8 is the unified inventory ID (items from itemDataTable 02:5E5A, equipment from $3A in equipmentDataTable 02:61EA), price at record $E-$F. purchaseFromVendor 02:5086/finalizePurchase 02:50B5: money below the price shows Not enough GP!, the give comes first and a full inventory shows Can't carry! with nothing taken, then the price is taken; an empty entry plays window error sound $0E. Sell (jp_02_54a6, sellToVendor 02:51FB): items then equipment, record offset 9 bit 6 cannot sell, price floor(floor(price/2)/default amount)*quantity, money saturates at $FFFF. love/game/shop_window_selftest.lua checks vendor 0 (Cure 40, Pure 30, Eyedrp 60, Key 15) over the ROM tables; love/app/shop_talk_selftest.lua buys the Key, the Mattock (vendor 1) and the Battle Axe through App:update.
- where: love/assets/vendor_inventories.lua, love/game/vendor.lua, love/game/shop_window.lua, love/assets/item_tables.lua, love/game/room_story_runner.lua, love/game/room_story_session.lua
- gap: The panel is the native menu, not the guest window layout; B backs out one level. The port keeps equipped gear in its slots, so the sell list skips equipped slots where the guest never lists them.
- notes: Issue 0177.

### love-npc-talk — LÖVE talking to class-$8x NPCs: friendlyCollisionHandling and the script-on-touch face-off
- status: re-partial
- deps: love-room-script-opcodes
- evidence: checkNpcsForCollisions 02:4244 (slots 7..$13, |dY| and |dX| < $10 at the new position) -> friendlyCollisionHandling 03:4561, whose player branch 03:4574 runs only for mover flags $C9: a Y stage on D & $0F and an X stage on E & $07, gated by the step bit 7 and stepping direction, either pushes the object (moveGridlessObject with dir|$30, dy/dx = A or A|$F8) or writes wNPCDroppingChest and runs runScriptByIndex(A = player side, C = $81, NPC data +$14). playerCollisionHandling .scriptOnTouch 01:5010 snaps the player to 8 px, refuses the move and puts the object 16 px away facing the player, E/W tested first. runScriptByIndex 00:31AD drops the start while wMainGameStateFlags bit 1 is set (idle or blocked move). love/game/player_script_touch_selftest.lua checks the rules; love/app/shop_talk_selftest.lua walks into Topple's salesman through App:update and runs script_0260 with A = $08, C = $81.
- where: love/game/player_script_touch.lua, love/app/object_touch.lua, love/app/chest_session.lua, love/app/gameplay_tick.lua
- gap: A push moves the object and resets its collision flags; call_03_4e15's runtime +1/+4/+5 reset is not mapped onto the LÖVE NPC entry. The hurt player ($C1, 01:4F9E) is not distinguished from $C9. wNPCDroppingChest is recorded only for death chests (ChestSession), not for room-story talk scripts.
- notes: Script-start trigger and relocation from the RE of 03:4561 and 01:5010.

### love-message-yes-no — LÖVE dialog window as a code stream: <12> wait, <13> Yes/No, window state across messages
- status: re-verified
- deps: love-room-script-opcodes
- evidence: scriptOpCodeMsg 00:333D prints a stream: <10> opens, <11> closes, a message with neither prints into the window the last left (scriptOpCodeEND 00:3297 waits on wWindowFlags bit 0). textCtrlCodeWaitInput 00:3502 waits for every button released, then a press. textCtrlCodeYesNo 00:351A opens the Yes/No window (yesNoTextLabels 00:3F0A, cursor on Yes, up/down clamp, A answers the cursor, B answers $FF); yesNoWindowFinish 00:3547 plays sound $12, writes the answer's bit 0 to wScriptFlags0F bit 0 (flag 127, set for No) and continues the message with the dialog open. love/game/message_selftest.lua and love/app/shop_talk_selftest.lua (script_0549) cover it.
- where: love/game/message_decoder.lua, love/game/message_controller.lua, love/render/message.lua, love/game/script_events.lua, love/game/room_story_session.lua, love/app/chest_session.lua
- gap:
- notes:

### love-object-occupancy — LÖVE object occupancy: FFA's lower-8px-row walk probe mapped onto AoM's feet-frame terrain
- status: re-verified
- deps: love-touch-triggers
- evidence: Read: getObjectPositionAndCollisionInfo 00:0678 gives D=(y>>3)-2, E=(x>>3)-1 from the raw OAM anchor (sprite x-8..x+7, y-16..y-1); the four move branches 00:0716/074B/0783/07BA step D or E by the direction, and checkObjectTileCollisions 00:18C0 adds 1 to D and tests columns E and E+1 together, only when (x|y)&7==0. So FFA probes the 8px row next to the object's lower 8px row floor(y/8)-1 across its 16px span; call_00_1815 00:1822 and checkNpcPotentialPlacement 03:449D use the same row; checkPlayfieldBoundaryCollision 04:400E keeps the player at y 16..128. Oracle 2026-10-09: ffa --explore over tests/fixtures/ingame.log tracing $067F and $18C7 gave 1301 player probes, all 8px-aligned, all at the lower row -1/+1 or left column -1/+1 (north 248, west 299, east 419, south 335). love/world/terrain_occupancy_selftest.lua checks eight of them against Terrain:feet_cells.
- where: love/world/terrain.lua (feet_cells, standing_cell), love/world/support_geometry.lua (feet_cells)
- gap: FFA tests a 16px span in x with an AND of both columns; the terrain keeps the feet column floor(x). Between 8px grid points the remake moves per pixel where FFA continues a committed move.
- notes: The terrain's mask is AoM's (G001), a feet frame half a cell south of FFA's lower row; issue 0184 records why the mask stays in the feet frame.
