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
- status: todo
- deps: disasm-gate
- evidence: 
- where: 
- gap: 
- notes: 11-byte map headers (src/data/map/headers.asm), 6-byte metatiles (src/data/metatiles.asm)

### gfx-extract — Decode tilesets, sprite sheets, metasprite tables
- status: todo
- deps: disasm-gate
- evidence: 
- where: 
- gap: 
- notes: 

### dx-palettes — Locate and decode the GBC palette tables in the DX image
- status: todo
- deps: rom-provision
- evidence: 
- where: 
- gap: DX image is MBC5/1MiB with remapped banks; the palette tables have NOT been located yet
- notes: Real RE work on the patched image, not a lookup. Do not fabricate colours pending it.


## game

### state-view — Read player/entities/room from WRAM by symbol
- status: re-verified
- deps: sm83-core, symbol-table
- evidence: scripts/check-state.sh replays a recorded play session (tests/fixtures/ingame.log) on the real ROM and asserts the state view against the running game: map $01 room (4,7), HP 19/19, player = slot 4 with collision $c9, and the OAM cross-check matching 1/1 on-screen entity within 16px. Player slot confirmed from the ROM independently: createPlayerObject (bank01:5090) does 'ld C,$04' and creates with C=$c9. Gate validated against BOTH classes — exits 1 with 'VERIFIED NOTHING' when the ROM is absent, and fails loudly when the fixture is truncated so the replay diverges.
- where: src/game/state.cpp, scripts/check-state.sh, tests/fixtures/ingame.log
- gap: Verified on ONE room with ONE on-screen entity (the player). NPC/enemy slots, the metasprite pointer and the collision-flag meanings are still only read, not corroborated — they need a fixture with enemies in the room.
- notes: Corrected here: the player is slot 4, NOT slot 0. The earlier assumption came from reading the struct comment rather than the code.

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

