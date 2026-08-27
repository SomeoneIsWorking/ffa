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

S005 — preserve the complete FFA map picture while solving one world-wide ordinal plateau graph;
use AoM as a provenance-preserving visual falsifier, not as unregistered runtime terrain.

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
The actual `(7,4)` Vulkan capture renders long source-textured inclines between globally ordered
plateaus instead of repeated wall cards or independent support towers. The supported ROM reports
293 directly owned facade cells out of 5,384 classified cliff/vine/slope picture cells; the rest
remain source artwork at the lowest adjacent plateau rather than receiving guessed facade ownership.

Gap: Native dialog/window presentation, audio, complete semantic coverage for every tileset, and
complete progression remain outside the demonstrated enhanced path.

### S005 — Derive and render faithful world terrain geometry

Evidence: `world/cliff_embedding` labels all horizontal regions across map `$00`, turns the 22
observed upper/lower relations into an acyclic partial order, and assigns minimal ordinal levels
0..4. Pictured facade depth is retained as a diagnostic, not treated as height: 20 of 22 relations
contradict that metric interpretation. Every transition keeps its complete source footprint and
interpolates once between its two plateau levels, so five pictured cliff rows make one long incline,
not five elevations. Tests reject cycles, orphan plateaus, and the exact direct-3 versus indirect-5
contradiction. Actual top-down/oblique Vulkan captures preserve the FFA picture and show no clear
holes or freestanding support towers. `compare_runtime_aom.py` composes trusted FFA source art, an
actual runtime capture, and exactly one AoM active-room mesh without feeding Vita data into runtime.

Gap: the ordinal ordering is demonstrated only for connected outdoor map `$00`; other maps remain
flat until their ordering graphs are evidenced. Actor traversal across the new visual inclines and
vine mount/dismount are not yet connected to enhanced movement. AoM room `M0000_07_04` is one broad
plateau while FFA `(7,4)` has three grass islands, so the current comparison can falsify a proposed
silhouette but cannot automatically score correspondence (issue 86). I024/I025 and the tall FFA
contour cache remain rejected because they mosaic incompatible AoM states or treat pictured depth as
metric height.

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
passed on 2026-08-27 for the ordinal-embedding product path: format and structure checks, every
Python instrument selftest, 26/26 CTest cases including the AoM runtime compositor, 16/16 application
selftests, and all first-party translation units under clang-tidy. A subsequent real Vulkan room
`(7,4)` render streamed 25/25 chunks, reported 22 profiled cells, and produced both oblique/top-down
captures plus the three-source AoM comparison.
