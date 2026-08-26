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

S005 — derive the map-$00 height field from FFA evidence while keeping Vita strictly outside the
product as a visual comparison oracle.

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
room chunks. The default launcher regenerates the private map-$00 FFA topology before play. The room
camera frames the actual FFA mesh bounds when no player anchor exists, and
source-projected supports use the same FFA-owned world anchor for actors and geometry.

Gap: The complete FFA world height field is not yet derived. Native dialog/window presentation,
audio, terrain beyond the evidenced map-$00 subset, and complete progression remain outside the
demonstrated enhanced path.

### S005 — Derive and render faithful world terrain geometry

Evidence: C096 establishes FFA's source-picture projection
`world_z = source_z + level`, while C097 records the generated product provenance/denominators. The
committed map-$00 topology and I023/C094 independently recover
room `(7,4)`'s three disconnected FFA-shaped platforms. The FFA-only generator scans 256/256 rooms,
reaches 15/15 contour components, emits 14 additional cap polygons plus 230 source facade cells in
90 room strips, and the running loader builds 19 terrain chunks from the provenance-specific cache.
Room `(7,4)` emits 50 backdrop cells, three ledge lips, and zero generic support closures. The
AoM/Vita harness remains an offline visual falsifier; none of its geometry, collision, materials, or
heights is loaded by the product.

Gap: FFA does not expose an absolute height table, and passably connected terraces still collapse
into the base. The derived set contains geometry in 19/256 map-$00 room chunks, not a proven height
for every room. The complete map-$00 topology, maps beyond `$00`, and
vine mount/dismount paths remain unverified. I024/I025 are distrusted for runtime acceptance;
Vita-derived meshes and sampled-floor supports are reference-only because using either as product
input violates source ownership and the latter also invents box walls.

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
a Clang/Ninja build, CTest, the application selftest, and clang-tidy. The complete combined gate
passed on 2026-08-27: all format and structure checks, all Python instrument selftests, 25/25 CTest
cases, 16/16 application selftests, and all first-party translation units under clang-tidy. A
deterministic default-launcher replay then loaded 19 FFA-derived terrain chunks and streamed 25/25
visible connected-world chunks in room `(7,4)` without any Vita input.
