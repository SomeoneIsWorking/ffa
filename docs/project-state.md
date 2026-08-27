# Project state

This is the factual capability inventory. Goals describe intent, issues describe atomic work, the
codemap describes ownership, and the RE frontier describes evidence order; none replaces this table.

| ID | Capability | State | Dependencies | Goals |
| --- | --- | --- | --- | --- |
| S001 | Execute the original game through the embedded guest machine | partial | — | — |
| S002 | Decode and verify the complete ROM world data | partial | S001 | — |
| S003 | Reconstruct the DX colour presentation | partial | S001, S002 | — |
| S004 | Run enhanced gameplay in a connected HD-2D world | partial | S001, S002, S003, S005, S006 | — |
| S005 | Derive and render faithful world terrain geometry | partial | S002 | — |
| S006 | Present native actors and live UI state in the diorama | partial | S001, S003, S004 | — |
| S007 | Preserve gameplay flow and interaction beyond room rendering | partial | S001, S002 | — |
| S008 | Synthesize native audio from the guest APU programs | missing | S001 | — |
| S009 | Verify first-party structure, formatting, lint, build, tests, and instruments | verified | — | — |

## Current focus

S005 — preserve the complete FFA map picture while solving one world-wide plateau graph and
calibrating its metric heights against coordinate-locked AoM references without loading AoM at runtime.

## Capability details

### S001 — Execute the original game through the embedded guest machine

Evidence: `src/gb/`, the SameBoy integration, application selftests, and real 600-frame room renders
exercise the supported ROM through the guest machine.

Gap: Full-game behavioral parity is not established; the extraction and progression gaps below are
observable limits of what has been exercised.

### S002 — Decode and verify the complete ROM world data

Evidence: claims C006 and C053 record all 1,100 decoded rooms and the verified extraction boundary;
`tools/extract/world_census.py --selftest` and the extraction fixtures cover both room encodings.

Gap: Three visited-room cells still differ from static decoding, and most decoded rooms have not been
compared with a room loaded by the running guest.

### S003 — Reconstruct the DX colour presentation

Evidence: the running room and connected-map captures use the hash-verified DX patch path; claims
C058 and C059 record the ROM-derived palette selector mechanism.

Gap: Palette selector zero remains a sentinel problem in 109 rooms (issue 51), so complete coloured
world coverage is not verified.

### S004 — Run enhanced gameplay in a connected HD-2D world

Evidence: `app/connected_world`, `app/live_scene`, and the SDL_GPU renderer stream 25 FFA-derived
room chunks from the decoded 256-room map. `SceneAssets` derives one immutable map-$00
`CliffEmbedding` before room streaming, and every room view samples that shared world-space result.
The actual `(7,4)` Vulkan capture renders shifted horizontal caps over steep source-textured faces
instead of long walkable ramps, repeated wall cards, or independent support towers. The supported ROM reports
293 directly owned facade cells out of 5,384 classified cliff/vine/slope picture cells; the rest
remain source artwork at the lowest adjacent plateau rather than receiving guessed facade ownership.
The world owns and closes all 319 shared projected-profile disagreements once across room seams.

Gap: Native dialog/window presentation, audio, complete semantic coverage for every tileset, and
complete progression remain outside the demonstrated enhanced path.

### S005 — Derive and render faithful world terrain geometry

Evidence: `world/cliff_embedding` labels all horizontal regions across map `$00`, turns the 22
observed upper/lower relations into an acyclic partial order, and assigns minimal ordinal levels
0..4. Pictured facade depth is retained as a diagnostic, not treated as height. The shipping
`00.plateau-heights` table instead identifies every elevated global component by one FFA map-space
anchor and supplies metric heights 2..9. Load rejects incomplete, duplicate, misplaced, or
order-reversing anchors. Each directly owned transition keeps its complete source footprint and
interpolates once between its two plateau heights, then `world_z = source_z + height` turns that
source ribbon into a steep face and shifts constant-height cells into flat caps. Terrain, static
props, and `RoomMesh::project_guest` use that same transform. The 256/256-room
coordinate atlas locks FFA `(x,y)` to `M0000_xx_yy`; collision covers 13/15 components and exact
visual fallback resolves 15/15. All 14 elevated authored heights match the mapped medians. A real
Vulkan `(7,5)` render reports 14 calibrated plateaus and authored heights 0..9. The corrected
center-`(7,5)`, radius-one view retains exactly 9 room cells and 5,954 triangles, including the
northern island in `M0000_07_04` and the islands south of it in `_07_05`/`_07_06`.

Gap: the ordered/calibrated topology is demonstrated only for connected outdoor map `$00`; other maps remain
flat until their ordering graphs are evidenced. Vine mount/dismount still needs explicit 3D climb
paths beyond the native on-vine predicate. The AoM panel is a spatial composite
of successive streamed room states, not one simultaneous Vita framebuffer. I024/I025/I026
and the tall FFA contour cache remain rejected because they use the wrong comparison denominator,
independent unregistered views, or metric pictured depth.

### S006 — Present native actors and live UI state in the diorama

Evidence: the native actor, atlas, palette, checkpoint, and RmlUi tests pass in the 25-test CTest
suite; the renderer reconstructs actors from semantic guest state rather than OAM ownership guesses.

Gap: The original dialog/window tile layer is not presented in the diorama, and complete actor/effect
coverage across progression is not established.

### S007 — Preserve gameplay flow and interaction beyond room rendering

Evidence: enhanced edge crossings, guest collision checks, save/replay tooling, and deterministic
exploration operate through the guest machine and are covered by focused tests and claims C028/C046.

Gap: Autonomous exploration remains trapped by scripted progression pockets (issue 41), so complete
story, combat, menu, and world traversal are not verified.

### S008 — Synthesize native audio from the guest APU programs

Missing capability: no native audio subsystem exists; `docs/re-frontier.md` still lists APU
synthesis as an unimplemented step.

### S009 — Verify first-party structure, formatting, lint, build, tests, and instruments

Evidence: `scripts/verify.py` runs clang-format, the structure ratchet, Python instrument selftests,
a Clang/Ninja build, CTest, the application selftest, and clang-tidy. The most recent complete gate
passed on 2026-08-28 for the source-unprojected world geometry: format and structure checks, every
Python instrument selftest, 29/29 CTest cases including correspondence/height and continuous actor
projection coverage, 16/16 application selftests, and all configured first-party translation units
under clang-tidy. Real Vulkan rooms `(7,4)`, `(7,5)`, and `(3,3)` each streamed 25/25 chunks; the
supported map reports 14 calibrated plateaus, authored heights 0..9, and 319 projected seam closures.
