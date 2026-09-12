# Project state

This is the factual capability inventory. Goals describe intent, issues describe atomic work, the
codemap describes ownership, and the RE frontier describes evidence order; none replaces this table.

## Comparison baseline

The baseline is the original Final Fantasy Adventure experience executed through SameBoy: a
160×144 Game Boy/DX guest session with its source-timed menus, room-local 2D traversal, and
guest-generated audio. The native LÖVE2D session is the sole product under comparison; the
existing Godot source is frozen archival provenance and is not a product or comparison runtime. Each state item
below names the independently observable capability it adds or preserves over that baseline.

## Platform applicability

Linux, macOS, and Windows are applicable desktop targets for the native LÖVE2D product and its C++
oracle. Android is currently inapplicable: this repository has no Android package, Activity/SAF
setup flow, touch-control layer, or Android performance target. Android becomes applicable only when
the native product declares and implements that shipping path.

| ID | Capability | State | Dependencies | Goals |
| --- | --- | --- | --- | --- |
| S001 | Execute the original game through the embedded guest machine | partial | — | — |
| S002 | Decode and verify the complete ROM world data | partial | S001 | — |
| S003 | Reconstruct the DX colour presentation | partial | S001, S002 | — |
| S004 | Run enhanced gameplay in a connected HD-2D world | partial | S001, S002, S003, S005, S006 | — |
| S005 | Derive and render faithful world terrain geometry | partial | S002 | — |
| S006 | Present native actors and live UI state in the diorama | partial | S001, S003, S004 | — |
| S007 | Preserve gameplay flow and interaction beyond room rendering | partial | S001, S002 | — |
| S008 | Synthesize native audio from the guest APU programs | partial | S001 | — |
| S009 | Verify first-party structure, formatting, lint, build, tests, and instruments | verified | — | — |
| S010 | Run a native simulation faithful to FFA's game feel and rules | partial | S001, S002 | G001 |
| S011 | Import and query the complete corresponding AoM world geometry and collision | partial | — | G001 |
| S012 | Present the native remake with FFA-derived art and UI | partial | S010, S011, S003 | G001 |
| S013 | Use a hand-authored reference colour grade in the native renderer | verified | S012 | G001 |
| S014 | Resolve the FFA-evidenced first native attack hit | partial | S010 | G001 |
| S015 | Inspect and hand-tune the authored voxel world | partial | S010, S011 | G001 |
| S016 | Initialize the native FFA session from authored voxels and supplied FFA assets | partial | S010, S015 | G001 |
| S017 | Run the source-preserving LÖVE2D native product slice | partial | S010, S015 | G001 |

## Current focus

S017 — make the LÖVE2D native session the usable product path while porting the remaining FFA rules,
actors, progression, and world coverage. Only the maintained LÖVE fork is used for product runs and
windowless tests. The C++/SameBoy path remains an explicit development oracle;
the former guest-state-to-inferred-terrain path is evidence, not the target runtime boundary.

## Capability details

### S001 — Execute the original game through the embedded guest machine

Evidence: `src/gb/`, the SameBoy integration, application selftests, and real 600-frame room renders
exercise the supported ROM through the guest machine.

Gap: Full-game behavioral parity is not established; the extraction and progression gaps below are
observable limits of what has been exercised.

### S002 — Decode and verify the complete ROM world data

Evidence: claims C006 and C053 record all 1,100 decoded rooms and the verified extraction boundary;
`tools/extract/world_census.py --selftest` and the extraction fixtures cover both room encodings.

Gap: One visited-room cell still differs from static decoding because the running script rewrites it;
most decoded rooms have not been compared with a room loaded by the running guest.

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

Gap: Complete actor/effect coverage across progression is not established, and the in-session menu plus
unported source screens still use authored geometry. The Godot message, status-infliction, and level-up
overlays now draw bank02 `drawWindow`'s exact `$77-$7f` frame tiles at the inclusive `windowData`
dimensions. They share the corrected bank-$08 font mapping in which the first 16 tiles are icons and
character tile `$30` begins at decoded index 16. The live HUD renders the source 16x3 status-bar tile
block, source-positioned HP/mana/money, and the exact `$f8-$fe` empty/partial/full/cap Will tiles.
The message and level-up fanfare boundaries also reproduce bank02:`$6720-$6737`: source player Y
below the lower dialog's tile row keeps it at row 10, while player pixel Y `$50` or later relocates
dialog types `$06` and `$21` to row zero.
Dialog `$06`, status `$20`, and level-up recovery dialog `$21` now share the source call sequence:
one setup tick, one top-to-bottom draw per outer row, close setup, then top-to-bottom restoration that
leaves the lower suffix visible. Dialog `$21` completes all eight row draws before its `$96`-tick
fanfare hold only after three content ticks, restores all eight rows, and remains over the live
world instead of fabricating a fullscreen backdrop. The subsequent fullscreen route opens
`$12/$13/$14/$1a/$15` in source-table order and prints their configured 4/1/5/2/1 content items one
per fixed tick. It increments level only after the `$15` input, gates `$17`'s two content ticks
separately before `$18`'s four, opens/restores `$19` after its two Yes/No entries, and redraws the
five status panes before final dismissal. Instrument I037 drives the byte-identical guest and the
Godot reference scene through the same bounded Power route and matches all 160 ordered presentation
and state events, including the four-item status-preview refresh before confirmation. The native
level-up music switch/restore is source-backed in the production session; exact guest PCM timing
remains part of S008's acoustic-comparison gap.

### S007 — Preserve gameplay flow and interaction beyond room rendering

Evidence: enhanced edge crossings, guest collision checks, save/replay tooling, and deterministic
exploration operate through the guest machine and are covered by focused tests and claims C028/C046.

Gap: Autonomous exploration remains trapped by scripted progression pockets (issue 41), so complete
story, combat, menu, and world traversal are not verified.

### S008 — Synthesize native audio from the guest APU programs

Evidence: `godot/audio` now owns the shipping audio boundary. Provisioning decodes all 37 one-based
bank-$0f SFX programs into address-free channel-1/channel-4 register events, finite programs render
through native DMG pulse/sweep/envelope/noise formulas, and status infliction plays request `$06`
through a Godot `AudioStreamPlayer` as 16,000 samples at 48 kHz. Instrument I043 runs the supplied
byte-identical guest sound engine only out of process and matches all 178 event ticks, duration bytes,
register bytes, terminations, and loop spans exactly against the shipping decoder (claim C131).
Provisioning also converts all 30 one-based three-track music programs into bounded address-free
control-flow graphs with decoded volume/vibrato envelopes and 16-byte wave patterns. The native
sequencer executes source tempo, unconditional double-step, note, loop-counter, conditional,
envelope, vibrato, pan, and wave-load semantics; I044 matches 1,042,955 ordered writes across
649,606 lifecycle-traced guest frames (up to 30,000 frames per request), including finite ends and
repeated output cycles (claim C132). Those writes now stream through shared native DMG
pulse/wave oscillators with source stereo pan and chunk-independent cadence. The production level-up
route switches an evidenced `$07` request to `$1c` and restores `$07`; Moogle/ordinary status routes
stream temporary `$12`/`$1e`, the final lower-status clear restores the persistent selection, and
finite SFX release their temporary channel-1 suppression. Native `sSET_MUSIC` request 0..30 owns
persistent selection; schema v5 round-trips that request and any active temporary status track
(claims C116/C133). The stateful SFX owner streams decoded source loops without a truncation budget,
retains exact event/oscillator state across buffer boundaries, and ends one when a later source SFX
replaces it (claim C131). The native New Game boundary now applies source `script_0003`'s opening
`sSET_MUSIC 1` after startup confirmation; loaded saves retain their persisted audio request.

Gap: room entry now supplies `sSET_MUSIC` commands to the LÖVE semantic event sink, but no room music
is audible yet. Seventeen requests remain active observations at the 30,000-frame bound rather than proofs
of a complete global cycle; no selected request reaches the source halt path. PCM output follows
native DMG formulas but has not yet been compared acoustically with the guest.

### S009 — Verify first-party structure, formatting, lint, build, tests, and instruments

Evidence: the active `scripts/verify.py` runs clang-format, the C++ structure ratchet, Python
instrument selftests, the LÖVE Lua suite and maintained-fork windowless engine smoke, a Clang/Ninja
oracle build, CTest, the application selftest, and clang-tidy. Its 2026-09-12 combined run passed
73/73 CTest cases and the fork-only checks without invoking Godot. A real-ROM launch through
`bootstrap.py -- --headless --engine-smoke` also exited zero with invalid SDL video/audio drivers
and no display. Godot-specific runners and live Godot differentials are no longer in the active gate.
The historical 2026-09-05 gate passed after the native New Game opening-music milestone: format; the 445-file
structure check with the Godot session at its 757-line ratchet; every Python instrument selftest; the
Godot editor load and all 88 configured Godot self-tests, including the
five-check SFX decoder, seven-check native DMG/streaming synthesizer, six-check music decoder, and five-check
music sequencer and five-check streaming music synthesizer discriminators, the shared exact
setup/open/close row discriminator, dialog `$21`'s frame and three content boundaries, all 191
fullscreen level-up sequence checks, all 44 level-up state checks, eleven combat-input checks,
five dedicated real-ROM production level-up checks, five persistent-music/save checks, thirteen
asset-cache checks, ten real-scene player-status-presentation checks, 119 general real-ROM session
checks, and twelve production-scene startup checks plus eighteen real-ROM status-infliction checks;
the exact 84-byte/scalar new-game, 480-case/36,992-tick NPC-action,
eight-case player-shield-contact, 160-event level-up lifecycle, 37-request/178-event SFX-register,
and 30-request/649,606-frame/1,042,955-write music-register lifecycle oracles with mutations rejected; 69/69
CTest cases; 16/16 application selftests; the state-driven `--autopilot` probe reaches both
source name-entry pages and a settled map $01 room in a 12,000-frame run; and all 64
configured first-party translation units under aggregate clang-tidy. The SameBoy LCD-line hook can
serialize a bounded contiguous scanout with registers,
VRAM, OAM, and palette RAM; `tools/extract/check_ppu_capture.py` rejects malformed or undersized
captures, replays captured BG/window rows against the framebuffer, and its selftest mutates both
the header, line denominator, and sprite compositor. Its DMG replay now covers colour-zero
transparency, OBP mapping, OAM ordering, flips, 8x16 tiles, and behind-background priority. The real
ingame frame-330 transition (hardware SCY `$07`) compares all 23,040 pixels with zero differences,
and the enemies fixture does the same at frame 14,495. `tools/check_bootstrap.py` separately exercises
normal and interrupted child returns
through the shipping launcher helper. The zero-argument launcher reaches the maintained-fork LÖVE
product; an exact PTY Ctrl-C exits 130 without a Python traceback or residual project process, and
implicit unknown-option passthrough cannot turn a removed or mistyped launcher mode into an accidental
game launch. The historical 2026-09-05 Godot launcher result is retained only as provenance, not as
current product evidence.

Gap: the local verifier is comprehensive, but hosted CI workflows for the applicable Linux, macOS,
and Windows desktop targets have not yet been implemented. Android remains explicitly inapplicable
until this project declares an Android package and runtime path.

### S010 — Run a native simulation faithful to FFA's game feel and rules

Evidence: `game/native_simulation` is independent of `ffa_gb` and owns native player position,
facing, walking state, and tick count. Claim C105 records a live oracle trace and byte-identical
branch evidence for the exact one-pixel-per-tick movement cadence and right/left/up/down priority.
`app/native_world_navigation` applies those ticks to the native geometry contract using the source
game's floor/wall masks and 30-unit step-height rule; `app/native_game_session` is the one state
owner. The focused production-interface tests cover successful, blocked, idle,
simultaneous-direction, changing-floor, and wall steps. The authored-world tests additionally
cover map bounds, elevated support selection, climb projection, and a real hand-authored spawn.

`app/player_input` now owns the physical keyboard/gamepad contract shared by the oracle and native
window, and `app/native_world_window` advances `NativeGameSession` once per shared 59.7275 Hz DMG
frame. `app/native_authored_world` loads checked-in terrain, scenes, and models plus the FFA ROM's
decoded room art; it does not open the AoM cache or archive. A base-ROM-only run with the optional
DX patch absent started at a hand-authored lower-east support in map `$00` room `(7,5)`, rendered
its elevated neighborhood, and projected the player's source coordinate onto the authored support.

Gap: retained Godot source is migration provenance only; the C++/SameBoy guest remains the
development oracle and LÖVE2D is not yet feature-complete. Native item and spell effects outside the ported Cure/Heal/status/Crystal/stat-buff/Mute/Sleep and offensive Fire/Ice/Lit/Nuke/spell-book attack paths, projectile families outside the source-backed enemy `$60` melee, `$62` cardinal, and `$72` free-direction types, room events, and FFA's evidenced occasional zero/catch-up logic
ticks remain missing. The decoded death-chest family now reaches production dynamic chest conversion and
clear-delimited dialog-page acknowledgement through the generic source collision path. Active NPC Mute/Sleep
timers now project to an NPC-billboard indicator and clear visually on expiry without mutating retained source
status bits; instrument I041 matches all four source spell/item routes and behavior gates against the live guest.
The native controller
also applies bank00:`$36c2-$36cf`'s five-fixed-tick source text delay before each glyph and exposes the
acknowledgement prompt only after the page completes. Dialog `$06` now blocks the script through
bank02's setup-plus-eight-row open and close sequences, with close restoring rows from the top rather
than dropping the lower edge (issue #136). Issue 89 records why live guest state is not used as a bridge.
The native HUD projects Will through bank02:`$65fa-$6655`'s 20-tile, four-charge-per-fill-cell bar rather
than a standalone numeric value.

### S013 — Use a hand-authored reference colour grade in the native renderer

Evidence: `app/native_reference_palette` supplies eight four-colour banks for the native world and
player presentation. The default `ffa-native-world` path uses the authorial grade; `--colors dmg`
selects the established grayscale presentation. Both modes run with only the base FFA ROM, and the
native path bypasses the DX decoder entirely. The six-check palette seam test and two base-ROM-only
Vulkan renders show distinct authorial and DMG outputs.

Gap: the authorial grade is a visual reference judgement, not a claim of byte-faithful DX palette
reconstruction. The embedded oracle's independently verified DX path remains separate.

### S014 — Resolve the FFA-evidenced first native attack hit

Evidence: `game/native_combat` reproduces the evidenced player/friendly attack classes, six
attackable target classes, strict 16-source-pixel broad phase, inclusive attack range, self-skip,
object-ID scan order 7–19, and first-hit behavior. `game/native_attack` additionally reproduces
the newly-pressed A/B input gate, active-attack/Moog suppression, attack state `$02`, and the
dispatcher return transition. The two production seams have 30 passing checks and use the shared
1/16-cell world scale. The Godot reference resolver additionally ports `npcTestShield`'s stat-row
bit `$40`, target-to-interactor dominant-axis/exact-diagonal/same-position direction result, live target facing overlap,
and pre-RNG block order (claim C125); the real-ROM session proves a forced semantic shield-facing hit
clears pending damage without advancing native RNG (issue #121).

Gap: the C++ seam remains a collision-only oracle library. The LÖVE2D resolver has physical damage,
elemental modifiers, randomness, deferred application, and directional shields, but the authored
roster has no naturally shielded enemy yet and no live guest-vs-native NPC-shield differential exists.

### S015 — Inspect and hand-tune the authored voxel world

Evidence: `project.godot` opens `godot/main.tscn`; `godot/world/authored_world_topology.gd` loads the
map-wide support contours, room terrain sources, authored native spawn, and twenty-one room-local climb
records promoted into global map coordinates, while `godot/world/authored_world_navigation.gd`
requires same-floor one-voxel transitions or an authored climb corridor and rejects arbitrary height
snaps. `godot/world/voxel_world_preview.gd` feeds that owner to the live player floor query.
`godot/world/voxel_world_preview.gd` emits top/edge/support surfaces at `1.0 / 16.0` world-unit spacing;
`godot/world/authored_voxel_props.gd` emits exposed faces from the eight placements in
`data/diorama/native-props.txt` using the same voxel size;
`godot/world/authored_voxel_prop_collision.gd` indexes those same occupied voxels for solid
horizontal step rejection;
`godot/editor/terrain_authoring_dock.gd` exposes each 10x8 room height grid and saves edits through
`godot/world/terrain_document.gd` back to the existing `.terrain` files. The inspection overlay
provides a bounded 10×8 cell/lattice view for the same source documents. Godot 4.6.2 headless
project and editor loads complete without script parse errors. The topology self-test covers the
forty-eight-room map-$00 region, support seams, source projection, spawn parsing, positive voxel output,
parsed climb records, elevation-aware movement, and the connected walkable-cell census.

Gap: the editor preview itself intentionally does not load FFA ROM art, actors, or simulation; the
authored prop collision owner currently covers only horizontal feet-column obstruction, while
prop interaction, vertical clearance, climb/topology editing, and elevation-aware reachability
remain unimplemented;
the separate native scene owns that initialization. A repository-root Godot scan can still encounter
pre-existing malformed diagnostic assets under ignored legacy/reference directories; those are outside
the Godot authoring surface and must not become runtime inputs.

### S016 — Initialize the native FFA session from authored voxels and supplied FFA assets

Evidence: `godot/game.tscn` composes the authored voxel preview, eight placed volumetric landmarks,
the authored prop collision query, player and data-driven NPC billboards, follow camera, HUD, and
the process-held native session beneath `godot/app/native_game_shell.gd`. The shell composes
`native_startup_menu.gd` and `native_startup_overlay.gd`, inspects exactly two envelopes through
`native_save_store.gd`, and keeps the session at tick zero until New Game or a valid load is selected
and all held input is released. When discovery fails, `native_rom_setup_overlay.gd` accepts a direct
ROM or ZIP; `ffa_rom_source.gd` bounds the archive, requires exactly one SHA-1-matching image,
transactionally stores ZIP content in private user storage, persists the selection, and the shell
reloads the scene without moving that policy into the session (issue #122). `godot/world/authored_world_topology.gd` supplies the authored
spawn and support projection used by the session. `godot/assets/ffa_rom_source.gd` validates the supplied base image
by size and SHA-1; `godot/assets/ffa_private_file_store.gd` owns transactional replacement for
the import, selection, and asset-cache bytes; and `godot/assets/ffa_asset_cache.gd` provisions or
loads a versioned, checksummed bundle keyed by that SHA-1 and the source-reachable NPC definition set. Its
thirteen-case real-ROM self-test proves all sixteen normal/Moogle player poses and Moogle's complete
`$9c-$b3` source-tile range, rejects a checksum-valid out-of-range pose set, restores the canonical
bundle, reloads it without source bytes, rejects wrong actor sets,
non-numeric IDs, stale schema, outer/payload checksum corruption, and a malformed envelope, and proves automatic
rebuild; `./run.sh --provision` exposes the same production path without launching (instrument I036,
issue #126). The session has no raw-ROM member. `godot/assets/ffa_player_decoder.gd`, `godot/assets/ffa_npc_decoder.gd`,
`godot/app/player_billboard.gd`, `godot/app/npc_billboard.gd`, `godot/app/native_room_npc_lifecycle.gd`, and `godot/app/native_npc_roster.gd` decode, activate, bind, and present FFA actors during
scene initialization. `godot/assets/ffa_attack_frame_decoder.gd` decodes the evidenced sword header,
all 16 directional stream pointers, and signed source-offset records; `godot/game/active_attack.gd`
runs the FFA normal or full-Will special holding/standing sword stream selected from the Will-bar
state and held direction at its four-logic-tick speed, while `godot/game/combat_resolver.gd`
resolves the first target and `godot/game/target_state.gd` applies marked deferred damage on the
ported NPC timer, removing a dead target from the native session. `godot/game/player_state.gd` and
`godot/game/fixed_step_driver.gd` provide guest-independent movement and measured cadence;
`godot/game/target_state.gd` preserves the separate NPC runtime/stat fields and applies caller-
supplied deferred damage; `godot/game/player_vitals.gd` preserves the separate player current/max
HP fields and saturating subtraction. `godot/game/weapon_damage_resolver.gd` resolves the bounded
physical weapon calculation into a queued damage scalar using explicit AP, defense, element,
charge, and RNG inputs.
The combat resolver also consumes each target's decoded shield bit and live direction, reproducing
FFA's target-to-interactor dominant-axis, exact-diagonal, and same-position collision direction before branching ahead
of elemental/damage RNG; a blocked production hit leaves pending damage and RNG unchanged (claim C125).
`godot/game/will_charge.gd` reproduces the `$96` subpoint accumulator, `$40` cap, and attack-time
consumption; `godot/game/ffa_random.gd` owns the ROM-table byte transition without embedding table
bytes. `godot/game/new_game_state.gd` owns the deterministic fields written by
`initTimerIDsNamesAndScriptFlags` and `initStartingStatsAndTimers`: sixteen clear script-flag bytes,
HP 19/19, MP 6/6, all four stats at 2, empty carried inventories,
the directly equipped Broad Sword/Bronze Helm/Bronze Armor/Bronze Shield, AP/DP 6/6, level 1,
XP 0, next-XP 16, money 50, status 0, and Will 1. The original title path has no single fixed RNG
seed because it sources the pair from save-integrity register results and advances it every VBlank;
the native session therefore names its deterministic zero-pair as adapted host policy rather than
claiming byte parity.
The room lifecycle maps the player's authored position back to map-$00 room coordinates, evaluates
source script flags, clears/rebuilds the one shared runtime roster on a room transition or durable-
state restore, and leaves a nonmatching source room empty without consuming RNG. `sIF_FLAG` high-bit
conditions require the named flag to be clear, so the cleared new-game `(7,5)` `$87` condition is
active. The real-scene session test covers that source-active roster through combat, status, save
reconstruction, projectiles, and contact.
`godot/game/enemy_contact_damage.gd` ports the player-side eight-pixel planar contact predicate,
the `$3c` damaged timer, and `playerHit`'s defense-plus-random arithmetic; player total DP is
derived by the canonical new-game owner from Stamina plus equipped helm/armor. The real-ROM session self-test walks
the player to the authored Rabite and verifies that production contact damage reduces native HP.
`godot/game/player_shield_block.gd` composes the shared collision-direction owner with the live player
facing and equipped shield mask: contact requires shared bit `$80`, while projectiles require any
element overlap. Real-ROM production checks prove the Bronze Shield blocks frontal Rabite contact and
a matching projectile without changing HP or advancing RNG; the projectile is consumed by its hit event
(claim C125). The resolved contact path additionally applies both target timers, collision class `$b1`,
the speed-scaled authored-floor push, target object direction, and player direction bit `$40` through
the player/actor/roster owners. Instrument I035 proves all four directions and both boundary outcomes
8/8 exact against the byte-identical guest and rejects a mutation (claim C126). Actor roster creation
now rejects authored Y/floor disagreement; object 7's stale height was corrected before the production
reaction test could silently drop it three world units (issue #125).
`ffa_npc_decoder.gd` also decodes the shared 30-row NPC behavior table and each authored actor's
source NPC_DATA row. The real-ROM session self-test instantiates three Rabites, one Goblin, one
Jellyfish, and one Swampman and verifies their native actor records, stat-row movement speeds,
behavior selectors, and billboard markers. `npc_billboard.gd` applies source OAM X-flip per decoded
8×8 tile while retaining the metasprite table's tile order. `godot/assets/ffa_projectile_decoder.gd` decodes the Rabite's real stats-selected type `$00` from
the supplied ROM during setup and retains each null-terminated source pattern; `godot/game/npc_projectile.gd`
ports the enemy `$62` cardinal, `$72` aimed free-direction, and `$60` owner-relative melee movement,
including decoded vector/speed cadence, size-range collision, and authored-floor blocking;
`godot/app/native_npc_projectile_roster.gd` preserves FFA's three projectile slots and
`godot/game/enemy_projectile_damage.gd` applies elemental reduction before the shared `playerHit`
owner. The real-ROM session self-test forces action `$02` and verifies projectile hit damage.
`godot/game/ffa_player_combat_inputs.gd` derives current weapon AP/element/bonus masks, shield block
elements, helm/armor DP, the evidenced main-state 3/4 AP adjustment, and FFA's armor-only elemental resistance from the
decoded equipment definitions. Category-routed menu selection, stat changes, initialization, and
load all refresh this one projection; Silver armor reduces production projectile power 12 to 9
(claim C123). The initial loadout comes from the canonical new-game owner. Instrument
I034 rebuilds the disassembly byte-identically, poisons both guest inventory ranges and all sixteen
script-flag bytes, invokes bank00:`$2f88` then bank02:`$6e25` in SameBoy, and compares 84/84
inventory/equipped bytes, all flags, and every scalar against the production Godot projection; its
live set-flag mutation is rejected (claim C115).
`godot/assets/ffa_item_decoder.gd` copies the bounded bank-02 item, spell, and equipment records
during setup; `godot/game/inventory.gd` owns the native sixteen-item/eight-spell/twelve-equipment
state, spell IDs `$01..$08`, unified item IDs `$09..$41`, bit-7 multi-use markers, usage amounts,
non-compacting removal, category-validated equipped gear, and selected item/magic state.
`godot/game/item_effects.gd`
ports the decoded Cure-family HP/MP field mapping and Crystal item `$32` dispatch. The adapted C-key
session path consumes a multi-use Cure item and applies its HP result through `player_vitals.gd`, or
consumes Crystal and fills `will_charge.gd` to `$40` without resetting its separate subpoint
(claim C119). Instrument I039 matches that effect 4/4 against the live supplied ROM across three
charge/subpoint states and an adjacent no-effect control; its scope excludes guest inventory timing
and native HUD scheduling. `player_stat_buff.gd` owns items `$34-$37`'s one-active four-stat backup, decoded
nibbles, `$63` cap, `$258 + 10 * Will charge` timer, save-time base-stat projection, expiry/level-up restore,
and transient load reset. Instrument I040 matches all four decoded records, boosted/capped results,
durations, active-replacement refusal, 123-byte guest save boundary, and clear/restore against the native
owners (claim C120); `player_mana.gd` owns the corresponding bounded MP state. `godot/game/spell_effects.gd` ports Cure spell `$01`'s
decoded mana cost, random/Wisdom/Will HP formula, and Will consumption, plus Heal spell `$02`'s
decoded mana cost and clearable-status operation, through the same native owners. `npc_status_effects.gd`
ports Mute/Sleep spells `$03/$04` and items `$13/$14`: independent `offset-$b + 16 * Will` timers,
immunity-filtered NPC bits, exact selected-action gates, pause/expiry, and transient load reset (claim C121).
Instrument I041 matches all four supplied-ROM routes, the complete eight-slot vulnerability scan,
timer replacement, five-action suppression matrices, and retained-bit expiry against those native owners.
`godot/game/player_status.gd`
owns the persistent poison/dark/stone/moogle/Fuji bit field, FFA's successful-hit second-roll
infliction mask, five 480-tick lifetimes, and the periodic Poison/Fuji deltas; status-item masks are
decoded from the FFA records and applied through that owner. `godot/game/player_status_runtime.gd`
composes those flags with the authoritative RNG, vitals, and derived-combat owners.
`godot/game/player_status_infliction.gd` separately owns `giveStatusEffect`'s one-bit-per-frame
Moogle-to-Poison label scan, fresh-button dismissal, and deferred application while
`godot/game/ffa_window_transition.gd` owns the shared exact setup-plus-row open/close sequence;
the app controller pauses the production session, applies the pending status only after close, and
plays source SFX `$06` through the native audio owner while retaining Moogle/ordinary music requests
`$12/$1e` for the still-missing music sequencer (issues #135/#139). In particular,
Moogle exposes zero total DP while retaining the latest equipment-derived base DP; equipment changes
while transformed update that base, and item clearing, natural expiry, and snapshot reconstruction
all restore or reapply the projection through the same boundary (claim C127). I042 matches that live
guest DP transaction and the adjacent controlled input routes. The same runtime
projects Moogle into the normal A/B equipped-action gate while leaving the following directional
movement branch available, and the production session passes the live status into that existing
player rule (claim C128). `godot/assets/ffa_player_decoder.gd` provisions all normal/Moogle direction/step poses into the
private schema-v2 cache, and `godot/app/player_billboard.gd` selects them from live player/status
state. Infliction swaps to the decoded Moogle texture and cure restores the cached normal texture
without retaining source bytes (claim C129). The same live-status presentation boundary preserves
Stone movement and its ordinary walking/standing phase: I042 proves the apparent source C-bit clear
does not survive into any of the eight final Stone animation indices (claim C130). It also consumes the live Dark bit, selecting
prebuilt normal/Moogle textures whose visible source indices follow OBP1 `$bf`, then restores the
cached normal palette when Dark clears without ROM access or another decode (issue #133).
`godot/app/dark_world_presentation.gd` separately adapts source BGP `$3f` to the authored world by
retaining its evidenced one-in-four light fraction across the scene background, ambient energy, and
sun, restoring all authored values when Dark clears (issue #134).
`godot/game/native_menu.gd` owns the adapted M/Z/X item,
magic, and category-routed equipment selection pages; opening it pauses native simulation and the overlay only
presents that state. Native save schema v5 persists all four player stats and persistent/temporary
music requests but excludes derived combat
projections plus the transient RNG, Will gauge, main-state byte, NPC records, and projectile records identified by claim C116; the
transactional controller rejects superseded envelopes. The real-ROM session self-test verifies all
three table counts, the copied Cure record,
canonical empty inventories and equipped loadout, event-granted Cure/status-item/Crystal/Nectar/Silence/Heal/Sleep input, and the
status/RNG boundaries after the source bytes are released.
`godot/game/progression_state.gd` owns level, capped experience, money, and 128 script flags;
`godot/assets/ffa_progression_decoder.gd` copies 101/101 indexed thresholds and all four growth rows
from the validated ROM, and `godot/game/level_up_state.gd` owns main-state gating, the
post-status/pre-choice level increment, confirmation, 99 stat/level caps, HP/MP formulas, and full
recovery; `level_up_window_sequence.gd` owns the ordered source frame lifecycle (claim C117). The
drawing-only level-up overlay pauses the production session; its dedicated XP-16 Power-path regression
reaches level 2, next XP 44, stats 3/4/2/3, AP 8, DP 7, HP 19, and MP 6 without a player tick.
Reward-class NPC deaths now apply the stat row's XP and gold through `npc_death_rewards.gd`, with
independent `base + ((base * random) >> 11)` bonuses, saturated writes, the following low-three-bit
chest roll, and one dispatch per runtime object (claim C118). A production Rabite death awards 1 XP
and 2 gold; later inactive ticks cannot repeat that object's transaction. Instrument I038 compares
4/4 live Chibidevil guest/production transactions exactly, including normal and saturated rewards,
drop miss, matching-slot and unmatched slot-zero chest selection, all five reward/spawn RNG results,
source object/runtime-slot reuse, chest initialization, script slot, nearest tile, and final RNG state.
The pure conversion suffix
now scans exactly three supplied current spawn types, selects the first matching slot or source's
slot-zero fallback, rejects a zero chest-script index, and returns chest actor `$0c..$0e`, the
matching open-script slot, and nearest-tile position (claim C122). The production room lifecycle
supplies those retained source spawn types, and the native session reaches its interactive chest
runtime through the generic `$80` source collision path. The private asset bundle preserves all 256
map-$00 room-entry script references plus guarded `sSET_NPC_TYPES`
prefixes, including rooms 07,05 (`script_0040`, table 0) and 09,06 (`script_0043`, table 1); these
are candidates rather than asserted active selections until a room activation owns FFA script flags.
It also caches every source NPC definition reachable through those candidates' `sSPAWN_NPC` columns,
separately from the representative authored roster, so a future room actor owner has no missing
immutable definition or stat row.
Each cached NPC spawn column also preserves its source min/max count, fixed location prefix, and
`$80,$80` random-placement sentinel, without substituting the representative actor roster.
`FfaNativeRoomNpcContext` evaluates those cached candidates through the shared durable flag owner,
so a nonmatching room consumes no random values and exposes no room types. The selected columns now
execute in `FfaNativeRoomSpawnTransaction` with source count/location/RNG ordering, and
`FfaNativeNpcRoster.create_room` binds resulting actors to exactly one room through the shared
`FfaNativeNpcRuntimeFactory` and the same target/reward/tick/presentation collection as the native
session: empty-room runtime slots `0..7` map to object IDs `$07..$0e`, initial direction is south,
and each actor consumes the two source `spawnNPC` rolls. The private bundle now
also retains map-$00's static RLE room grids and metatile attribute words, and
`FfaNativeRoomSpawnPlacement` reproduces the source random-placement collision/proximity verdict
without asking authored terrain to guess. The production session activates and presents this source
roster across room transitions and durable-state restore.
`godot/game/native_script_events.gd` ports the bounded FFA IfFlags/set/clear and indexed
money/item/magic/equipment effects, including automatic cannot-carry and insufficient-money flags;
`godot/game/native_save_store.gd` provides a versioned checked native envelope, and the session
round-trip test covers the composed inventory/player/progression snapshot plus out-of-world refusal.
The M/Z/X menu now exposes a separate system page for both native slots. Save and load require a
second deliberate selection, remain modal without advancing the player tick, report empty/refused
slots in the overlay, and route through `native_save_controller.gd`; a failed restore rolls back to
the pre-load durable snapshot through a separate non-reconstructing seam. A successful load retains
the current RNG and Will subpoint, sets Will charge to 1, recreates all six authored NPC records
through `native_npc_roster.gd`'s shared spawn path, and clears all projectile slots. The real-ROM
session test proves twelve current-RNG spawn rolls, fresh actor identities/positions, projectile
clearing, durable restoration, and held-confirmation isolation through the production menu.
The twelve-check real-scene shell test separately proves missing-ROM setup presentation, cancellable
ROM replacement, empty/invalid slot refusal, bounded slot
summaries, transactional startup restore, zero pre-selection ticks, New Game entry, and the confirm-
release barrier without an attack leak (issue #112).
The asset, NPC, target, game, editor, editor-load, and explicit game-scene checks pass with the real
validated ROM from the existing disassembly checkout and with the ROM-missing refusal path. The
Godot project checker runs the topology and damage arithmetic self-tests in addition to the existing
asset/session checks.

`tools/check_npc_action_oracle.py` builds a current standalone guest fixture, first proves the
disassembly byte-identical, and invokes the real `npcRunBehavior` through transactional SameBoy
checkpoints. It compares that trace with the Godot reference actor for every public `$90-$9f`,
`$b0-$bf`, and `$c4-$df` action, all four FFA directions, and forced allowed/blocked collision
verdicts: 480/480 cases and 36,992/36,992 behavior ticks are exact (240/240 per verdict and 120/120
per direction). Compared state includes action/phase, behavior delay, movement speed, pending pose,
runtime `+6`, cadence counter, direction, collision byte, source coordinates, coordinate-toggle
state, and collision-call multiplicity. A one-field phase mutation is rejected at the first changed
tick. The run found and fixed discarded cadenced/melee positions, zero-delay recursion that repeated
only the counter half instead of the whole `$52f8` routine, and the missing outer terminal delay-1
write.

Gap: three hand-authored Rabites,
one Goblin, one Jellyfish, and one Swampman now come from `data/diorama/native-actors.txt`, with
stable object IDs, six of eight runtime slots, spawn RNG order, and
dynamic billboard markers owned by `native_npc_roster.gd`. The
session now consumes the canonical native new-game player state, advances Will charge, selects normal versus
full-Will special sword streams, consumes attack charge,
advances the FFA random table, queues resolved damage with its FFA marker, and applies
that queue at the source NPC recovery threshold or expiry rather than the next behavior update. It also applies the
native port of FFA's Rabite touch power and player-DP contact formula, with the player damaged timer
blocking repeated contacts for the evidenced `$3c` duration. The session removes the Rabite from
collision after that native death transition and enters a native defeated presentation state when
player contact damage saturates player HP at zero. `npc_behavior.gd` owns the shared evidenced
selector/action-table boundary, with `rabite_behavior.gd` retaining the focused compatibility
facade, while `npc_action_dispatcher.gd` ports the directly
evidenced turn, reverse, step, player-relative axis-facing `$09-$0d`, speed, face, speed-scaled timed walk-in-place, and action `$1b` zero-movement behavior-delay refresh entries. `native_npc_actor.gd` now
composes the corrected behavior delay, authored source-pixel selector inputs, shared native RNG,
target runtime state, direct actions, the `$20-$3f` and `$44-$5f` `call_03_5535 → call_01_7647` wrapper families from
`godot/game/npc_object_jump.gd`, the `$64-$7f` `objectJumpHandler` family from
`godot/game/npc_object_jump_handler.gd` (including Rabite `$6c-$7b`), the `$90-$9f` cadenced-motion
family from `godot/game/npc_cadenced_motion.gd`, the `$b0-$bf` melee-presentation family from
`godot/game/npc_melee_motion.gd`, and the `$c4-$df` collision gate and one-step action from
`godot/game/npc_collision_adapter.gd`. The cadenced owner preserves bank03's 68-byte delay stream,
runtime `+7` repeat counter, behavior delays 1/4, public-minus-`$20` profile arguments, and
modulo-256 `$80` toggles of both local coordinate bytes. The melee owner preserves its 35-byte
phase stream, one-tick runtime `+3` pose selector, six-byte NPC_DATA pose lookup, returned-phase
coordinate toggles at 9 and 27, and the same aliased `$50-$5f` profile authority. The roster always
derives room-local bytes from authoritative gameplay position; the actor applies its private `$80`
toggle afterward, so a visual offset crossing an authored room boundary cannot wrap the source byte.
The shared
collision adapter records bank03 `$5499`'s exact signed offset lookup over explicit room-local object
bytes, nearest 8-pixel coordinates, direction transform, bounds, collision-mode gates, and two
adjacent occupancy queries translated back into the actor's authored map room, then maps all 28
public `$c4-$df` actions through wrapper arguments `$a4-$bf` to their
independent `$7fac-$7ffd` signed X/Y profile records and `$80` completion. Phase-zero success now
clears the actor's collision low nibble and terminal completion restores the source collision byte
for all three `$5499` families. The direct dispatcher also completes the disassembly's sparse no-op
ranges `$00`, `$16-$1a`, `$40-$43`, `$60-$63`, `$80-$8f`, `$a0-$af`, and `$c0-$c3`.

The real-ROM asset self-test audits all 960 behavior-table action bytes (85 unique actions), including
32 `$90-$9f` and 36 `$b0-$bf` references, and all 191 NPC_DATA rows, including 24 selectors for the
cadenced family and 17 for the melee family. The complete Godot test exhausts every legal phase of
the aliased profiles and both timing tables. The default Jellyfish placement reaches behavior row
`$12` and action `$90`, while Swampman reaches row `$16` and action `$b0`; the real-ROM session test
advances both allowed phase-zero paths and verifies authored-room collision projection plus temporary
collision-low-nibble clearing. The deterministic live oracle proves exact forced-action routine state
for all three high families, including runtime `+6`, but deliberately forces the NPC/object records
and collision verdict. It does not prove organic behavior selection or spawn reachability, natural
ROM-metatile-to-authored-floor projection, object-to-object collision, applied billboard pose,
RNG/session scheduling, or whole-frame/cycle timing. The authored world also has no ROM
metatile-attribute table, so `$5499` remains an explicit occupancy projection rather than a claimed
byte-identical collision source.
`godot/world/authored_event_triggers.gd` resolves authored room/cell positions on the shared
1/16 lattice, and `godot/game/native_authored_event_runner.gd` sequences bounded authored waits
and supported effects through the session without executing ROM script code. No authored event
content is installed yet.
The native session now emits and resolves the Rabite's action `$02` projectile request and applies
the evidenced status mask after successful contact/projectile damage. `player_status.gd` advances
the five known status lifetimes and returns the evidenced Poison/Fuji deltas;
`player_status_runtime.gd` applies those deltas and Moogle's active zero-DP projection without
duplicating status, RNG, vitals, or equipment state. It also blocks the normal sword-action edge
without blocking directional movement. Stone leaves the ordinary walking/standing pose phase intact,
matching the complete supplied-ROM selection routine. Native playback of the recorded status
music/SFX requests and room-script status calls remain absent. Item effects outside the Cure-family,
status-clearing, Crystal, timed-stat-buff, and Mute/Sleep paths, pickup, other spell/item effects,
original level-up music timing,
authored trigger content and full room-script interpretation, prop interaction/vertical clearance, room streaming, and complete actor
behavior remain missing, so this scene is the native product start but not yet the complete game.

Ice's decoded attack prelude now reaches its native state-8 projectile. Held directional input
steers in eight directions at the source header cadence; releasing input retains the projectile's
heading. The source-byte position remains independent of the moving player, and collision or screen
exit retires the attack slot. `tools/check_player_attack_oracle.py` compares the shipping executor
with real normal-entry and state-8 guest execution: 335 cases and 2,343 ticks, including conflicting
inputs, zero-timer wrap, accepted/refused collision, and wrapped screen boundaries. The comparison
covers active gameplay fields, sprite-direction requests, and tile-query counts, not rendered Ice
sprites, GPU uploads, or the original's inactive offscreen hardware records. Normal record placement
now checks collision before committing its wrapped source coordinates; blocked entry retires its
reserved slot. The expanded oracle includes 20 rejected launches, 315 accepted launches, and 335
entry tile queries. Normal placement has no screen-edge retirement check, unlike subsequent Ice
motion. Shared tests cover later-record collision, child-before-parent placement, source-room anchor
retention, and state restoration on invalid queries. General attack-record direction comes from the
sprite selector rather than the independent control byte. Attack-tile effects, state-7 collision,
and whole-spell fidelity remain outside this proof.

Stationary full-Will sword now selects its own held-A lifecycle rather than the flying return.
Its four source state-3 streams loop eight records at four ticks each, retaining only follow-up
control semantics after entry. A release or the 480-tick expiry destroys the attack slots, requests
completion SFX `$22`, and restores normal attack dispatch; entry clears the player's damage timer.
Individual object collision does not end this lifetime. Flying attacks likewise remain scheduled
through object-free return transitions. Launch publishes the first record without advancing it a
second time in that frame. Instrument I045 adds 20 standing-sword cases / 2,024 ticks to the Ice
coverage above (355 cases / 4,367 ticks total), plus real guest timer-allocation/expiry comparison.
Focused lifetime tests cover release, expiry, collision, and both special branches; the production
session fixture checks launch cadence, flying completion followed by standing entry, and release
audio/state restoration. Full source main-state movement, NPC interruption, and status interactions
remain unverified; this is not complete special-attack or whole-game conformance.
Landing verification (2026-09-05): `uv run --frozen python scripts/verify.py` passed the Godot
suite, real guest comparisons, all 71 CTests, and aggregate clang-tidy. The focused special-lifetime
fixture passed 505 checks, and the real-ROM session fixture passed 123 checks without shutdown warnings.

Ordinary attack completion now shares publication between launch and continuation. A collision-refused
launch restores normal input in that same frame; an entered attack state remains schedulable even
when all seven slots are empty. Instrument I045 adds 20 real-guest lifecycle comparisons across all
four directions, preserving accepted launch cadence, waiting, and final-record retirement. The
production-session fixture exercises 25 real-ROM checks with injected tile verdicts, including a
second physical attack edge after completion; its pre-fix run failed 13. Issue #142 records the
state-versus-object-lifetime cause. Input eligibility before the guest launch branch, NPC-driven
state interruption, and visible pose restoration remain outside that comparison.
Per-NPC hit entry/recovery now matches 1,241 isolated guest cases (instrument I046). The native
standing-sword discriminator hits object7 at launch, object8 at the next placement, and object7
again after restoration; timer-wait frames do not scan retained graphics. Ordinary forward/backward
steps use independently guest-measured physical stride2, grid completion, and source-aligned tile
queries while preserving authored floor continuity. The expanded action differential matches
528 cases / 37,760 ticks, including all previous high-motion cases and explicit profile-terminal
collision restoration. Issue #143 retains the remaining end-to-end guest multi-NPC collision
sequence comparison; isolated recovery/action parity is not whole-session combat fidelity.

### S011 — Import and query the complete corresponding AoM world geometry and collision

Evidence: `tools/import_aom_world.py` writes a versioned, source-hashed private cache without
heightfields, terrain closure, support columns, or inferred walls. Every successive AoM room-state
is clipped to the 10×8 cell that activates it, preserving exact visual triangles, collision
triangles, and masks in normalized world units. Real M0000 import scanned 9,886 archive entries and
matched 272/272 cells in its 16×17 grid, producing 146,346 visual and 75,143 collision triangles.
Claim C106 and trusted instrument I030 record zero geometry values beyond 1e-5, maximum float32
residual 7.48599e-06, and a shared-view source/cache render with 126 differing RGB bytes at 960×720.
`world::AomWorldGeometry` independently rejects corrupt/incomplete caches and loaded the same real
denominators. It now exposes the AoM-evidenced highest-floor-below query and steep wall-segment
intersection over the bounded room grid. `world/aom_world_render_mesh` preserves imported triangle
positions exactly while converting a selected room neighborhood to the existing GPU vertex
contract. The interactive host rebuilds that neighborhood only on room ownership changes; a real
boundary run selected 9 rooms/4,209 triangles around `(1,1)`, then 9 rooms/3,493 triangles around
`(2,1)`.

Gap: archive decompression currently uses the evidenced AoM tooling checkout; fresh-clone
provisioning must absorb that decoder without making another checkout a player prerequisite. Only
M0000 has a real-data cache validation so far, and route-authored descending goals are not imported.

### S012 — Present the native remake with FFA-derived art and UI

Evidence: `app/native_player_presentation` reads the standing/walking tile-order and metasprite
tables plus 2bpp player graphics directly from the hash-validated base ROM. It reproduces FFA's
coordinate-derived walk phase, anchors one semantic billboard at the native 3D position, and reads
no guest state, VRAM, OAM, or framebuffer. The native Vulkan probe renders that real FFA sprite over
the checked-in hand-authored terrain mesh, and the native SDL window updates its pose from
interactive standalone session state. The base ROM is sufficient; DX is an optional palette input.

The Godot reference additionally presents decoded player/NPC/projectile billboards, a live native HUD with
the supplied FFA status-bar tile block, dynamic HP/mana/money fields, and the source-tiled Will meter;
source-framed message, status-infliction, and level-up windows using the corrected FFA glyph atlas;
the item/magic/equipment/system overlay; and a full-screen New Game/two-slot startup document. The
startup document reports empty and invalid native envelopes, holds simulation at tick zero, and
waits for confirm release before entering the session; the real-scene test covers both New Game and
transactional load paths.
The LÖVE session now decodes all 128 map-$00 source metatiles from the player-supplied ROM into
16×16 palette-index pictures and maps its authored ground cells to the source room grid. The
maintained LÖVE fork captured the resulting nearest-filtered, depth-tested floor
art without a visible window or audio device; raised caps, sides, and voxel props retain authored
colours. The Lua test covers source-room mapping, atlas placement, invalid indices, GPU lifetime,
and the retained no-ROM diagnostic floor. A direct comparison with the established Python ROM
extractor found zero differences across all 128 metatiles and 32,768 source pixels.
The LÖVE session also draws live HP, mana, money, and Will over the 20×2 source HUD rows
using decoded FFA font/status tiles. A maintained-fork 1280×720 offscreen capture showed the
HUD over the live 3D scene without a display or audio device; the real-ROM selftest checks
every source row byte, number placement, partial/full Will tiles, and both GPU atlas lifetimes.

Gap: the current palette is the base game's four-shade LCD presentation rather than the complete DX
semantic palette path. Raised terrain and authored props still use a diagnostic clay palette;
source-room script overlays are not reflected in static floor art. Complete actor
and effect presentation, terrain materials, the remaining FFA-shaped menu/HUD windows, controller
glyphs, and broader input presentation are missing.

### S017 — Run the source-preserving LÖVE2D native product slice

Evidence: the repository-root `main.lua` and `conf.lua` form a thin LÖVE entry point. `love/app.lua`
composes fixed-step scheduling, `love/input.lua` maps the existing FFA button contract, and
`love/world/terrain.lua` parses the checked-in authored source rather than duplicating the Godot
terrain data. `love/game/simulation.lua` preserves the measured 1/16-unit step and right/left/up/down
priority; `love/game/attack.lua` preserves the A/B edge gate, active-object/Moogle suppression, and
dispatcher-return transition; and `love/game/combat.lua` preserves the first eligible object resolver
and directional shield decision while `love/game/weapon_damage.lua` preserves the injected-RNG
physical damage scalar. `love/game/target.lua` and `love/game/damage_reaction.lua` preserve marked
deferred HP, recovery timing, direction reversal, and collision restoration; `love/game/npc_motion.lua`
preserves authored-floor NPC stepping and grid completion. `love/world/props.lua` loads the eight
checked-in placements and their 9,934 bounded model voxels, while `love/world/prop_collision.lua`
indexes their solid feet footprints for the shared player, NPC, and projectile step queries;
`love/render/prop_geometry.lua` emits their exposed palette-coloured faces into the static 3D scene mesh. `bootstrap.py` validates the exact
user-supplied base ROM before passing it to LÖVE; `love/assets/player.lua` decodes all 16 normal and
Moogle poses, and `love/render/player.lua` selects the normal pose from semantic simulation state.
`love/assets/npc.lua` also decodes the real Rabite definition, stat row, 30 behavior rows, and its
bounded metasprite pose table. `love/world/actors.lua` still parses the six authored placements for
editor/no-ROM fixtures. `love/assets/{script_pointers,map00_room_scripts,npc_spawn}.lua` and
`love/game/{room_npc_context,room_npc_spawns,room_spawn_transaction,room_spawn_placement,room_npc_roster}.lua`
now decode and activate the source map-$00 room setup: real-ROM startup selects NPC types from live
script flags and shared RNG, rejects source-blocked or player-near random positions, and projects
accepted spawns through the authored floor query before `love/assets/npc_roster.lua` binds them to
decoded idle poses. Accepted spawns now consume the source delay and HP random bytes in spawn order
through `love/game/npc_spawn_state.lua`, shared with death-chest initialization.
The map-$00 setup decoder now retains bounded source instructions and branch offsets for all 256
rooms: 235 scripts decode completely and 21 retain an explicit story suffix after a decoded prefix.
The production room context evaluates nested `sIF_FLAG`/`sELSE` and staged flag writes; a real-ROM
test selects both NPC-spawn branches of room `(13,10)` script 214. Room `(9,8)` script 245 now
executes its two setup spawns and fully decodes its music/branch/call suffix. The room session
commits flag writes only after roster/lifecycle construction; a forced failed activation preserves
the prior flags and RNG. The optional fork probe reports the active script index and whether its
remaining suffix is unported. `love/assets/room_story_program.lua` now decodes all 21 story roots and
41 recursively discovered source-call programs, retaining message/trigger/music/SFX/delay/status and
NPC table/spawn operands and explicit unsupported boundaries without retaining ROM bytes.
`love/game/room_story_runner.lua` executes supported suffix operations through call frames, exact
trigger predicates, shared flag/music effects, source delays, the existing message controller, source
`$FC`/`$FD` NPC spawning, `$B0` room-tile mutation, the blocking `$80` player step, source `$A0`/`$A1`
Chocobo and Chocobot conversion, and source `$BD` fade, `$BF` flash, and `$FB` shake effects. The player-step owner advances the existing fixed-step simulation until the source
movement axis reaches its next 8-pixel boundary, completing blocked moves without hanging the story.
The player-form owner applies the source `$A0`/`$A1` nearest-8-pixel snap, `$E1`/`$F1` collision
classes, combat suppression, and decoded Chocobo/Chocobot tile-order pages. The visual-effect owner
preserves the source-timed fade palette stages, flash phases, and screen-shake offsets.
`love/game/room_art_runtime.lua` owns
copy-on-write source-room art views so a mutation invalidates the static presentation cache without
mutating decoded collision data. `RoomStorySession` is composed on room activation and blocks gameplay
while it is active. The semantic event sink records music requests but no room music is audible yet;
the remaining corpus boundaries are `$BA` special effects and `$F3` instant room loads, so complete
natural dialogue coverage is not established.
The LÖVE app now decodes the ROM's 96 font and 48 status-bar tiles during initialization. Its
reachable chest-message, room-story-message, and projectile-status overlays draw the source `$77..$7f` frame and FFA
glyphs with inclusive window dimensions, top-to-bottom visible rows, and player-relative dialog
placement; a production-interface test exercises those render calls without a window. The status-bar
tiles are decoded but not yet presented as the live HUD. Room-entry story sessions now start from
the source room lifecycle and hold gameplay through supported messages and source NPC table/spawn
operations, room-art mutations, the blocking `$80` player-step operation, `$A0`/`$A1` Chocobo and
Chocobot conversion, and source-timed `$BD`/`$BF`/`$FB` visual effects; the 41-program corpus retains
`$BA` and `$F3` boundaries, so complete natural dialogue coverage is not established.
`love/game/npc_actor.lua` consumes
the source six-byte pending-pose selector on ready ticks and refreshes the decoded row when an
action changes facing. The shared tile billboard renders those poses with the source horizontal
flip bit.
`love/app/probe.lua` maps bounded commands from the optional forked engine probe module through the
normal input owner and publishes a bounded simulation snapshot, including live NPC count, the active
room-story state/source instruction, failure text, and semantic music-request count; its Lua selftest covers
both an accepted input command and a rejected non-command request plus active/inactive story views.
`love/assets/attack.lua` decodes the source sword header and all sixteen directional programs, the
96-entry attack-frame pointer table, the 65 public item/spell frame selections with source control-bit
follow-ups, Fire's runtime-requested terminal family, and Fire's 16 bounded homing patterns; `love/game/active_attack.lua` advances the
selected sword records at the source speed-tick cadence; the
LÖVE app starts that timeline from the accepted A edge and blocks movement until completion.
`love/game/attack_runtime.lua` resolves each placed record through the shared first-hit owner against
the decoded authored NPC roster, records the source collision direction, derives the canonical
starting AP/DP and ROM random byte, queues physical damage, enters source collision recovery, and
latches one hit per target per attack. Before that resolver, `love/game/attack_record_placement.lua`
keeps the signed authored offset separate from the byte-wrapped source candidate;
`love/assets/map00_collision.lua` decodes map-$00's metatile attributes and all 256 RLE room grids,
and `love/game/attack_object_tile_collision.lua` applies the source projectile mode before mapping
an allowed probe to the authored room/floor owner. `love/game/npc_runtime.lua` advances that recovery and applies
marked HP damage only at the source boundary; the selftest proves delayed damage and collision-class
restoration. `love/assets/npc_roster.lua` binds the decoded four-selector behavior records and 30
source action rows to the authored targets. `love/game/npc_behavior.lua` selects the source action
at the measured delay/proximity/HP cadence, while `love/game/npc_action.lua` and
`love/game/npc_actor.lua` execute the directly ported turn, face, step, reverse, speed, and
walk-in-place family through the authored floor owner. `love/world/prop_collision.lua` indexes the
solid voxel feet footprints and is injected into player, NPC, and projectile floor-step queries; the
selftest proves both real prop blockers and open floor beside them. The actor emits source `$02` requests;
`love/game/npc_collision_adapter.lua` now dispatches source `$c4-$df` alternate actions with the
measured nearest-tile, direction, collision-field, mode, and authored-floor preflight, followed by
the matching one-step displacement and terminal phase; its selftest covers allowed, playfield,
and authored-obstruction outcomes through the actor runtime.
The source `$20-$3f`/`$44-$5f` object-jump profiles and `$64-$7f` handler profiles are encoded
in `love/game/npc_object_jump_profiles.lua`; `$90-$9f` cadenced and `$b0-$bf`
melee actions reuse that profile owner with their source delay/pose schedules. LÖVE selftests cover
representative object-jump, handler, cadenced, melee, actor lifecycle, selector-to-pose, and
direction-to-pose transitions; organic selection/spawn and whole-session timing remain unverified.
`love/assets/projectile.lua` decodes all 40 projectile rows and `love/game/npc_projectile.lua`
executes the source `$60` melee, `$62` cardinal, and `$72` free-direction movement families through
`love/game/projectile_runtime.lua`'s three slots. `love/game/player_shield_block.lua` applies the
source directional/elemental projectile shield gate before RNG or damage, while
`love/game/projectile_damage.lua` applies the source elemental-resistance and `playerHit` scalar;
the app applies the resulting player damage. `love/game/player_status.lua` owns the bounded
persistent status field, successful-hit second-roll mask, five status lifetimes, and periodic
Poison/Fuji deltas. `love/game/status_infliction.lua` owns the source-timed setup/open/scan/wait/close
window, fresh-button dismissal, and deferred application boundary; `love/render/status.lua` presents
the currently visible label and rows without owning that lifecycle. The app now queues a projectile's
successful status roll and applies it only after the window closes, while periodic status ticks run
through the same fixed-step session.
`love/assets/hud_tiles.lua` decodes bank-$02's exact 20-tile default top and empty-Will
rows alongside the bank-$08 font/status art. `love/render/status_hud.lua` writes live HP,
mana, and money digits with the source field endpoints and renders
`love/render/will_bar.lua`'s four-charge-per-cell meter. The shared atlas owner uploads
both decoded blocks only on first use and releases them on session reload/quit. The
real-ROM selftest checks every source row byte, zero/partial/full Will, valid five-digit
16-bit numbers that overwrite source labels, invalid values, actual draw counts/placement,
and retained frame/dialog rendering. The maintained fork captured this HUD over the 3D
scene offscreen with no window or audio device.
`love/assets/rom_source.lua` validates the exact 256 KiB base image by size and SHA-1, while
`love/assets/rom_store.lua` frames the accepted source path and bytes in a versioned private install
and replaces it transactionally. `love/app/rom_setup.lua` loads that install on startup, accepts a
native file-dialog result from the maintained LÖVE fork, and falls back to drag/drop or an in-app
typed path in the maintained fork; the setup renderer blocks gameplay until validation and private storage
complete. `love/app/probe.lua` publishes the active step, latest collision result, and damage amount
when the optional probe is enabled.
`love/game/save_codec.lua` now encodes the currently ported LÖVE player position/facing, HP/mana,
four stats, Will, status flags and remaining timers, ROM random pair, progression level/experience/money
and script flags, and inventory/loadout slots in a bounded checksummed schema v3. `love/game/save_store.lua`
keeps two verified revisions for each of two slots in LÖVE private user storage; `love/game/save_controller.lua`
owns capture/store/restore with rollback on a refused restore; and `love/game/native_menu.lua` exposes
the item/magic/equipment pages plus two-step save/load actions from the in-session M-key menu. The shipping session clears attacks,
projectiles, status-window, stat-buff, and NPC-status transients on restore. The LÖVE selftests decode the
real ROM's 57 item, 8 spell, and 46 equipment records; the save selftest installs the canonical loadout
fixture, exercises multi-use item state, script flags, vitals/mana/stats/Will, and round-trips them through
the private save path. The player-effects selftest covers source Cure/Heal/Mute/Sleep, Crystal, timed stat
buff, resource, and immunity decisions through the production controller. The save selftest also
selects an item, spell, and equipment page entry and refreshes combat totals through the production
menu seam. `love/assets/progression.lua` decodes the real 101-entry XP table and four growth rows;
`love/game/level_up.lua` owns the confirmed level/stat/resource transition, while
`love/game/level_up_window.lua` owns the source setup/row/content/close lifecycle for the ordered
status panes and growth dialogs; their selftests cover the threshold gate, source choice row,
stat/resource caps, combat-refresh seam, and delayed input around every window transition. Source
level-up audio, authored trigger integration, room-story state, and full room reconstruction remain
unported. `love/game/message_decoder.lua` decodes source sMSG controls and glyphs, and
`love/game/message_controller.lua` owns page reveal, acknowledgement, and source setup/row/close
timing through `App:begin_message`; its production app boundary and negative decoder cases are
self-tested. Map-$00 room records now retain the exact contiguous entry, exit, and
all-enemies-defeated script indices required by the source trigger lifecycle. Dialogue is not yet
naturally reachable because room-script execution remains unported.
Reward-class NPC deaths now use the source XP/gold bonus and three-byte drop sequence at the LÖVE NPC
recovery boundary, and the bounded script-event owner can apply flag, money, and inventory operations;
normal sword records now execute through source-tile and authored-floor preflight. Equipped offensive
item/spell effects now perform the source mana/item/Will transaction, select the decoded attack-frame
family, run its attack-object timeline including decoded `+$10` follow-up frames, and resolve magic damage with target magic defense,
immunity, weakness, charge, and deferred recovery. Follow-up object states, Fire homing/terminal
behavior, and the remaining non-sword attack families are not yet complete. The initial map-$00 room
activation now decodes its guarded NPC setup, selects source types, performs bounded source placement,
and creates the live actor roster through authored floors; the app constructs the room-scoped
collision owner before placement. Initialization decodes all 182 spawn-reachable NPC definitions and
stats into a ROM-free room asset bundle. A real-ROM windowless app test enters an eastern authored
room, replaces the previous NPC/chest runtime, and restores the startup room from a checkpoint;
same-room activation consumes no RNG, while a failed rebuild preserves the prior roster and RNG.
The LÖVE terrain query now applies the map-wide support polygons over room level rows, matching the
Godot reference's highest-containing-support rule at the `(7,5)`/`(8,5)` contour. A windowless
real-ROM Lua app observation held Right from the authored spawn and crossed that seam at tick 48,
activating room `(8,5)` with 19 HP. The eastern support-seam regression failed before the floor
query included that polygon. Other input-driven routes, full 3D support
presentation, room-story triggers, and guest-vs-LÖVE room-state parity remain unverified. LÖVE also
collects and validates all 26 source NPC death-chest programs,
including branch/call/message/reward/conversion instructions, and its runner advances one instruction
per tick through shared effects with explicit message/conversion pauses. Source-spawn NPC deaths now
select the matching `$0c..$0e` chest slot from the retained room types after the reward drop roll,
projecting the nearest source tile through authored floors; synthetic matched, unmatched, duplicate,
missed, and runtime-death cases pass. `love/game/room_npc_lifecycle.lua` now consumes that selection
through bounded source object/runtime-slot release and reuse, creates a separate static chest with
decoded `$0c..$0f` pose/stats, and supports dynamic-to-empty replacement. The app retires the
defeated combat actor and passes the static chest to the presentation adapter. Generic source-ID-ordered
object overlap now routes a dynamic chest through source-byte player displacement to the decoded
runner; the modal session applies script rewards, acknowledges visible message pages, and performs
the room-owned dynamic-to-empty conversion. A deterministic production-owner test covers ordinary
NPC precedence, strict overlap, player facing/position, reward, conversion, message acknowledgement,
and completion; the Godot reference's five collision and four touch checks also pass headlessly.
A real-ROM Lua app observation seeded a source NPC drop at the damage-recovery boundary, then used
39 ordinary directional-input ticks to touch its dynamic chest and completed the decoded script in
120 ticks with one message acknowledgement and the empty-chest replacement. Unseeded gameplay
contact and guest-vs-LÖVE output remain unverified. The live nearest-tile projection no longer reapplies
the spawn-only +1/+2 tile offset. Source room NPC placement now derives the player tile from the
world's room-local source-pixel projection and the same nearest-tile conversion used by NPC collision;
the previous global-coordinate modulo calculation produced `(26, 24)` at the startup spawn instead
of the source `(13, 7)`.
The Lua selftest passes against synthetic discriminators, and a real-source parse loads 3,764 authored
cells, 21 climb records, and spawn `(77, 3, 44.5)`. The maintained fork's engine path exits successfully
through direct, deflated-ZIP, and one-level nested-ZIP `--ffa-rom` inputs, proving archive mounting,
exact-image selection, private replacement, and authored-data loading at the shipping boundary.
Its engine-level `--headless` mode runs the product without Xvfb, a display server, graphics, or
audio; the opt-in loopback probe reports a ready session with 19 HP and observes a live right-button
command moving the player from x=77.0 to x=79.94 with invalid SDL video/audio drivers.
The LÖVE world owner parses authored support projection metadata, rasterizes map-wide contours at
the Godot reference's 1/16-cell voxel centres, deduplicates world voxels, and emits merged caps plus
exposed cliff sides. A real-ROM app selftest finds more than 1,000 cap voxels and raised coverage on
both sides of the lower-east X=80 room seam; source position (79.5,44.5) projects to (79.5,3,47.5).
The renderer builds a source-textured ground mesh and a separate authored cap/side/prop colour mesh,
then uses one orthographic 3D matrix for GPU depth-tested static geometry and opaque FFA sprite quads.
The source atlas is decoded during initialization and retains no ROM bytes. The prop mesh ports the
Godot reference's centered 1/16 VOX-axis mapping, palette, and exposed-face occupancy test;
adjacent voxels omit both hidden internal faces. A windowless production-interface test checks
terrain and prop vertices, the camera matrix, static mesh reuse/invalidation, and depth-write draw order.
`love/render/sprite_geometry.lua` retains the previous tile/pixel layout, FFA palette, per-tile OAM
X-flip, and 0.2-cell visual foot lift while placing each nonzero pixel in an upright world-space
quad. `love/render/sprite_gpu.lua` depth-tests those opaque player/NPC/projectile quads against the
static scene and reuses one mesh per live actor pose, releasing replaced and retired meshes. Pure
tests project representative actor and projectile corners back to their old screen coordinates and
exercise horizontal flip; a production-interface test checks depth-writing draw order, pose-change
replacement, fallback, and GPU release.
The maintained LÖVE fork completes real-ROM graphics smoke using
SDL's offscreen video driver with no desktop display or audio driver. A 1280×720 offscreen capture
was inspected: raised caps, vertical cliff faces, adjacent floors, authored props,
and the depth-tested FFA player are visible. This establishes an opaque sprite depth path, not
complete actor occlusion across natural gameplay or art fidelity.
Engine smoke now exits nonzero on app initialization errors or a rejected explicit ROM; the prior
zero exit did not establish gameplay readiness.

Gap: complete FFA-derived art coverage, organic high-action actor timing,
status-window audio, non-projectile status sources, object-to-object and source-tile collision
outside map-$00 normal attack records,
follow-up non-sword attack states and Fire homing/terminal behavior, source-timed level-up window/audio, room-script trigger integration, audio, room-story persistence/reconstruction,
full UI, representative moving actor/terrain/prop occlusion verification, FFA-derived terrain
materials, and complete 3D scene integration
have not been ported. The optional
interactive probe requires the maintained fork built with `LOVE_PROBE=ON`.
The current 3D passes alone are not proof of the final scene.
