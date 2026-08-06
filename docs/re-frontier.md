# RE Frontier — the ordered RE dependency chain toward a faithful BL2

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
⛔ hack (debt, must remove) · ⬜ todo · ➖ skip-by-design · ⏸ blocked (computed).

<!-- Machine-edited by tools/re_frontier.py add/set. Format: `## <area>` sections;
     each entry is `### <id> — <title>` followed by `- <field>: <value>` lines. -->

## foundation

### rom-provision — Identify and provision the base ROM + DX patch
- status: re-verified
- deps: 
- evidence: SHA-1 verified against known images; DX patch applied in C++ reproduces sha1 f47e6ca7 (1451 records/42594 bytes), cross-checked by an independent Python applier
- where: src/core/rom_source.cpp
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
- gap: 
- notes: The rasteriser is an INSTRUMENT for verifying extraction and the state view, not the game view. Validate it against mGBA before proving anything with it.


## tooling

### symbol-table — rom.sym -> C++ symbol table for hooks and state view
- status: re-verified
- deps: disasm-gate
- evidence: src/gb/symbols.cpp parses rgbds rom.sym: 10,795 symbols, 475 in WRAM, 0 lines rejected. Tested to REFUSE a missing file, an empty file and an unparsable file rather than return an empty table.
- where: src/gb/symbols.cpp
- gap: 
- notes: 


## data

### map-extract — Decode map headers, RLE room grids, metatiles + collision
- status: re-partial
- deps: disasm-gate
- evidence: All 480 rooms of the 7 RLE maps decode. Verified against the running game two ways: scripts/check-extract.sh on recorded fixtures (maps $00, $01), and an automated wander-harvest from a save state that collected 8 distinct rooms across maps $00, $03, $07, $0e — of which every RLE room matched the ROM decode 80/80 exactly (7/7), the one template room being refused.
- where: tools/extract/ffa_rom.py, tools/extract/dump_room.py, scripts/check-extract.sh
- gap: Template-encoded maps (9 of 16) are REFUSED, not decoded — see step template-maps. Of the 7 RLE maps, all 480 rooms decode and maps $00, $01 and $07 are confirmed against the running game.
- notes: 11-byte map headers (src/data/map/headers.asm), 6-byte metatiles (src/data/metatiles.asm)

### gfx-extract — Decode tilesets, sprite sheets, metasprite tables
- status: re-partial
- deps: disasm-gate
- evidence: Tilesets decode from the map header's gfx pointer (bank 0B/0C, resolved against rom.sym: map $00 -> 0c:4000 tilesetGfxOutdoor, map $07 -> 0b:4000 tilesetGfxTitle). Rendering map $01 room (4,7) from decoded tileset+metatiles and comparing to the machine's own picture at scroll 0: the background is pixel-identical apart from ONE 16x16 cluster, which is the player sprite.
- where: tools/extract/dump_room.py render_room
- gap: Only background tilesets. Sprite sheets and metasprite tables are not decoded yet, so entity metasprite pointers cannot be resolved to graphics.
- notes: 

### dx-palettes — Locate and decode the GBC palette tables in the DX image
- status: todo
- deps: rom-provision
- evidence: 
- where: 
- gap: DX image is MBC5/1MiB with remapped banks; the palette tables have NOT been located yet
- notes: Real RE work on the patched image, not a lookup. Do not fabricate colours pending it.

### room-overlays — Identify what rewrites room tiles after loading (exits/doors)
- status: re-partial
- deps: map-extract
- evidence: Decompiled loadRoomMetaTilesTemplated (bank00:255d) with Ghidra+SM83. Structure is now readable: a 4-iteration door loop (slot = 4 - counter) that writes TWO metatiles per door through the pointer pair in doorMetatileLocation[slot*8], with the tile values read from a 2-byte entry at index ((doorByte & 3) * 4 + 4 - counter) * 2; then a separate override loop terminated by $ff. getRoomMetaTilePointerYXinA (bank00:2546) confirms the row<<4|col packing.
- where: 
- gap: The BASE POINTER for the door-value lookup is still ambiguous — the decompiler's register plumbing for this calling convention is approximate, so which pointer 'param_1 + 2' corresponds to is not yet pinned. That is the only thing between here and the last 6 cells per template room.
- notes: Lead: doorMetatileLocation (bank00:221d) writes north (4,0)+(5,0), south (4,7)+(5,7), west (0,3)+(0,4), east (9,3)+(9,4). Two of map $01 room (4,7)'s five divergent cells ARE the north door pair. The other three — (4,1),(5,1),(9,5) — are not in that table, so a second mechanism is involved. loadRoomMetaTilesTemplated runs the door pass only for encoding 1, yet map $01 is encoding 0, so some other caller must reach it.

### template-maps — Decode template-encoded room data (9 of 16 maps)
- status: re-partial
- deps: map-extract
- evidence: Format solved from three rooms harvested off the running game (maps $02/$03/$04). A template map has ONE shared RLE stream at room_addr+4; room entries live at +4+$1a (stride 4: dw script, dw room data); room data is 4 door bytes then (metatile, row<<4|col) override pairs terminated by a value with bit 7 set. Template alone = 59/80; with overrides = 74/80 on all three rooms.
- where: tools/extract/ffa_rom.py decode_template_room
- gap: The last 6 cells per room are DOOR cells (3 doors x 2 metatiles). The 4 door bytes place them via doorMetatileLocation (bank00:221d) and that pass is not implemented, so decode_template_room returns unresolved_doors=True. 74/80 is not finished data.
- notes: LEAD: the first word at room_addr+4 (no $1a, no dereference) yields 59/80 for map $03 room (0,0), row 0 nearly exact — base RLE stream reachable that way, remaining ~21 cells are per-room overrides (loadRoomMetaTilesTemplated, bank00:255d, calls loadRoomMetaTilesRLE then patches). GROUND TRUTH IS NOW SELF-SERVICE: ffa --load-state <state> --wander --harvest collects real room grids automatically; no hand-made fixture needed. The blocker is reaching more template rooms — the lawnmower found only one, so extend it to enter buildings.


## game

### state-view — Read player/entities/room from WRAM by symbol
- status: re-verified
- deps: sm83-core, symbol-table
- evidence: scripts/check-state.sh replays two recorded sessions on the real ROM and asserts the state view against the running game. Fixture 1 (interior, map $01 room 4,7): 1 on-screen entity, 1/1 matched vs OAM. Fixture 2 (outdoors, map $00 room 6,6, HP 10/19): SIX on-screen entities — player plus five enemies in slots 7-11 (collision $91, speed 2) — 6/6 matched within 16px. Player slot 4 confirmed from the ROM (createPlayerObject 'ld C,$04', collision $c9). Gate refuses when the ROM is absent and when a fixture is truncated, and guards against a vacuous 0-on-screen pass.
- where: src/game/state.cpp, scripts/check-state.sh, tests/fixtures/ingame.log
- gap: 
- notes: Entity struct offsets (facing/speed/collision/Y/X/metasprite) now corroborated across 7 distinct objects of 3 kinds. Still unread: bytes 0b-15 of the struct, and the metasprite pointer is captured but not yet resolved to graphics (needs gfx-extract).

### native-overrides — Symbol-keyed native overrides (smooth movement, continuous camera)
- status: todo
- deps: hd2d-render
- evidence: 
- where: 
- gap: 
- notes: 


## render

### metatile-heights — Height/material per metatile for 3D extrusion
- status: todo
- deps: map-extract, dx-palettes
- evidence: 
- where: 
- gap: 
- notes: ~600 entries across 5 tilesets. Auto-derive from collision byte then hand-author. Unauthored metatiles render in a loud debug colour, never a silent default.

### hd2d-render — SDL3 GPU diorama renderer
- status: todo
- deps: state-view, metatile-heights, gfx-extract
- evidence: 
- where: 
- gap: 
- notes: 


## audio

### audio — GB APU synthesis from ROM channel programs
- status: todo
- deps: sm83-core
- evidence: 
- where: 
- gap: 
- notes: 

