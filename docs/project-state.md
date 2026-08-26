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

S005 — preserve the complete FFA map picture as one connected world plane, then add shallow
tile-semantic voxel forms without interpreting projected cliff depth as geographic height.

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
room chunks from the decoded 256-room map. A normal launch loads no generated or committed terrain
height hypothesis; every chunk shares the source plane, and `room_patterns` adds shallow models and
only the first row of a cliff/vine contour as standing geometry. The `(7,4)` visual regression now
renders 25/25 chunks with 3 shallow contour objects instead of 20 repeated walls.

Gap: Native dialog/window presentation, audio, complete semantic coverage for every tileset, and
complete progression remain outside the demonstrated enhanced path.

### S005 — Derive and render faithful world terrain geometry

Evidence: the renderer lays every decoded FFA metatile on the shared map plane, preserving the
source picture and room seams. `room_patterns` identifies trees, bushes, fences, and contour starts;
projected cliff rows after the start stay flat source art. It consults the decoded north-neighbour
room at a seam instead of resetting the pattern per room. In the rejected `(7,4)` render, contour
depth produced giant walls, separated platforms, and holes; the corrected oblique and top-down
renders preserve the three grass contours, vine routes, and rock field with 3 shallow standing
objects. Terrain-layout parsing and the 15-component contour solver remain mutation-tested offline
diagnostics. AoM/Vita remains an offline visual falsifier and supplies no runtime geometry, height,
collision, material, or texture.

Gap: shallow semantics are currently proved visually only on map `$00` rooms `(7,4)` and `(5,6)`;
other tilesets and contour orientations need comparable evidence. The source picture does not
encode an absolute world height field, and vine traversal has no enhanced 3D mount/dismount path.
I024/I025 and the tall FFA contour cache are rejected for runtime acceptance because support closure
and projected depth both invented dominant geometry.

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
passed on 2026-08-27 for the source-plane product path: format and structure checks, every Python
instrument selftest, 25/25 CTest cases, 16/16 application selftests, and all first-party translation
units under clang-tidy. The default launcher then rendered room `(7,4)`, streamed 25/25 chunks, and
reported 3 shallow contour objects without loading terrain topology or Vita input.
