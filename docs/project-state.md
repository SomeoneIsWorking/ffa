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

S005 — retain the verified map-$00 room geometry while grounding materials and actor/traversal
projection without overstating maps that have not been independently validated.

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

Evidence: `app/connected_world`, `app/live_scene`, and the SDL_GPU renderer stream 25 FFA room chunks
or select one of 256 private AoM map-$00 room meshes by the active room identity.
The room camera frames the actual mesh bounds when no player anchor exists, and source-projected
supports use the same world anchor for actors and geometry.

Gap: The AoM triangle path currently uses neutral generated vertex colours rather than the SMDL's
materials/textures, and actor feet still use FFA traversal projection while the camera samples the
selected visual surface. Native dialog/window presentation, audio, maps beyond `$00`, and complete
progression remain outside the demonstrated enhanced path.

### S005 — Derive and render faithful world terrain geometry

Evidence: claims C095/C096 establish the map registration and FFA source-picture projection. I026
decodes 272/272 Vita M0000 meshes into 256/256 separate private room streams, validates them in C++,
and selects the active room through `app/live_scene`. AoM's room harness independently loaded only
`M0000_07_04` and placed its player at Y=330; the FFA runtime selected that same stream, sampled
Y=11 after normalization, and reproduced its U-shaped silhouette. The deliberately merged and
mosaicked variants showed the giant columns/plane and therefore demonstrated the opposite result.
I023/C094 remain the independent FFA-only contour check.

Gap: SMDL materials/UVs are not yet carried into the FFA renderer, so the exact triangles use neutral
vertex colours. Room streams are mutually exclusive AoM states; a simultaneously connected SMDL
mosaic is diagnostic and not faithful runtime composition. Actor/traversal projection, maps beyond
`$00`, and vine mount/dismount paths remain unverified. I024/I025 are distrusted for runtime
acceptance; sampled-floor supports remain prohibited because they invent box walls.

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

Evidence: `scripts/verify.py` runs clang-format, the structure ratchet, nine Python instrument
selftests, a Clang/Ninja build, 25 CTest cases, the application selftest, and clang-tidy. The combined
gate passed on 2026-08-27 after source/world terrain projection, sampled-support-cache refusal,
static mesh framing, room-owned private SMDL loading, active-surface camera sampling, and the Vita
diagnostic tools were verified together. The no-argument launcher then loaded 256 room streams,
initialized the enhanced Vulkan path, and ran 429 frames in a bounded smoke test.
