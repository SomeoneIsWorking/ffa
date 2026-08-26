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

S005 — extend the map-$00 contour result without overstating maps or traversal links that have not
been independently validated.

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

Evidence: `app/connected_world`, `app/live_scene`, and the SDL_GPU renderer stream 25 room chunks;
the map-$00 `(7,4)` diagnostic loaded the 272-cell Vita-backed private terrain cache as 229 validated
room views and rendered the connected view without opening the archive at runtime.

Gap: Native dialog/window presentation, audio, terrain beyond map `$00`, and complete progression
remain outside the demonstrated enhanced path.

### S005 — Derive and render faithful world terrain geometry

Evidence: claims C095/C096 establish the full-world registration and FFA source-picture projection.
The Vita M0000 census decodes 272/272 cells, normalizes them by 30 at identity X/Z, and crops the
appended south row. `generate_world_terrain.py --scope full` rasterizes 18,408 floor/ramp triangles
to 144,298 occupied quarter-cell voxels while preserving three exact FFA room topologies. Instrument
I025 compares the resulting private runtime terrain against 72,096 clipped collision triangles with
one shared View; the major massif layout aligns. The real renderer loaded 15,972 generated supports
as 229 room views and rendered a 25-room neighborhood. I023/C094 remain the independent FFA-only
check: 5,358 facades and 15/15 contour components, including room `(7,4)`'s 10/6, 6/4, 4/5 islands.

Gap: The private terrain is a quarter-cell collision approximation with visible residuals against
continuous AoM slopes and three intentionally preserved exact FFA rooms. FFA-only flood-fill recovers
only 155 elevated cap cells because passable ramps/gates connect terraces; a complete FFA-only height
solver is not established. Maps beyond `$00` and vine mount/dismount paths remain unverified.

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

Evidence: `scripts/verify.py` runs clang-format, the structure ratchet, eight Python instrument
selftests, a Clang/Ninja build, 25 CTest cases, the application selftest, and clang-tidy. The combined
gate passed on 2026-08-26 after the full-world registration, private-cache comparison, and
complete-map Vita clipping tools were added.
