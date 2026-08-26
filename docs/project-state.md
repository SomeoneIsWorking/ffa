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
the map-$00 `(7,4)` diagnostic loaded the FFA-only terrain cache and rendered the connected view.

Gap: Native dialog/window presentation, audio, terrain beyond map `$00`, and complete progression
remain outside the demonstrated enhanced path.

### S005 — Derive and render faithful world terrain geometry

Evidence: claim C094 and instrument I023 record 5,358 facade cells, 15 horizontal components, 22
descent candidates, 15 selected shortest-path edges, and 15/15 components reaching the map-$00 base.
Room `(7,4)` independently derives the existing 10/6, 6/4, and 4/5 area/level pairs.
`tools/generate_ffa_world_terrain.py` packs 1,990 non-overridden quarter-cell voxels losslessly into
14 support polygons, and the running renderer loaded the private cache. Instrument I024 separately
builds a connected 9-room AoM/Vita visual mesh for comparison.

Gap: Only map `$00` has passed the overlay and independent-room validation. Longer non-selected
descent candidates are not equalities, and facade art alone does not prove vine mount/dismount paths;
those traversal links remain committed overlays.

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

Evidence: `scripts/verify.py` runs clang-format, the structure ratchet, six Python instrument
selftests, a Clang/Ninja build, 25 CTest cases, the application selftest, and clang-tidy. The combined
gate passed on 2026-08-26 after the contour and Vita connected-map tools were added.
