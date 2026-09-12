# Orientation

**Read this before touching code.** It is the answer to "how is this wired", so that a session
spends its first minutes on the task rather than on grepping `main.cpp` for where things meet.

The other four documents answer different questions and are not duplicated here:
[`codemap.md`](codemap.md) = what exists and where it lives · [`re-frontier.md`](re-frontier.md)
= what is real RE vs a hack · [`info/`](info/) = claims and instruments ·
[`issues/`](issues/) = past bugs and dead ends. One query across all four:

```sh
python3 tools/info.py brief <words>
```

## The one-minute model

The diagram below describes the verified embedded-FFA oracle path beside the native product. Goal
G001 adds a standalone product path: `native_simulation` reproduces FFA game semantics,
`authored_world_geometry` owns the checked-in 3D terrain and climbs, and the native presentation
package decodes FFA art from the user's ROM. Neither source runtime may sit in that path. The native
LÖVE2D session is the only product launcher. Retained Godot source is migration provenance and is
never launched, tested, or extended; the embedded C++ path remains an explicit oracle.

The first LÖVE2D boundary is intentionally small and source-preserving. Root `main.lua` only
forwards LÖVE callbacks to `love/app.lua`. `love/app.lua` owns lifecycle and fixed-step scheduling;
`love/input.lua` owns keyboard-to-FFA-button translation; `love/game/simulation.lua` owns the
ported deterministic movement rule; `love/world/terrain.lua` reads the same checked-in `.terrain`
files and answers floor/climb queries. `love/world/support_geometry.lua` applies the map-wide support
polygons to that floor query, so room-owned level rows and crossing contours share one navigation
surface; `love/game/attack.lua` owns the ported A/B dispatch gate;
`love/assets/attack.lua` decodes the source sword and item/spell attack-frame families, Fire's
runtime-requested terminal family, and Fire homing patterns, while
`love/game/active_attack.lua` owns their fixed-tick record timeline and source-space probe;
`love/game/attack_runtime.lua` owns record-placement collision dispatch and the per-target hit
latch; it also carries non-sword item/spell attack-object timelines and decoded `+$10` follow-up
frames, dispatching
`love/game/magic_damage.lua` through the same deferred target reaction. `love/assets/map00_collision.lua` decodes map-$00's source metatile attributes and all 256
RLE room grids. `love/game/map00_tile_collision.lua` owns the source collision modes, while
`love/game/attack_object_tile_collision.lua` maps an allowed source probe into the authored room
and floor owners. `love/game/attack_record_placement.lua` keeps that byte domain separate from the
continuous authored position before `love/game/attack_runtime.lua` calls the first-hit resolver.
`love/app.lua` starts that runtime on the accepted A edge and blocks movement until its records
complete. `love/game/combat.lua` owns the first-hit object resolver, and the runtime uses
`love/game/player_combat.lua` plus `love/game/random.lua` to resolve physical damage before
`love/game/npc_runtime.lua` advances delayed NPC recovery. `love/game/target.lua` and
`love/game/damage_reaction.lua` own the deferred damage state transition; `love/world/props.lua` loads the
checked-in authored prop placements and voxel models, while `love/world/prop_collision.lua` indexes
their solid feet footprints without changing terrain floors; `love/world/actors.lua` parses the six
authored actor placements; `love/render/prop_geometry.lua` emits centered, exposed-face
voxel geometry; and `love/render/diorama.lua` composes the static 3D
terrain/prop pass with world-space opaque FFA sprite meshes and 2D UI.
`bootstrap.py` validates and passes the configured base ROM, `love/assets/player.lua` decodes its
normal/Moogle pose set, and `love/render/player.lua` presents the selected normal pose.
`love/assets/npc.lua` decodes source NPC definitions and bounded actor poses, while
`love/assets/npc_roster.lua` binds those definitions to source-room spawns; authored actor placements
remain editor/no-ROM fixtures. `love/render/sprite_geometry.lua` shares the source palette,
per-tile OAM X-flip, and projected pixel placement for player and NPCs. `love/game/npc_behavior.lua` selects
source actions, `love/game/npc_action.lua` owns the direct turn/face/step/walk family, and
`love/game/npc_collision_adapter.lua` owns the shared high-action collision preflight, while
`love/game/npc_object_jump.lua`, `love/game/npc_object_jump_handler.lua`,
`love/game/npc_cadenced_motion.lua`, and `love/game/npc_melee_motion.lua` own the source `$20-$df`
profiles and timing families;
`love/game/npc_actor.lua` applies those actions to the authored target; `love/game/npc_runtime.lua`
owns collection/recovery scheduling and emits source `$02` projectile requests. `love/assets/projectile.lua`
decodes the bounded projectile table, `love/game/npc_projectile.lua` owns the `$60/$62/$72` movement
families, `love/game/projectile_runtime.lua` owns three runtime slots and player-hit events, and
`love/render/sprite_gpu.lua` uploads their opaque tile geometry with bounded per-actor mesh reuse.
`love/game/player_status.lua` owns
the bounded persistent status field, second-roll infliction mask, and periodic Poison/Fuji deltas;
`love/game/status_infliction.lua` owns the source-timed deferred scan, fresh-button dismissal, and
completion boundary, while `love/render/status.lua` only draws its visible window state. Organic
high-action presentation/timing, status audio, non-projectile status sources, and
object collision remain explicit gaps.
`love/assets/rom_archive.lua` bounds direct and one-level nested ZIP metadata, rejects unsafe or
duplicate paths, and mounts validated bytes through LÖVE to read every entry before selecting exactly
one content match. `love/assets/rom_source.lua` owns the FFA SHA-1 identity, and `love/assets/rom_store.lua`
owns the versioned transactional private install. `love/app/rom_setup.lua` composes missing-ROM state
with the maintained fork's native `love.window.showFileDialog`, file drop, or an in-app typed path;
the launcher requires that fork. `love/render/rom_setup.lua` owns setup presentation, and
the app does not advance gameplay until a validated install has been loaded.
`love/assets/item_tables.lua` decodes the 57 unified items, 8 spells, and 46 equipment records once at
initialization; `love/game/inventory.lua` owns their bounded 16/8/12 slot state, multi-use markers, and
category-checked equipment loadout; and `love/game/progression.lua` owns level, experience, money, and
128 script flags. `love/game/player_vitals.lua`, `love/game/player_mana.lua`, `love/game/player_stats.lua`,
and `love/game/will_charge.lua` own the remaining player resource fields. `love/game/item_effects.lua`,
`love/game/spell_effects.lua`, and `love/game/stat_buff.lua` resolve source item/spell formulas, while
`love/game/player_effects.lua` owns consume/spend/restore/clear ordering and the NPC Mute/Sleep timer
boundary. `love/assets/progression.lua` decodes the source threshold and growth-choice tables, and
`love/game/level_up.lua` owns the confirmed four-choice stat transition and HP/MP recomputation through
those owners; `love/game/level_up_window.lua` owns the source setup/row/content/close lifecycle for
the ordered status panes and growth dialogs; and `love/render/level_up.lua` presents the current modal
state. `love/assets/ffa_text_codes.lua` holds one reversible source-character mapping for message
decoding and ROM-font rendering. `love/assets/hud_tiles.lua` decodes the bank-$08 96-tile font and
48-tile status-bar block plus bank-$02's 20-tile top and empty-Will tilemap rows at
initialization; neither renderer retains ROM bytes. `love/render/ffa_ui_atlas.lua`
uploads their shared nearest-filtered 2bpp atlas format on first use.
`love/render/ffa_font.lua` owns glyph and text placement;
`love/render/status_hud.lua` writes live unsigned-16-bit HP/MP/G digits into the
source top row and renders `love/render/will_bar.lua`'s 4-charge-per-cell meter; and
`love/render/ffa_window.lua` draws the inclusive source `$77..$7f` frame tiles in only the visible
20x18-screen rows. The status window uses source tile rectangle `(11,1,7,3)`; dialog uses
`(0,10,19,7)`, relocating to row zero when the player is low. Both preserve the existing source
row-transition state and draw FFA glyphs instead of host font boxes. The live HUD uses
the source 20×2 tile screen at the top of the letterboxed view, and status/dialog windows
layer over it. `love/game/message_decoder.lua` decodes source sMSG controls
and glyphs, while
`love/game/message_controller.lua` owns page reveal, acknowledgement, and the same setup/row/close
window lifecycle; `love/render/message.lua` is its presentation adapter. `App:begin_message` exposes
that boundary to the session, but room-script trigger discovery and execution remain separate gaps.
Source level-up audio and room-story triggers remain separate gameplay boundaries.
`love/game/save_codec.lua`
persists these owners in schema v3 alongside the player/status/RNG checkpoint.
`love/game/npc_death_rewards.lua` applies the source reward-class XP/gold formulas and three-byte drop
roll at the NPC recovery boundary; `love/game/script_events.lua` and `love/game/script_flag_conditions.lua`
provide bounded authored reward/flag operations without becoming a room-script interpreter.
`love/assets/script_pointers.lua`, `love/assets/map00_room_scripts.lua`, and
`love/assets/room_setup_program.lua` decode map-$00 room pointers into their contiguous entry,
exit, and all-enemies-defeated source-script family and bounded entry setup bytecode,
retaining source offsets and explicit unsupported opcodes rather than the old first-candidate
projection. A supported NPC setup prefix survives an unsupported story suffix, so a later opcode
does not erase NPCs that the source already spawned. `love/game/room_setup_runtime.lua` evaluates source If/Else branches against a staged
flag view, and `love/game/room_npc_context.lua` selects the resulting NPC table and spawn columns.
`love/assets/room_story_program.lua` now decodes the bounded suffix at that setup boundary, including
source messages, trigger predicates, calls, flag writes, music/SFX requests, delays, room-tile mutations,
the one-byte `$80` player step, and NPC table/spawn operations; it follows call targets into a source-keyed
program set and retains an explicit unsupported opcode when the suffix reaches an unported operation.
This is initialization-time
source data only:
story execution is owned by `love/game/room_story_runner.lua`; `room_story_session.lua` starts the
room-entry program, routes its messages through the existing `MessageController`, and blocks gameplay
during waits. `room_story_spawns.lua` applies source `$FC` table selection and `$FD` column spawning
through the decoded room rows, source placement checks, authored floor, bounded object slots, and the
live NPC runtime. `room_story_events.lua` routes `$B0` through `love/game/room_art_runtime.lua`, whose
copy-on-write source-room art view invalidates the textured-ground presentation while preserving the
authored collision owner. `room_story_player_step.lua` owns the blocking `$80` transition and advances
the shared simulation to the next source 8-pixel boundary, treating an authored obstruction as a
completed source action. It also records semantic music requests for the future audio owner without
claiming that room music is currently audible. Unsupported source operations remain explicit runtime
failures; `$A0`/`$A1` Chocobo forms are ported through the LÖVE player-form owner, and the source-timed
`$BD` fade, `$BF` flash, and `$FB` screen shake are ported through `room_story_visual_effects.lua`.
The real corpus retains `$BA` special effects and `$F3` instant room loads.
`love/assets/npc_spawn.lua` decodes the three-column source spawn table;
`love/game/room_npc_spawns.lua` owns type-selection rolls, and
`love/game/room_spawn_transaction.lua` owns count/location rolls. `love/assets/npc_spawnable_assets.lua`
decodes every spawn-reachable NPC definition and stat record during ROM initialization; gameplay
room entries use that bundle without retaining the ROM. `love/game/room_spawn_placement.lua`
applies source object collision and player separation using a room-scoped
`love/game/map00_tile_collision.lua` instance built from decoded map data before `love/game/room_spawn_coordinates.lua`
projects accepted source tiles through the authored floor owner. `love/game/room_npc_roster.lua`
binds those requests to decoded NPC entries, so real-ROM startup no longer uses the static actor file.
`love/app/room_session.lua` owns room identity, activation, and room-scoped NPC/chest lifetime; the app
rebinds the NPC runtime and chest contact session and clears departed projectiles after a room change
or checkpoint load. The session commits staged script flags only after the roster and lifecycle
exist; a failed activation leaves the prior roster, flags, and RNG untouched. Twenty-one map-$00
rooms have explicit unsupported story opcodes; room `(7,3)` is one example. Their script identity
appears in the live probe.
Room-story trigger execution remains separate. `love/assets/npc_chest_scripts.lua`
now decodes the complete 26-entry NPC death-chest program family, including source branches, calls,
messages, rewards, and conversion operations. `love/app/chest_bootstrap.lua` constructs the decoded
chest assets and runner at startup; `love/game/room_object_collision.lua` scans source object IDs,
and `love/game/player_script_touch.lua` resolves source-byte contact displacement before
`love/game/simulation.lua` applies it. `love/app/chest_session.lua` starts the touched chest program,
advances `love/game/npc_chest_script_runner.lua` through shared script effects, acknowledges its
visible message window, and requests room-owned empty-chest replacement at the source opcode.
Room-story triggers remain a separate gap.
`love/game/death_chest_conversion.lua` selects the source chest slot from the three current room
types, and `love/game/death_chest_position.lua` snaps a dying source actor through the existing
spawn-coordinate owner to an authored floor. `love/game/npc_runtime.lua` emits that selection after
the completed drop roll; `love/game/room_npc_lifecycle.lua` owns source slot release, static chest
creation, and dynamic-to-empty replacement, while the app only composes the lifecycle. The app
passes progression into `love/game/npc_runtime.lua`, so defeated reward-class actors now update the live
progression state through the same owner that saves it.
The authored terrain owner rasterizes each map-wide support at the shared 1/16-cell voxel centre,
deduplicates overlapping world voxels, merges cap runs, and emits only exposed side faces. A
source-projected support keeps its unshifted X/Z for movement, while `Terrain:project_position`
shifts presentation Z by its height, matching the Godot reference. `map00_art.lua` decodes the
base ROM's 2bpp graphics and four-quadrant metatiles through the shared `tile_2bpp.lua` owner,
retaining palette indices and room grids but no ROM bytes. `terrain_art_geometry.lua` maps each
authored ground cell to its source room/metatile atlas slot; `terrain_art_gpu.lua` uploads the
nearest-filtered opaque four-shade atlas and textured floor mesh. `terrain_geometry.lua` emits
the remaining floor edges, raised caps, and cliff sides; `prop_geometry.lua` emits centered exposed
faces from checked-in voxel models. `static_scene_gpu.lua` owns both depth-tested static passes
and their replacement lifetime. Raised caps/facades and props still use authored colours, and
the DX palette is not yet applied. `projection.lua` owns one matrix shared by static geometry and
world-space FFA sprite quads. `sprite_geometry.lua` preserves the previous pixel positions and
per-tile X-flip, while `sprite_gpu.lua` reuses an opaque mesh per live actor/projectile pose and
releases retired ones; both use `world_mesh_gpu.lua`'s shader/depth contract. `diorama.lua`
composes those passes before the separate 2D UI. For a graphics observation without a visible
desktop window, create `scratch/screenshots/` and run LÖVE with `SDL_VIDEODRIVER=offscreen`,
`SDL_AUDIODRIVER=invalid`, `--capture-frame`, and the player-supplied `--ffa-rom` path; the explicit
capture writes `scratch/screenshots/love-offscreen.png` and exits after presentation. Engine
`--headless` remains update-only and never attempts to draw.
`love/game/save_codec.lua` owns the fixed, checksummed schema for the state this migration currently
implements; `love/game/save_store.lua` writes two redundant revisions per slot below LÖVE's private
user-data directory and verifies every write by decoding it again. `love/game/session_snapshot.lua`
captures player position/facing, vitals, mana, stats, Will, status timers, progression, inventory, and
the source RNG pair; it
validates the authored floor and all state owners before mutating state and clears attack/projectile/status-window
transients on restore.
`love/game/save_controller.lua` provides the capture/store/restore transaction and rollback seam.
`love/game/native_menu.lua` owns the M-key item/magic/equipment pages and two-step system save/load
commands, while `love/render/native_menu.lua` only draws its view. Source-timed level-up window/audio,
room-story state, and complete room reconstruction are not yet part of the LÖVE product.
An explicit `--probe`
option can attach `love/app/probe.lua` to the forked
engine's optional `love.probe` module; the adapter maps bounded form commands to the normal input
owner and publishes a JSON snapshot with live NPC count, room-story state/source instruction, and semantic
music-request count, while ordinary LÖVE runs never load that module. The fork's
`--headless` engine option disables window/graphics/audio and physical input modules while retaining
updates, events, data, and filesystem; `main.lua` ends an `--engine-smoke` after update in that mode.
This slice is executable under the maintained LÖVE fork and is self-tested with LuaJIT. It has not
yet replaced the Godot ROM setup, actor, follow-up non-sword attack states, audio, complete UI, or full 3D owners.

Shipping audio has its own peer boundary under `godot/audio`: provisioning decodes the supplied
ROM's 37 one-based bank-$0f SFX programs into address-free channel-1/channel-4 register events.
`FfaDmgOscillators` owns the shared pulse/sweep/envelope/noise/wave formulas,
`FfaApuSfxSynthesizer` renders finite programs, and `FfaNativeAudio` owns their separate Godot
stream players. The session only issues semantic
requests; no SameBoy instance or guest sound engine enters the product path. Instrument I043 runs
the original sound engine only out of process and matches all 178 register events and their loop
boundaries against the shipping decoder. The same boundary now decodes all 30 music requests into
compact address-free three-track graphs; its native sequencer reproduces the source tempo,
loop-counter, envelope, vibrato, pan, and wave-load cadence. I044 compares lifecycle-complete
traces (up to 30,000 frames per request), including finite ends and repeated output cycles, across
649,606 guest frames and 1,042,955 writes. `FfaApuMusicSynthesizer` applies those
writes to continuously buffered stereo oscillators without making chunk boundaries part of the
cadence. Level-up routes `$07 -> $1c -> $07`; Moogle and ordinary status routes request `$12` and
`$1e` temporarily, restoring the persistent request only after the last lower status clears.
`sSET_MUSIC` is the persistent selection boundary—there is no separate room-music table—and schema
v5 saves both that request and an active temporary status request. Finite SFX use one bounded
buffer; endless SFX retain event cursors and oscillator phases across generator buffers until
another source request replaces them. Longer-horizon differential coverage and acoustic guest
comparison remain incomplete.

The native world path is runtime-independent from AoM: `app/native_authored_world` loads only
`data/diorama/terrain`, `rooms`, `voxels`, and the FFA ROM's room graphics. Its
`world::AuthoredWorldGeometry` provides base floors, authored elevated supports, source-projected
anchors, and authored climb corridors. `app/native_world_navigation` combines those queries with
`game/native_simulation`'s FFA tick; the one state owner is `app/native_game_session`.
`game/native_combat` is the separate FFA-evidenced first-hit collision seam; the Godot session has
its own ported first-hit and deferred-damage path, while this C++ seam remains an oracle library.
`app/native_player_presentation` decodes the FFA player directly from the user ROM. The
`ffa-native-world` executable composes these through a guest-independent asset library, writes
deterministic visual probes, or runs `app/native_world_window`. The old `world::AomWorldGeometry`
and `tools/import_aom_world.py` remain offline/reference diagnostics and are not runtime inputs to
this product path.

Native colour presentation is intentionally authorial: `app/native_reference_palette` contains a
checked-in eight-bank grade informed by the requested DX look, but it does not read the DX image or
DX palette tables. `ffa-native-world` uses it by default; `--colors dmg` selects the established
grayscale presentation for comparison. The embedded oracle's DX reconstruction remains a separate
path and is not a native runtime dependency.

The current authored-world denominator is deliberately small and explicit:

| Layer | Coverage |
| --- | ---: |
| FFA room decode | 1,100 / 1,100 rooms |
| Playable-room native authored views | 23 / 1,068 rooms |
| Native terrain views | 48 map-space views |
| Godot authored floor cells | 3,764 cells |
| Godot authored voxel prop placements | 8 placements |
| Explicit terrain overlay cells | 178 cells |
| Authored climb records | 21 records |
| Reusable voxel models | 19 models |
| Proven FFA map `$00` ↔ AoM `M0000` correspondence | 256 / 256 rooms |

The 97.9% legacy `shapes.txt` figure is not native voxel coverage: it counts placement decisions
for decoded cells, while the native runtime uses exact room scenes, terrain authoring, and `.vox`
models. The current batch extends the original twelve-room support neighborhood to a contiguous
forty-eight-room authored region: western ridges, northern cloud shelves, eastern groves, southern meadows,
and the four-room east castle approach. The room-owned floor census is 3,764 cells; the topology self-test checks that at least 98 percent
of the walkable source-cell census is in the main connected component. AoM `M0000` may guide offline
review for this proven map only;
the AoM cache and all terrain generators remain outside the native runtime.

The development/setup authority split is deliberate: FFA's ROM and decompilation guide native
mechanics, combat, behaviours, and rules, while AoM's ROM and offline import tools guide the scale
and staging of hand-authored levels. The Godot reference session may open the FFA ROM during
initialization/provisioning to create presentation assets; the gameplay state then uses authored
geometry and native state, and neither the AoM runtime/archive/cache nor DX patch is opened.

The Godot scene remains the verified migration reference/editor host. When no configured ROM exists,
`godot/app/native_game_shell.gd` presents `native_rom_setup_overlay.gd`; direct selection or one
exact matching ROM inside a bounded ZIP is validated by `godot/assets/ffa_rom_source.gd`, persisted
in private Godot user storage, and followed by a clean scene reload. The startup Change ROM action
uses the same transaction and can return without replacing the current selection. Picker/import policy never
enters the gameplay session. `godot/assets/ffa_private_file_store.gd` is the one transactional-byte
replacement owner for accepted ZIP content, selection metadata, and the generated asset cache.
`godot/assets/ffa_asset_cache.gd` runs the production decoders into a versioned bundle keyed by the
exact base-ROM SHA-1, sorted authored actor IDs, the bounded map-$00 source-spawn actor set, and
the three dynamic death-chest selectors plus their empty replacement; it checks the serialized
payload, rejects stale or corrupt envelopes, and rebuilds them from the validated ROM. `./run.sh --provision` composes the
same ROM, roster-dependency, and cache owners without launching, while the session consumes only the
decoded bundle and has no raw-ROM member (instrument I036, issue #126).
`godot/world/terrain_document.gd` is the
Godot-side source reader/writer for the same `.terrain` files, `godot/world/voxel_world_preview.gd`
emits their 1/16-lattice surfaces, and `godot/editor/terrain_authoring_dock.gd` provides the first
hand-tuning surface. `godot/game.tscn` is the first native initialization/movement/combat-timeline
slice: it validates the FFA ROM, loads or builds the player, sword-frame, NPC, inventory,
progression, projectile, and random-table bundle, and releases the source before gameplay.
`godot/assets/ffa_attack_frame_decoder.gd`
owns the ROM-derived immutable frame and directional attack programs (source `[control, sprite, y, x]`
records plus their zero-sprite terminator), including the source
menu's one-based item/spell-to-frame-family selection table; `godot/assets/ffa_item_decoder.gd`
owns copied item/spell/equipment metadata; `godot/game/active_attack.gd` owns the bounded
normal-standing sword timeline; `godot/game/inventory.gd` owns native slot/equipment state and
category routing. `godot/game/ffa_player_combat_inputs.gd` derives current AP, DP, attack masks,
the shield block mask, and FFA's armor-only elemental resistance from those authoritative equipped IDs (claim C123);
`godot/game/player_shield_contact_reaction.gd` owns the post-contact timer, collision-class,
speed-scaled push, target-direction, and player-direction byte transition. The actor/roster apply it
through the authored-floor collision boundary, and the eight-case live oracle covers every direction
and both push outcomes (claim C126). Roster initialization requires every authored actor Y to equal
that same floor query, preventing stale placements from falling on their first movement (issue #125).
`godot/game/npc_death_reward_oracle_runner.gd` drives four controlled deaths through that production
roster while `src/app/npc_death_reward_oracle_main.cpp` invokes the byte-identical guest transaction;
`tools/check_npc_death_reward_oracle.py` compares reward, drop, slot-reuse, chest initialization, and
RNG state exactly (claims C118/C122, instrument I038).
`godot/game/player_status.gd` owns the persistent status-bit field, successful-hit second-roll
infliction, five 480-tick lifetimes, periodic Poison/Fuji deltas, and clear operation.
`godot/game/player_status_runtime.gd` is the narrow cross-owner boundary that advances the shared
RNG after a damaging hit, applies periodic deltas through native vitals, and projects Moogle's
effective DP to zero while retaining the latest equipment-derived base. The session refreshes that
projection after infliction, equipment changes, clearing, expiry, and snapshot reconstruction
(claim C127). It also projects the live Moogle bit into FFA's normal equipped-action gate: sword
edges are refused, while the source's following directional branch and the native movement owner
remain active (claim C128). `godot/assets/ffa_player_decoder.gd` applies the source's `$c0` Moogle
animation offset while provisioning all sixteen form/direction/step poses; the schema-v2 private
cache retains those palette indices, and `godot/app/player_billboard.gd` selects the live pose
without reopening the ROM (claim C129). Stone does not change that selection: a live supplied-ROM
run proves the source's C-bit clear is dead before the final animation index, so native movement and
its ordinary walking phase both remain active (claim C130, instrument I042).
`godot/game/will_charge.gd` also owns Crystal item `$32`'s exact `$40` fill operation; the separate
subpoint continues through ordinary fixed-tick housekeeping and is not reset by the item effect.
The generalized consumable oracle retains I039's live supplied-ROM Crystal matrix at empty,
partial, and full charge plus an adjacent no-effect control (claim C119).
`godot/game/player_stat_buff.gd` owns the single active `$34-$37` item transaction: four-stat backup,
decoded nibble application, Will-scaled timer, save-time base-stat projection, expiry/level-up restoration,
and load-time transient reset (claim C120). Instrument I040 compares all four live guest/native effects,
including one-active refusal, the 123-byte save boundary, and restore. Derived AP/DP refresh stays in
`ffa_player_combat_inputs.gd`.
`godot/game/npc_status_effects.gd` owns Mute/Sleep's independent global timers, immunity-filtered
runtime-bit writes, and exact selected-action gates; the roster supplies the bounded target collection
and each actor applies the gate after behavior selection. Instrument I041 executes all four guest
spell/item routes and compares their eight-slot filtering, recast, action gates, and retained-bit
expiry against these shipping owners (claim C121).
`godot/assets/ffa_progression_decoder.gd` copies the 101 indexed XP thresholds and four growth rows;
`godot/game/progression_state.gd` owns level/experience/money/script-flag state, while
`godot/game/level_up_state.gd` owns the normal-state threshold gate, post-status/pre-choice level
increment, confirmed growth preview/commit, stat caps, and full HP/MP recomputation;
`godot/game/ffa_window_content_transition.gd` owns the one-content-item-per-tick dispatcher, and
`godot/game/level_up_window_sequence.gd` composes it with bank02's ordered fullscreen status,
explanation, selection, confirmation restore, and post-commit redraw frames. The separate
`godot/app/native_level_up_overlay.gd` only draws that modal state.
`godot/game/npc_death_rewards.gd` owns `processNpcDeath`'s reward-class gate, independent XP/gold
bonus rolls, saturated progression writes, and following chest roll. The roster dispatches that
transaction once per dead runtime object. `godot/game/death_chest_conversion.gd` owns the exact
three-current-spawn-type scan, first-match/default-zero slot rule, zero-script refusal, chest actor
mapping, and nearest-tile position transfer (claim C122). The authored scene still lacks the
room-local spawn-type provider and interactive chest execution needed to call that owner in production.
`godot/game/native_script_events.gd` owns the bounded FFA flag/reward effect boundary, and
`godot/game/native_save_store.gd` owns the versioned native save envelope.
`godot/game/native_save_controller.gd` owns confirmed two-slot menu commands and transactional
rollback around the session's snapshot/restore seams. Schema v4 contains only the adapted durable
player/progression/location projection. On successful load the session retains current RNG and Will
subpoint, sets Will charge to FFA's load-time value 1, rebuilds authored NPC records through the
roster's spawn path, and clears projectile slots; its separate rollback seam restores durable fields
without reconstructing the room. Claim C116 grounds this split in FFA's four SRAM payload ranges.
The C++/SDL path remains an explicit migration
oracle executable; `run.sh` launches the LÖVE2D native scene.

```
  checked-in terrain/rooms/voxels ─► NativeAuthoredWorld ◄── user FFA ROM
                                      │          │                 │
                            authored floors      │       room/player art
                                      ▼          ▼                 ▼
               NativeWorldNavigation ◄── NativeSimulation ◄── PlayerInput
                                      │          ▲
                                      └──► NativeGameSession
                                                   │
                                      NativeWorldWindow ─► Diorama

  AoM archive ─► offline import/compare tools only (never a native runtime input)
```

```
  real ROM ──► SameBoy Core ──────────────────────────► reference picture (160x144 RGBA)
  (+DX IPS)    src/gb/machine.cpp                       the ORACLE, and the "classic" view
                     │
                     │  semantic guest WRAM + loader/presentation watches
                     ├──► app/gameplay_runtime         vanilla: one guest frame per presented step
                     │                                 enhanced: edge scroll states settle in one step
                     ▼
               StateView::sample()          src/game/state.cpp
                     │  Snapshot: room (map, x, y, 80 metatiles), 20 entity slots, player stats
                     │
                     ├──► src/probe/   guest-observation and explicit diagnostic input:
                     │                 room_harvest (coverage DB), session_checks (OAM cross-check),
                     │                 autopilot (state-driven headless menu input),
                     │                 collision_check (is the reimplemented rule right?),
                     │                 trace_points (--trace, guest registers)
                     ▼
          app::build_live_scene()            src/app/live_scene.cpp
                     │  · executed ROM + room WRAM ─► native BG CellArt + index atlas
                     │  · NativeRendererState ─► semantic actors + CPU-owned OBJ atlas/palette
                     │  · loader selectors/events ─► GBC-corrected BG/OBJ palette timelines
                     ▼
     build_room_mesh()  +  build_actor_sprite_batch()    src/world/diorama_mesh.cpp
                     │  active room from semantic WRAM; neighbors from app/rom_room_scene
                     ▼
          app/connected_world                 bounded 5×5 stream in map coordinates
                     │  one independently-paletted WorldChunk per real room
                     ▼
               Diorama::render()            src/render/diorama.cpp + src/render/shaders/
                     │  SDL_GPU/Vulkan, always to a texture
                     │  render/gpu_readback: headless exact blocking · live 3-slot pipelined
                     ▼
               Window::present()            src/app/window.cpp   TAB switches the two views
                     │  default_window_extent(): one 16:9 sizing policy for live + headless
```

Two things follow from this shape and are worth holding onto:

- **The renderer never reads the framebuffer, tilemaps, VRAM, palette RAM, or OAM.** BG presentation
  is reconstructed from the executed image and named WRAM state; OBJ pixels and colours come from
  retained semantic loader histories. Guest video memory appears only in explicit mutation-tested
  headless oracles.
- **The live snapshot is sampled every frame, but static room geometry is retained.**
  `app::LiveGeometryCache` keys the immutable mesh by room tiles, resolved cell art, palette and
  baked AO. Animated BG pixel bytes are deliberately not a mesh input: they update only the active
  chunk's existing GPU texture through `render/terrain_texture_upload`, while all 25 room meshes,
  model buffers and shadow geometry survive. This boundary prevents ordinary two-frame tile
  animation from rebuilding the connected world (issue #73).
- **Gameplay mode is not a view toggle.** `app::GameplayRuntime` owns presented cadence. Vanilla
  exposes every ROM frame; enhanced consumes room-scroll states `$08..$0b` before returning the
  settled destination. Headless tools default to vanilla unless `--gameplay enhanced` is explicit.

## Where things live

| You want to change… | Touch |
|---|---|
| Place geometry in one exact room | `data/diorama/rooms/MM-XX-YY.scene` — every line names cell x,y and its expected metatile; `prop x,y` adds a separately named model on a cell whose ground/support placement is already authored |
| Change reusable outdoor terrain classification | `src/world/outdoor_terrain.{h,cpp}` — the shared metatile classes and the two explicitly identified source slope tiles |
| Change connected overworld elevation | `src/world/cliff_embedding.{h,cpp}` — one map-wide horizontal-component graph and its source-footprint surface profiles; never infer it per room |
| Import/query the remake's AoM world | `tools/import_aom_world.py` writes the private versioned cache; `src/world/aom_world_geometry.{h,cpp}` validates room spans and owns exact visual/collision queries; `tools/compare_aom_world_cache.py` proves the cache against the source archive |
| Choose legal native movement over authored collision | `src/app/native_world_navigation.{h,cpp}` — authored floor/climb queries and FFA fixed-tick movement policy; geometry itself never chooses input priority |
| Own the native remake state | `src/app/native_game_session.{h,cpp}` — the current player/tick/map/room authority, independent of both source runtimes |
| Compose the Godot product and startup flow | `godot/app/native_game_shell.gd`, `godot/game/native_startup_menu.gd`, `godot/app/native_startup_overlay.gd`, `godot/app/native_rom_setup_overlay.gd`, `godot/game/native_save_store.gd`, `godot/game.tscn` — the shell presents bounded ROM/ZIP selection when discovery fails, reloads after exact validation and persisted selection, then composes the pure three-row New Game/two-slot owner, keeps the session process-disabled, and releases gameplay only after all confirm input is released |
| Own the Godot native session slice | `godot/app/native_game_session.gd`, `godot/app/native_menu_overlay.gd`, `godot/app/native_level_up_overlay.gd`, `godot/app/native_ffa_{font,hud_tiles,window}.gd`, `godot/app/native_{message,modal_presentation,status_overlay,will_bar}.gd`, `godot/app/native_status_infliction_{controller,overlay}.gd`, `godot/app/native_room_npc_lifecycle.gd`, `godot/app/native_npc_roster.gd`, `godot/app/native_npc_projectile_roster.gd` — composition of initialization-time FFA assets, canonical new-game player state, authored voxel movement, source-room roster activation, data-driven actor/projectile presentation and ticks, decoded NPC behavior rows, bounded normal/full-Will special attack/first-hit/damage-queue path, Rabite action `$02` projectile spawn, player contact/projectile damage application, one-shot NPC death rewards, zero-HP defeat transition, FFA-shaped level-up and status-infliction transactions, load-time room reconstruction, corrected decoded-font mapping, source `$77-$7f` dialog/level/status frames, player-relative row-0/row-10 placement for dialog types `$06` and `$21`, live status presentation with the source status-bar tile block, source-positioned HP/mana/money fields, and exact empty/partial/full Will tiles; the lifecycle resolves player position through the world owner and clears/rebuilds the shared roster on room changes and save restore; it exposes only startup status and transactional save-command seams to the shell; `godot/game/ffa_window_transition.gd` owns draw/close setup and top-to-bottom visible-row state shared by dialog and status transactions while app overlays draw the reported source-row range, `godot/game/native_player_effects.gd` owns item/spell application order, `godot/game/player_status_runtime.gd` owns cross-owner status consequences, `godot/game/player_status_infliction.gd` owns deferred status scan/dismiss/application state, `godot/game/native_save_controller.gd` owns user-facing save/load execution and a separate non-reconstructing rollback seam, and `godot/app/physical_input.gd` owns OS-key translation; `godot/game/new_game_state.gd` owns deterministic FFA startup fields while the session owns the explicit adapted RNG seed and authored spawn; `godot/game/player_hit_damage.gd` owns shared `playerHit` arithmetic |
| Own the Godot connected voxel topology | `godot/world/authored_world_topology.gd`, `godot/world/voxel_world_preview.gd` — one map-wide support-contour source plus room-owned 1/16 voxel surfaces, shared floor queries, source-to-presentation projection, and the authored native spawn |
| Own Godot authored voxel props | `godot/world/voxel_model.gd`, `godot/world/authored_prop_document.gd`, `godot/world/authored_voxel_props.gd`, `godot/world/authored_voxel_prop_collision.gd`, `data/diorama/native-props.txt`, `data/diorama/voxels/` — bounded MagicaVoxel occupancy/palette decoding, centered 1/16-aligned placement, exposed-face mesh presentation, and a separate solid-footprint obstruction query shared by the native session and editor; interaction and vertical clearance remain missing |
| Decode and run a Godot attack frame | `godot/assets/ffa_attack_frame_decoder.gd`, `godot/game/active_attack.gd`, `godot/game/combat_resolver.gd`, `godot/game/object_collision_direction.gd` — immutable FFA header/program decoding, source item/spell menu selection of nonzero frame families, retained zero-sprite program boundaries, normal/full-Will special holding/standing sword selection and timing, first-hit ordering, and target-to-interactor directional NPC shield blocking before damage RNG (claim C125); `target_state.gd` owns HP, marked damage, cadence, and saved speed; `npc_damage_reaction.gd` owns source hit/recovery transitions and `native_npc_actor.gd` applies their snapping, direction, collision-class, and damage events |
| Dispatch directly ported Godot NPC actions | `godot/game/npc_action_dispatcher.gd`, `godot/game/npc_object_jump.gd`, `godot/game/npc_object_jump_handler.gd` — native no-op entries, turn, reverse, step, player-relative axis-facing `$09-$0d`, speed, face, speed-scaled timed walk-in-place, action `$1b` zero-movement physics/delay refresh, the `$20-$3f` and `$44-$5f` common wrappers, and the `$64-$7f` objectJumpHandler wrappers (including Rabite `$6c-$7b`); `npc_object_jump.gd` is the single `$7647` profile authority and exposes the aliased `$50-$5f` streams used by the high families |
| Port `$90-$9f` cadenced NPC motion | `godot/game/npc_cadenced_motion.gd`, `godot/game/npc_high_motion_self_test.gd`, `godot/game/native_npc_actor.gd` — exact bank03 68-byte delay stream, runtime `+7` counter, delay 1/4 cadence, shared phase-zero `$5499` preflight, aliased `$50-$5f` profile dispatch, and modulo-256 local-coordinate toggles |
| Port `$b0-$bf` melee NPC motion | `godot/game/npc_melee_motion.gd`, `godot/game/npc_high_motion_self_test.gd`, `godot/game/native_npc_actor.gd`, `godot/app/native_npc_roster.gd` — exact bank03 35-byte phase stream, runtime `+3` pending pose, six NPC_DATA pose bytes, shared phase-zero `$5499` preflight, aliased `$50-$5f` profile dispatch, and returned-phase local-coordinate toggles at 9 and 27 |
| Present LÖVE NPC action poses | `love/game/npc_actor.lua`, `love/assets/npc.lua`, `love/render/{sprite_geometry,sprite_gpu}.lua` — consume the runtime `+3` pose selector on the ready tick through the six decoded NPC_DATA bytes, decode the selected metasprite row, and refresh its world-space opaque mesh when an action changes facing |
| Resolve LÖVE projectile shield protection | `love/game/player_shield_block.lua`, `love/game/projectile_runtime.lua` — apply FFA's player-facing/directional and elemental shield gate before projectile damage and random-byte consumption |
| Port the shared NPC collision-gated movement | `godot/game/npc_collision_adapter.gd`, `godot/game/npc_collision_adapter_self_test.gd`, `godot/game/native_npc_actor.gd` — exact bank03 `$5499` offset lookup for `$90-$9f`, `$b0-$bf`, and `$c4-$df`, explicit room-local source bytes, nearest 8-pixel conversion, direction transform, collision-field bounds, mode gates, map-room translation for authored-floor occupancy, collision-low-nibble clear/restore, wrapper `$a4-$bf` pointer selection for `$c4-$df`, signed `$7fac-$7ffd` gridless displacement, and `$80` completion |
| Present a Godot FFA actor | `godot/assets/ffa_npc_decoder.gd`, `godot/app/npc_billboard.gd`, `godot/app/native_npc_roster.gd` — initialization-time NPC_DATA/2bpp decoding, per-tile OAM X-flip, and billboard presentation for the authored actor kinds; `godot/game/native_npc_actor.gd` owns authored gameplay position, modulo-256 local-coordinate presentation, direction, pose selection, behavior/action state, and unsupported-action reporting |
| Present Godot player status visuals | `godot/app/player_billboard.gd`, `godot/app/dark_world_presentation.gd`, `godot/game/player_status_presentation_self_test.gd` — cached normal/Moogle pose and Dark OBP1 variants plus the source-derived authored-world background/ambient/direct-light response; the session supplies only the authoritative status byte |
| Present and simulate a Godot FFA projectile | `godot/assets/ffa_projectile_decoder.gd`, `godot/app/projectile_billboard.gd`, `godot/game/npc_projectile.gd`, `godot/app/native_npc_projectile_roster.gd` — setup-time decoding of all 40 type-table/2bpp definitions and null-terminated movement/attack patterns, shared-scale enemy `$62` cardinal, `$72` aimed free-direction, and `$60` owner-relative melee paths, three-slot lifetime, authored-floor collision, and direction-bearing player-hit events |
| Exercise representative NPC fixtures | `data/diorama/native-actors.txt`, `godot/app/native_npc_roster.gd` — checked-in test fixtures retain named NPC_DATA mapping and high-selector coverage only; they are not read by the shipping session. `godot/game/native_npc_actor.gd` owns individual behavior and private modulo-256 toggles. |
| Construct room-local NPCs | `godot/game/native_room_spawn_transaction.gd`, `godot/game/native_npc_runtime_factory.gd`, `godot/app/{native_room_npc_lifecycle,native_npc_roster}.gd` — execute the selected source columns in count/location/actor order, pair empty-room runtime slots `0..7` with FFA object IDs `$07..$0e`, preserve source's south initialization direction and two `spawnNPC` random rolls, then bind the resulting actors to the same tick/reward/target/presentation roster used by the native session. The lifecycle activates or clears that roster from the player's room and rebuilds it on a successful durable restore. The roster requires a real source placement verdict for random locations; authored-floor occupancy is not a substitute. |
| Decide random room NPC placement | `godot/assets/ffa_map00_collision_decoder.gd`, `godot/game/native_room_spawn_placement.gd` — retain map-$00's 256 static RLE room grids and metatile attribute words in the private bundle, then reproduce `checkNpcPotentialPlacement`'s two-horizontal-metatile collision rule, map-$00 encoding-zero door path with the preserved NPC-type C register, mode branches, clamping, and four-tile player exclusion. This owns the source verdict only; session activation/presentation is still separate. |
| Model Godot NPC runtime state | `godot/game/target_state.gd` — bounded WRAM/stat-field model with distinct behavior-delay (+1), pending-pose (+3), action-counter (+7), and damage/knockback (+8) bytes plus the evidenced caller-supplied deferred-damage application; these transient records are rebuilt rather than saved (claim C116) |
| Select a Godot NPC behavior | `godot/game/npc_behavior.gd`, `godot/game/rabite_behavior.gd` — FFA-evidenced delay, per-NPC proximity/HP selector, and setup-decoded behavior-table action selection; `native_npc_actor.gd` composes its result with every statically referenced behavior-table action family, while live actor-species/oracle parity remains a separate evidence gap |
| Preserve Godot player vitals | `godot/game/player_vitals.gd` — current/max HP addresses and saturating player subtraction; initialization and death policy remain session owners; contact cooldown remains session state |
| Resolve Godot FFA shield and damage arithmetic | `godot/game/object_collision_direction.gd`, `godot/game/player_shield_block.gd`, `godot/game/player_shield_contact_reaction.gd`, `godot/game/{weapon,magic}_damage_resolver.gd`, `godot/game/ffa_player_combat_inputs.gd` — one direction rule, contact/projectile shield gates, the exact contact timer/collision/push/direction transition, physical and magic defense, source spell/book AP derivation, immunity/weakness, Will, and injected-RNG queue arithmetic; the session currently composes only the physical path before damage RNG, while actor/roster/player owners apply the reaction (claims C125/C126; instrument I035) |
| Own Godot FFA will charge and RNG state | `godot/game/will_charge.gd`, `godot/game/ffa_random.gd` — exact gauge accumulation/consumption and ROM-table random transition; new-game state supplies player Will and the session supplies the decoded table plus an explicit deterministic zero-pair native policy because FFA's title seed varies with save-integrity register results and VBlank timing |
| Derive Godot FFA combat equipment inputs | `godot/game/ffa_player_combat_inputs.gd` — current equipped weapon AP/element/bonus masks, shield block elements, helm/armor DP, special-state AP adjustment, the non-mutating temporary AP/DP projection used by level-up dialog `$1a`, and the source's armor-twice elemental-resistance behavior, refreshed from decoded definitions after every selection/stat/load transition (claims C117/C123/C125) |
| Decode and own Godot FFA inventory | `godot/assets/ffa_item_decoder.gd`, `godot/game/inventory.gd`, `godot/game/item_effects.gd`, `godot/game/spell_effects.gd`, `godot/game/native_player_effects.gd`, `godot/game/player_vitals.gd`, `godot/game/player_mana.gd`, `godot/game/player_status.gd`, `godot/game/player_status_runtime.gd`, `godot/game/will_charge.gd`, `godot/game/player_stat_buff.gd`, `godot/game/native_menu.gd` — initialization-time bank-02 item/spell/equipment table copy and native sixteen-item/eight-spell/twelve-equipment state with spell IDs `$01..$08`, unified item IDs `$09..$41`, bit-7 multi-use markers, first-empty insertion, usage counts, non-compacting removal, category-validated equipped gear, cohesive Cure/status/Crystal/timed-buff effect application, Moogle's active zero-DP projection, adapted C/V-key paths, and the adapted M/Z/X item/magic/equipment/system menu; persistence execution remains separate in `native_save_controller.gd` |
| Decode and run Godot FFA progression | `godot/assets/ffa_progression_decoder.gd`, `godot/game/progression_state.gd`, `godot/game/{level_up_state,level_up_window_sequence,ffa_window_transition}.gd`, `godot/game/npc_death_rewards.gd`, `godot/assets/ffa_npc_chest_script_decoder.gd`, `godot/game/native_npc_chest_script_runner.gd`, `godot/app/native_level_up_overlay.gd` — supplied-ROM threshold/growth copy, durable XP/level state, independently randomized enemy XP/gold awards, all 26 source death-chest program control flows, normal-state threshold gate, confirmed modal growth, capped stats, filled recomputed HP/MP, source-positioned drawing-only presentation, the live-oracle-matched 160-event level-up window route through status-preview refresh and final redraw, and `$1c` fanfare playback with preceding-track restoration (claims C117/C118/C133, instrument I037) |
| Initialize a Godot FFA new game | `godot/game/new_game_state.gd`, `godot/game/inventory.gd` — canonical HP/MP, four distinct stats, empty carried inventories, directly equipped Broad Sword/Bronze Armor/Bronze Shield/Bronze Helm, derived AP/DP, level/XP/money/status/Will, and all sixteen cleared script-flag bytes; `src/app/new_game_state_oracle_main.cpp` invokes the byte-identical guest routines and `tools/check_new_game_state_oracle.py` compares the complete native projection with mutation coverage |
| Poll physical player controls | `src/app/player_input.{h,cpp}` — one keyboard/gamepad mapping consumed by both the embedded oracle and standalone native state owner |
| Schedule and present native play | `src/app/native_world_window.{h,cpp}`, `src/game/timing.h` — SDL events, the current one-tick-per-DMG-frame scheduler, camera, bounded room-change streaming, and window presentation; no source runtime dependency |
| Own the native hand-authored world | `src/app/native_authored_world.{h,cpp}`, `src/world/authored_world_geometry.{h,cpp}` — checked-in terrain/scene loading, base floors, support/climb queries, FFA-ROM room-art assembly, and source-to-world player projection |
| Convert exact AoM triangles for offline comparison | `src/world/aom_world_render_mesh.{h,cpp}` — bounded cache selection; never a native runtime input |
| Decode the native FFA player | `src/app/native_player_presentation.{h,cpp}` — ROM metasprite/tile-order/2bpp decoding plus FFA coordinate-derived walk phase; no guest video or state inputs |
| Run or probe the native world | `src/app/native_world_probe_main.cpp`, executable `ffa-native-world` — FFA-ROM plus checked-in authored data to a PNG or `--play` standalone window; `--colors reference|dmg` selects the authorial or grayscale native grade; C++ development oracle beside the Godot product |
| Change reusable room-pattern detection | `src/world/room_patterns.{h,cpp}` — composes named models from local tile neighborhoods and samples the immutable world embedding; exact room scenes override placements but not shared surfaces |
| Sculpt an object by hand | a `.vox` in `data/diorama/voxels/` (MagicaVoxel, or `tools/vox/weave.py` from a text plan) — also hot-reloads |
| How a placement keyword behaves | `src/world/metatile_shapes.cpp` (parser), `src/world/room_scene_geometry.cpp` (manual levels/planes), `src/world/diorama_mesh.cpp` (room assembly), `src/world/voxel_surface_mesh.cpp` (only exposed faces of authored voxels) |
| Camera pose and its resolved basis | `src/render/camera_view.{h,cpp}` |
| What the camera follows and how it moves | `src/render/camera_rig.{h,cpp}` |
| Which adjoining rooms are resident | `src/app/connected_world.{h,cpp}` — active live room plus ROM-backed neighbors, all in map coordinates |
| Assemble renderer inputs from live or ROM state | `src/app/live_scene.{h,cpp}` — the one scene-building seam shared by headless and interactive paths |
| Actor ownership, pose, metasprite table selection | `src/app/native_actors.{h,cpp}` — observes `setMetaspriteForObject` before shadow OAM emission; `--check-native-actors` is its OAM oracle |
| Native actor/OBJ lifecycle and strict oracle | `src/app/native_renderer_state.{h,cpp}` — owns actor selection, tile-atlas, and palette presentation histories; `main.cpp` only binds and passes their products to scene assembly |
| Coherent guest/native save states | `src/app/native_renderer_checkpoint.{h,cpp}` — saves and restores the three retained presentation histories beside the SameBoy state, bound to that exact state and executed ROM; missing, stale, corrupt, or obsolete sidecars are refused before live owners change |
| OBJ tile pixels and upload provenance | `src/app/native_obj_atlas.{h,cpp}` — validates the six-byte guest queue at VBlank, commits only the consumed prefix, and semantically seeds legacy states without reading OBJ VRAM |
| OBJ colours and retained/raster presentation | `src/app/native_obj_palette.{h,cpp}` + `native_obj_palette_checkpoint.cpp` — observes DX palette-copy boundaries, retains prior semantic bytes, and records the LCDC buffer's ordered palette transitions at their exact guest scanlines (up to all 16 effect entries); palette RAM is only its strict oracle |
| Vanilla vs enhanced cadence | `src/app/gameplay_runtime.{h,cpp}` — the host scheduler boundary; no renderer code decides gameplay mode |
| Reconstruct a non-active room's art and DX palette | `src/app/rom_room_scene.{h,cpp}` — shared by live streaming and `--rom-room` |
| How a pose becomes a picture | `src/render/diorama.{h,cpp}` composes passes; `src/render/projection`, `lighting`, and `shadow_map` own their math/resources; `src/render/shaders/` owns surface evaluation |
| Upload an animated active-room BG frame | `src/render/diorama_terrain_updates.cpp`, `terrain_texture_upload.{h,cpp}` — texture-only lifetime; it must not rebuild room meshes or the connected stream |
| How an offscreen texture reaches the host | `src/render/gpu_readback.{h,cpp}` — exact blocking captures for headless evidence and a three-slot non-blocking pipeline for live play |
| What state the port can see | `src/game/state.{h,cpp}` — add the symbol to `bind()`, it is fatal if missing |
| ROM-side tables (maps, metatiles, collision) | `src/world/rom_data.cpp` (C++) and `tools/extract/ffa_rom.py` (Python, the verified pipeline) |
| Guest machine, save states, the hook plumbing | `src/gb/machine.cpp` (SameBoy is a submodule and is **unmodified**; address-filtered semantic watches compose with the general diagnostic hook) |
| Differentially execute NPC speed and high-motion actions | `src/gb/machine.{h,cpp}` owns opaque same-ROM logical checkpoints and CPU-step-bounded invocation; `src/hooks/npc_action_fixture.{h,cpp}` owns isolated guest mutation, including a poisoned runtime speed for `$0f`; `src/probe/npc_action_trace.{h,cpp}` owns read-only JSONL with separate runtime/default speeds; `src/app/npc_action_oracle_main.cpp` composes those peers; `godot/game/npc_action_oracle_runner.gd` supplies the decoded default to `FfaTargetState` and drives the production actor; `tools/check_npc_action_oracle.py` builds and compares both traces. `main.cpp` is not involved. |
| Place normal attack records | `godot/game/attack_record_placement.gd` owns player-relative signed offsets, byte-wrapped source placement, sprite-selector direction, and collision preflight. Queries retain the player's source-room anchor even when an offset crosses an authored seam. The executor spawns follow-up records before placing their parent, retires blocked records, and restores runtime slots on failed queries. State 2 owns moving placement; Fire state 7 owns its separate target-relative entry. |
| Sustain stationary full-Will sword | `godot/game/standing_sword_special.gd` owns held-A release and timer expiry independently of individual attack slots. `player_attack_objects.gd` loops state-3 records and applies only their follow-up control bit after entry. `native_player_attack_runtime.gd` selects standing versus flying from the decoded initial control and keeps either lifecycle scheduled through object retirement. `godot/app/native_attack_step.gd` publishes source-ordered collision events separately from retained render probes, completes launch/continuation dispatch, and presents hit/completion audio. The session publishes launch without a second same-frame executor tick; entered player attack state also schedules an empty executor's completion. |
| Steer Ice's native projectile | `godot/game/steerable_attack_motion.gd` owns bank01 state 8; the attack runtime supplies the full held low nibble separately from facing priority. Normal placement derives record direction from `sprite_selector & 0x7f`, never `control`, and supplies the initial source coordinates. The executor applies the motion owner's removal decision through its existing inactive-slot transition. `tools/check_player_attack_oracle.py` verifies accepted/rejected source entry and subsequent state-8 ticks. |
| A ROM routine reimplemented in C++ | `src/hooks/overrides.cpp` — add it to `routines()`, then `--override <sym>=verify` |
| CLI flags, headless paths, the live loop wiring | `src/main.cpp` |
| Keys and the window | `src/app/window.cpp` — owns the shipping 16:9 extent; the 160×144 reference view remains integer-scaled and letterboxed rather than stretched |
| Finding and loading the diorama's assets | `src/app/scene_assets.{h,cpp}` — ROM tables, manual room scenes and models, in one place |
| Recording rooms for the coverage DB | `src/probe/room_harvest.{h,cpp}` — what `tools/coverage.py` reads back |
| Checks that run beside a session | `src/probe/session_checks.{h,cpp}` — the OAM cross-check |
| State-driven headless opening | `src/probe/autopilot.{h,cpp}` — title/new-game presentation presses and symbol-driven Boy/Girl name-entry confirmation |
| Does a reimplemented rule match the game? | `src/probe/collision_check.{h,cpp}`, `scripts/check-collision.sh` |
| Watching guest registers at an address | `src/probe/trace_points.{h,cpp}` — `--trace <sym\|$hex>`, read-only |

`main.cpp` is still a critical legacy monolith. It used to be the only place that knew about everything; the pieces that
are EVIDENCE rather than plumbing have moved to `src/probe/`, asset loading to
`src/app/scene_assets`, and the shared live/ROM scene assembly to `src/app/live_scene`. What remains
in `main.cpp`: `parse_args()`, `report_tuning()` (`--tune`), the headless `--diorama` block, and at
the very end the live loop, where `win.set_alt_view(...)` refreshes a `LiveScene` and renders it.

**`src/probe/` does not write guest memory or install mutating guest hooks.** `trace_points` reads
registers in SameBoy's execution callback, which fires *after* the opcode's `cycle_read`, so it
costs the guest nothing and claim C023 does not apply to it. `autopilot` is the explicit diagnostic
input driver: it may call the machine's public button-input seam, but it does not forge menu state
or write WRAM. Anything that needs to change guest state directly belongs in `src/hooks/`, not here.
Note that `--trace`, `--override` and the collision oracle all want the one execution callback,
so they refuse to run together rather than letting one silently win.

`Machine::GuestCheckpoint` is a quiescent logical guest checkpoint, not a presentation snapshot.
It transactionally restores SameBoy state plus the host frame/button mirrors only for the same ROM
load. Installed callbacks survive, but their captured observer histories do not rewind; the
framebuffer is stale until another rendered frame. The NPC fixture therefore resets its own counters
after every restore. `invoke_guest()` retains the routine's memory writes while restoring its
synthetic return-address bytes and caller registers on success; a timeout is undefined guest state
and must be followed by checkpoint restore.

## Conventions you will otherwise re-derive

**World space.** One metatile = 16 guest pixels = **1 world unit**. A room is 10 x 8 units.
`x` grows east, `z` grows south, `y` is up. `screen_px / 16.0` converts directly in both axes.
The camera sits on **+z** looking down and north, so "facing the camera" means +z.

**The shipping sun is north-west/top-left.** `render::make_lighting_frame()` places the shared key
at world `-x, +y, -z`: top-left in the yaw-zero camera. Both Lambert shading and the 1024x1024
shadow camera consume that one frame. North-facing cliff walls live in the terrain stream, so their
shadow travels south-east onto the visible lower ground rather than north onto the raised cap.

**Actor baseline and OAM bias.** OAM's visible pixels begin at raw **(x - 8, y - 16)**, but the
entity WRAM `x`,`y` match the metasprite's raw OAM anchor: `x` is its horizontal centre and `y` is
its 16px baseline/foot. Do not subtract or add the hardware bias when mapping an entity into world
space. Slot 8 in map `$00` room `(7,5)` proves both OAM pieces and WRAM carry raw `y=49`, while its
visible pixels occupy rows 33..48. `actor_terrain` separately ports setFrameForObject's native vine
predicate: sample `(y >> 3) - 1, x >> 3` and test metatile attribute `$0800`. Only a positive result
may enter an authored climb corridor; ordinary actors standing over the same source-space line use
the horizontal support beneath their foot.

**Tile atlases.** 128x256 R8, one byte per pixel holding a colour **index 0-3**, never a colour.
16 slots across, 32 down = 256 slots per VRAM bank, bank 1 stacked under bank 0 (slot = `tile +
256*bank`). BG honours LCDC bit 4 ($8000 vs $8800 addressing); **OBJ always uses $8000**, so the two
atlases are genuinely different whenever the BG is in $8800 mode. `NativeObjAtlas` owns raw 16-byte
OBJ tiles, decoded pixels, validity and provenance; guest OBJ VRAM is only its mutation-tested
diagnostic oracle. `NativeObjPaletteState` similarly owns the retained DX palette-copy timeline.
Palette resolution happens in the fragment shader. Raster-active intervals carry the captured
timeline of up to 16 ordered palette transitions plus each actor fragment's original 160x144 guest
scanline Y; an incomplete timeline is rejected quietly after its first error instead of pretending
one uniform palette is exact.

**Billboards are free of the camera.** A character's quads all share one world position (its feet)
and differ only by camera-space offsets applied in `sprite.vert` using the resolved camera-right
and camera-up axes.
So the camera can be moved or rotated without touching the sprite builder. The terrain's
`face=camera` uprights use the same camera-right basis in the terrain shader, so their mesh stays
static while their plane turns with the room camera.

**Visible stairs carry sprite feet.** A `model ... surface=walk` placement fills the room mesh's
160×128 surface grid from the exact occupied voxel columns that the model renders. `build_actor_sprite_batch`
samples that grid at each semantic WRAM entity foot anchor and raises both billboard and contact
shadow by the same amount. This is visual
elevation only: ROM collision still decides whether an entity may stand
there. No non-stair model gets a surface unless its author explicitly opts in, so furniture does not
silently become a floor.

**The camera is a rig, not a pose.** `render::Camera` is only where the eye is: an orbit about a
target, `eye = target + distance * (cos p sin y, sin p, cos p cos y)`, with **distance 0 meaning
first person** — the eye is the target and the same two angles say which way it looks.
`render::CameraRig` is what turns live state into one of those, in three modes (`room`, `follow`,
`first`) with the viewer's own yaw/pitch/zoom on top. `camera_basis()` resolves a pose into
eye/forward/right/up and is exposed precisely so it can be tested without a GPU.

All three live camera modes anchor to the player's **own semantic billboard**. Every on-screen entity
is already one object before geometry is built, so touching sprites from two nearby characters cannot
merge. `build_actor_sprite_batch` derives X/Z once from slot 4's stable WRAM entity position, projects
the feet onto the room's visible walk surface to obtain Y, and hands that complete X/Y/Z anchor through
`app/live_scene` to `CameraRig`. The camera therefore rises with a terrace instead of continuing to aim
at level zero. A missing player and a player on level zero preserve the historical room framing.
The foot remains at that shared world anchor, while pixel offsets follow camera-right and camera-up. World
`+Y` made a physically vertical card but the pitched view foreshortened it until it looked laid
down; screen-upright artwork with world-anchored feet is the intended HD-2D contract.

**An override cannot cancel an instruction.** SameBoy's execution callback fires AFTER the opcode
is fetched, and the interpreter runs that opcode as soon as the hook returns. So a whole-routine
override works by answering the FETCH at the entry point with `$c9` (the read-memory callback) —
the hook does the work, the synthesised `ret` returns. The ROM is never written to. A fetch is told
apart from a data read by the program counter, which during a fetch has already stepped past the
byte being read.

**A native body proven identical per call is still not transparent.** Registers matching says
nothing about cycles, and FFA's per-frame tile copying is gated on `rLY` — so a routine replaced by
a 16-cycle `ret` lets the frame do more work, and the world diverges within a few hundred frames
(claim C023, issue #35). `verify` is the correctness gate; transparency is a separate, unsolved
question.

**A character is one semantic object.** `setMetaspriteForObject` supplies its exact two-tile table
selection. One `ActorSprite` enters and one billboard comes out. The retired touching/nearest-OAM
grouping path remains callable only as a diagnostic oracle and unit-test regression fixture.

**The shipping outdoor world has one global topology and one validated metric calibration.**
`CliffEmbeddingLibrary` decodes all 256 rooms of map `$00` before rendering any one of them. It labels
horizontal components in map coordinates, derives directed upper-to-lower relations from complete
cliff/vine runs, rejects cycles and components with no descending path to the boundary base, then
assigns minimal integer ranks to prove the order. `data/diorama/terrain/00.plateau-heights` then
identifies every elevated component by one FFA map-space anchor and supplies its authored metric
height. Missing, duplicate, misplaced, and order-reversing anchors refuse load. The picture's number
of cliff rows is not geographic height. A directly owned run retains one source-textured profile
between calibrated endpoints, then the outdoor projection is inverted as
`world_z = source_z + height`: constant-height ground becomes a shifted horizontal cap and a source
ribbon whose height falls with Z becomes a steep face. East/south edge ownership closes each
neighboring profile disagreement exactly once, including when its neighbor belongs to another room.
`RoomMesh::project_guest` and static model placement use the same transform, so game actors and art
cannot remain on the retired ramp. Every streamed room samples this immutable result, so elevation
and seam ownership cannot restart at a room boundary.

`flat`, `upright`, `cross`, `hidden`, and `model` remain the scene primitives. Exact `.scene` files
own landmark composition; patterns own only reusable semantics such as trees, bushes, fences, and
same-cell props. Source cliff art is deformed in place rather than replaced by a generic wall card or
generic grass. Baked cliff shadows remain source art. The two source metatiles explicitly classified
as slopes opt into the same profiled surface path; no ordinary walkable neighbour is inferred into a
slope. AoM calibrates reviewed numeric proportions offline, but no AoM mesh, texture, material,
collision, archive, or generated conversion is a runtime input.

**Terrain layouts are explicit diagnostics, not shipping inputs.**
`data/diorama/terrain/MM-map.terrain` can own
each closed plan-view support once in map coordinates; `TerrainLayoutLibrary` clips that polygon
into every room view it crosses. Room files `MM-XX-YY.terrain` own only their complete source-art
level rows, multi-row facade strips, and guest-2D to world-3D climb links. They are rejected if they
try to own a support fragment. `terrain_polygon` is the one rectangle-clipping implementation used
by both loading and cap tessellation. A derived room-boundary edge is open only when sampling across
it remains inside the map polygon, and loading fails unless the adjacent room has the same reversed
edge at the same level. Thus a real contour end on a room line receives a wall, while a cliff that
crosses that line does not gain a seam.

Within that diagnostic, a `support NAME level=N ...` outline remains the topology authority:
`terrain_support_geometry` triangulates and clips its cap per source-art quadrant,
`apply_manual_levels` queries that same polygon for walk height, and `facade-support` derives each
wall top from named outline edges. `vertices=N,...` may condense collinear boundary edges so source
art columns and geometric edges need not have the same count; skipping a turn is rejected. An
ordinary fallback support closes remaining contour edges to its adjacent support or level zero,
using the support's named live wall metatile. `closure=facades`, or a room overlay's
`support-closure NAME facades`, instead makes FFA facade strips the complete visual authority;
collision continuity is unchanged. Generic skirts repeat their metatile once per world cell at a
fixed scale and clip a fractional final cell; they never fit one picture across an arbitrary edge.
Collinear outline vertices are retained because separate source columns may own them even though cap
tessellation can omit them. Clockwise authoring is required so edge numbers cannot silently change.
The level-zero ground picture
continues underneath an elevated layer, so the outside of a concave cap reveals lower terrain rather
than the renderer's clear colour.

Connected contour surfaces keep the shared 1/16-cell voxel grid for cap selection and wall emission.
Support caps select whole voxel-top faces by exact polygon coverage while preserving the authored
projected area. `terrain_wall_geometry` turns every facade/closure edge into axis-aligned vertical
faces on that same lattice; diagonal contours become deliberate voxel staircases rather than hidden
planar geometry. Voxel size does not reduce texture resolution: authored facades map their complete
source strip across the corresponding path, while generic closures repeat live FFA cliff art at one
metatile per cell. Each voxel face samples only its matching source pixel. Fractional authored
spans are quantized to the lattice, so no terrain wall can introduce a second sub-voxel scale. The
authored X/Z polygons and Y elevations remain authoritative, including across room seams.

`tools/validate_native_world_manifest.py --rom <base-ffa-rom>` is the coverage audit for this
boundary. It derives the playable room/cell denominator from the base ROM, counts native terrain
views, semantic level cells, support-cap voxel equivalents, placed model instances, and reusable
model voxels separately, and deliberately excludes `shapes.txt`, AoM caches, and DX input. The
current audit is 13/1068 playable room views; this is a coverage measure, not a claim that the
remaining world is already authored.

The rejected map `$00` hypothesis has eight map-space support loops. Five connected loops occupy
five room views: the level-3 eastern contour conserves 29 cell² across two rooms, the southeast level-1
contour conserves 9.5 cell² across four, and the northwest level-1 contour conserves 14.5 cell² across two. Room
`(7,5)` sees four supports with areas 8/6/13/2 cell² at levels 4/5/3/1. Its lower-east outline
contains the source's vertical → diagonal-in → diagonal-out → horizontal V; five facade arcs consume
all 39 cliff-art cells across 14 support-derived segments. Room-level facade ownership prevents the
other collision edges from becoming freestanding visual towers. Five vine links interpolate
between elevations. `TerrainLayout` contains
repo-authored or ROM-derived numeric topology; the FFA ROM remains the source of pixels, collision
semantics, and connected relative contours, while AoM is an independent visual reference. Map `$00`
room `(7,6)` sees the exact 5.5-cell² northwest contour—west
boundary, south run, diagonal shoulder, and east return—plus 2 cell² of the southeast contour.
The `$51/$52` and `$6e/$69` strips paint those real facades instead of the generic pattern flattening
the contour into a six-cell rectangle. The same layouts build terrain and back
`RoomMesh::project_guest`; `actor_terrain` decides from native semantics whether that projection may
use a climb link. A dot in a level row means
no horizontal support when that elevation has no authored outline.
The other three loops are room `(7,4)`'s FFA-shaped disconnected platforms (20 cell² total, levels
4/5/6). Its complete eight-row room topology preserves stable facade/climb support names; the
connected contour solver independently reproduces its 10/6, 6/4, and 4/5 area/level pairs. `$34`
and `$64` are cliff-family facade cells in
the shared classifier, so the offline wall-footprint filter and runtime wall-art resolver agree.
`tools/generate_ffa_world_terrain.py` measured the complete source picture as a falsifiable metric
hypothesis: 15 horizontal components, 5,358 FFA cliff/vine cells, and 22 directed facade candidates.
Loading its pictured-depth levels produced giant walls, disconnected platforms, and holes. The
shipping `cliff_embedding` reuses the globally connected ordering evidence. On the real map,
pictured depth is not the assigned height difference; ordinal ranks remain acyclic and span levels
0..4. The authored metric calibration spans 0..9 and is accepted only when all 14 elevated components
are named exactly once and all 22 relations still descend. The product loads neither the generated
cache nor committed room terrain overlays.

Room `(7,4)` is the visual regression. Its actual oblique and top-down Vulkan captures preserve the
FFA platform footprint while long cliff pictures span the full transition between calibrated
endpoints. There are no repeated standing wall cards, background holes, or freestanding support towers.

AoM/Vita is an offline reference only. `tools/compare_runtime_aom.py` composes three provenance-
distinct panels: the trusted FFA source map, an actual shipping-renderer PNG, and a bounded connected
AoM room-state neighborhood. Each decoded SMDL is clipped to its named map cell before selecting the
window, so a global-span room state cannot duplicate geometry. The island sequence was previously
misread because the tool selected only `M0000_07_04`; the corresponding islands continue south in
`M0000_07_05` and `M0000_07_06`. The corrected center-`(7,5)`, radius-one view selects exactly 9
cells and 5,954 triangles. `map_world_correspondence.py` extends that exact mapping to 256/256 FFA
rooms with identical panel bounds, while `measure_aom_height_reference.py` samples collision only
inside each named room before validating all 14 authored plateau heights. This is not one simultaneous
Vita frame. No SMDL mesh, SCOL floor, material, texture, archive, or generated conversion enters
`SceneAssets` or the product renderer. See `docs/terrain-generation.md`.

`offset-x`/`offset-z` moves an explicitly named model rather than inferring support from neighbours.
`prop x,y $NN model ...` is the deliberate same-cell overlay: the ordinary cell placement owns the
ground or supporting cliff, while each prop names another `.vox` file. Props do not group cells,
replace floors, create walk surfaces, or infer their palette. A `paint=game palette=$NN` prop names
the live room metatile whose four colours paint its already-authored voxels. Pattern synthesis uses
this for the tree-on-cliff composite without baking a tree into the wall or consuming another Game
Boy cell. Pattern scenes deliberately leave unmatched artwork flat; their matched/unmatched
denominator is a `world` debug diagnostic, while a missing placement in an exact `.scene` remains a
warning.
An exact `flat floor=$NN` placement can still replace one explicitly authored cell; reusable cliff
shadows are not cleaned globally because they are part of the Game Boy contour footprint.

**TAB is not Select.** TAB switches the view only; Right Shift is Select. A hotkey that is also a
game button presses the button too — that bug has been shipped once already.

**The player is entity slot 4**, collision byte `$c9`. Not slot 0.

**DX is the target, and it lays rooms out identically — with one known exception.** The coloured
image is what the port aims at; the base ROM is the collision ground truth. Room metatile INDICES
are the same on both — claim C024: 9 of 10 rooms walked on BOTH images loaded identical indices,
and 58 of 62 rooms agree with the ROM exactly — so an exact room-scene cell names the same source
picture on either image. The exception is map `$07`, and the trap below says why it matters more than
one map should: the patch RELOCATES room data, it does not only edit tables in place. What is NOT
the same is colour, and colour is per SCENE: it has to be read from the running DX game, which is
why the harvest now records it.

## Commands

```sh
# build (C++23, SDL3 3.4+, CMake 3.24+)
CXX=clang++ cmake -S . -B build -G Ninja
CCACHE_DIR=build/ccache cmake --build build -j"$(nproc)"
ctest --test-dir build -E tidy && ./build/ffa --selftest   # fast inner loop (<1s)
ctest --test-dir build                                      # full gate (includes clang-tidy ~45s)

# byte-identical live guest vs Godot reference actor: 60 high actions × 4 directions × 2 verdicts
python3 tools/check_npc_action_oracle.py

# play, keeping the battery save and an input log (scratch/saves/)
./run.sh
./scripts/explore.sh --dx          # play and harvest every room you walk into
# prove normal child statuses and the clean Ctrl-C/130 launcher boundary
python3 tools/check_bootstrap.py
# deliberate Godot passthrough uses an explicit separator; unknown launcher options fail
./run.sh -- --fullscreen

# one headless diorama frame from a save state — the fastest look at a render change
./build/ffa --load-state scratch/saves/ffa.state --frames 1 --diorama scratch/screenshots/x.png
./build/ffa --dx --load-state scratch/saves/dx.state --frames 1 --diorama scratch/screenshots/x.png

# the same frame from each camera: the whole room, behind the player, through their eyes
./build/ffa --load-state scratch/saves/ffa.state --frames 1 --camera-mode follow --diorama a.png
./build/ffa --load-state scratch/saves/ffa.state --frames 1 --camera-yaw 90 --diorama b.png
./build/ffa --load-state scratch/saves/ffa.state --frames 1 --camera 89,60,10 --diorama c.png

# weave a voxel model from its text plan (or just edit the .vox in MagicaVoxel)
python3 tools/vox/weave.py data/diorama/voxels/src/stool.vxt
# prove generated models still match their reviewable source plans, without rewriting them
python3 tools/vox/weave.py --check data/diorama/voxels/src/*.vxt

# what the current room contains and what is still unauthored
./build/ffa --load-state scratch/saves/ffa.state --frames 1 --tune

# put the machine in ANY of the 1100 rooms by handing the ROM a script it runs itself
./build/ffa --headless --dx --goto 8:1,4 --goto-script --screenshot scratch/screenshots/x.png
#   --goto alone does NOT reprogram palettes; --goto-script runs the real six-step load.
#   --frames COMBINED with --goto-script breaks the warp — the game ends up somewhere else.

# the whole world as one picture, from the ROM, on the CPU — no GPU, no save state
python3 tools/extract/contact_sheet.py --out scratch/screenshots/sheet.png --cols 6
python3 tools/extract/contact_sheet.py --pick uniform --out scratch/screenshots/sheet-u.png
# one connected 3x3 neighborhood centered on map $00 room (7,4)
python3 tools/extract/contact_sheet.py --map 00 --center 7,4 --radius 1 \
    --out scratch/screenshots/map-00-07-04.png

# one room, decoded and drawn from the ROM in DX colour (both encodings).
#   --map is HEX in EVERY tool now (ffa_rom.map_arg). It used to be int(s,0) in three of them and
#   int(s,16) in another, so `--map 14` drew map $0e in one and map $14 in the next.
python3 tools/extract/dump_room.py --rom data/generated/ffa-dx.gbc \
    --dx-image data/generated/ffa-dx.gbc --map 0e --room 1,5 --png scratch/screenshots/r.png

# what the world DB covers, whether it agrees with the ROM, and where to walk next
python3 tools/coverage.py --rom "$FFA_ROM"            # add --check to gate it, --map 0d for detail

# the override gate: every native body run BESIDE the routine it replaces, over real play
./scripts/check-overrides.sh        # fails on any disagreement AND on zero calls compared
./build/ffa --override list

# the address gate: reassemble the disassembly and prove it is this exact ROM
./scripts/build-rom.sh             # must print byte-identical; "gate 2 SKIPPED" is NOT a pass

# diagnostics (channels: boot, gb, cpu, ppu, symbols, extract, render, world, state, app)
FFA_LUCENT_DEBUG=render,world ./build/ffa ...
```

**Fixtures that already exist**, and what they are — use these rather than replaying to a room:

| File | Machine | Room | State |
|---|---|---|---|
| `scratch/saves/ffa.state` | DMG (base ROM) | map `$03` room (0,0) — house interior | 80/80 cells authored, 3 characters |
| `scratch/saves/native-dx.state` + `.ffa-native` | CGB (`--dx`) | map `$00` room (7,5), when the pair was last written | native guest/presentation checkpoint pair |
| `tests/fixtures/ingame.log`, `enemies.log` | input logs | — | replayed by `scripts/check-state.sh` and `check-overrides.sh` |

**The save states are play-session artifacts and they MOVE.** They live in gitignored `scratch/`,
F5 overwrites them, and they cannot be committed anyway — a SameBoy state contains VRAM, which is
game content. Native runs require the matching `.ffa-native` sidecar; move or copy the pair together.
A SameBoy-only legacy state is deliberately refused because the already-presented actor, atlas and
palette histories cannot be recovered exactly from guest hardware state. So the room in that table
is where the pair was LAST left, not a promise. Check before trusting one:

```sh
./build/ffa --dx --load-state scratch/saves/native-dx.state --frames 1 --tune | head -12
```

`--dump-state` reports both the WRAM scroll shadows and the live hardware SCX/SCY registers. Use
the hardware values when deciding whether a captured frame is genuinely mid-scroll; the shadows
can remain zero while startup or a transition is still programming the LCD registers.

For a stable captured frame, `tools/extract/check_vram_screen.py` compares the dumped 8 KiB VRAM
and OAM against the SameBoy screenshot, including fine SCX/SCY wrapping, LCDC tile addressing,
window selection, and the live DMG BGP mapping. It excludes only 8x8 cells touched by sprites and
reports the denominator. A post-frame VRAM/register dump cannot by itself prove a transition frame
whose tilemap or palette changed during scanout; that timing case remains an explicit frontier gap.

If the scroll is not TILE-ALIGNED (`SCX`/`SCY` not a multiple of 8, i.e. genuinely mid-transition)
the renderer refuses to texture anything and says so — that is the state sitting between rooms, not
a broken renderer. A nonzero but tile-aligned scroll is FINE and is textured normally: SCX records
where the room sits in the wrapping 32x32 BG map, not where it sits on screen, and a settled room
is always displayed from the screen origin. This paragraph used to say "nonzero", and that single
word cost the extraction gate half its fixtures and the harvest half its palette columns for
months (claim C044, issue #44). The input logs are the durable fixtures; they are in the repo and
replay identically.

Those two rooms are the **only** placed rooms. Everywhere else every cell lies flat and is counted
as unauthored on every render — that is by design, not a bug to chase.

## Traps this project has actually fallen into

- **A stale CMake cache pins SDL3's exact soname.** After a system SDL upgrade the build fails with
  `'/usr/lib64/libSDL3.so.0.4.x', needed by 'ffa', missing and no known rule to make it`. Re-run
  `cmake -S . -B build -G Ninja`; it is not a code problem.
- **Camera-facing terrain must retain a centre and signed horizontal offsets.** `face=camera`
  upright vertices are tagged by the mesh builder and rotated by the terrain shader using the same
  camera-right basis as character billboards. Do not rebuild the room mesh just to turn them: that
  makes a camera change modify static world geometry.
- **A camera basis that goes NaN draws a blank frame**, which is indistinguishable from a camera
  correctly pointed at nothing. Looking straight down used to do exactly that (issue #34). This is
  why `camera_basis()` is public and covered by tests instead of only being looked at.
- **ROM metatile tile numbers are source indices, not cache slots.** Reading one as a live atlas slot
  put the HUD font on the terrain (issue #32). The shipping path now keeps the source-domain answer:
  it reads the executed image's metatile table and matching graphics set, then applies only proved
  animated-tile presentation history. Do not reintroduce the guest's first-use VRAM allocation as a
  renderer dependency.
- **The DX colour chain has TWO selector tables, and both have SENTINELS.** Bank `$11` holds two
  16x256 tables of identical shape, indexed the same way: the ATTRIBUTE page at bias `$41`
  (`$11:$4100`) and the PALETTE block at bias `$61` (`$11:$6100`). They hold the same value on only
  228 of the world's 1100 rooms, so one number standing in for both mis-coloured 872 of them — and
  it went unnoticed for as long as it did because the six rooms anyone had ever dumped all sat in
  the agreeing set. The routine is decompiled, not fitted: `$11:$4000` computes both and its
  `add $20` to the high byte IS the `$61` bias; `$10:$4050` turns a selector into `$4100 + sel*$40`.
  A table entry of **0 means block `$1f`** (`$10:$405e`) and **`$7f` means a value computed at run
  time from live `[$d7d4]`**, which the ROM alone cannot supply — 6 rooms, all on maps
  `$02`/`$03`/`$04`. Reading the 0 sentinel literally renders white-on-black, which is what issue
  #51 was written about; claims C058/C059, C038 falsified.
- **Colour is material, never geometry.** Older `raise=` experiments tried to decide which pixels
  stood up by comparing their palette entries with the floor. Palette aliasing proved that even the
  classification was unstable (issue #55), and a top-down colour still cannot state a side profile.
  The grammar now rejects that mechanism. `tile_look` only displays source art and palette context;
  the obsolete mask generator and comb checker have been removed.
- **A room is addressed by ONE byte, `sceneId = (roomX << 4) | roomY`, everywhere.** The DX colour
  chain indexes both of its tables with it, and so does `scriptOpCodeLoadRoom` (bank00:`$11b7`), which
  is a completely unrelated code path — `drawRoomFromMap` (01:`$4387`) splits the nibbles and
  `loadMap` writes `wRoomY` from D and `wRoomX` from E. Two independent confirmations of the same
  packing (claim C041). When a room reads `(0,0)` mid-load that is the `$2b59` zeroing window, not
  this encoding.
- **There is no warp/exit table — warps are operand bytes inside script data.** A warp is the script
  opcode `db map, sceneId` running an 8-step shutter state machine over ~36 frames, so a static
  extractor cannot enumerate the world's connections without walking the scripts, and an autonomous
  explorer cannot predict where it will end up. The explorer's route on `dx.state` is four such
  warps to map `$00` room (7,4), read straight out of `BC=$0074` at `00:$11c8` (claim C041,
  issue #41).
- **A warp that lands the room has not necessarily drawn it.** `--goto` guest-calls
  `drawRoomFromMap`, which never reprograms CGB palette RAM, so the palette read afterwards is
  whatever was there before — at boot, block 0. A derivation predicting block 0 therefore
  "confirms" at 64/64 without the game having agreed to anything, and that is how issue #51
  certified 109 rooms. Use `--goto-script` for anything palette-related; it runs the ROM's own
  six-step load to `scriptOpCodeEND` (instrument I019 is DISTRUSTED for palettes, I020 is the one
  to use). Rooms used to come up with a UNIFORM BLACK screen despite `LCDC $e7`, scroll 0 and a
  grid matching 80/80 — map `$00` (1,0) and (10,9) did — because `--goto-script` ran the script and
  THEN synthetically re-called the loader on top of it (issue #57, fixed). A capture is still
  checked for being blank before anything is compared against it, because a uniform picture
  otherwise reports 320 differing cells and reads as catastrophic extraction failure.
- **A clean script load leaves the STATUS WINDOW on screen.** The ROM render draws terrain where
  the machine draws the HUD — 72 cells on map `$00` (5,5) — so a pixel comparison must exclude rows
  at/below WY when the window is enabled. This only became visible once the redundant synthetic
  load was removed, which is a reminder that a harness shortcut can hide a real difference for as
  long as it survives.
- **A tile-aligned scroll is not a reason to skip a comparison.** SCX/SCY record where a room sits
  in the wrapping 32x32 BG map, NOT where it sits on screen — a settled room is always displayed
  from the screen origin. Two call sites refused to sample unless the scroll was exactly zero, and
  between them they cost the extraction gate half its fixtures and the harvest half its palette
  columns, for months (claim C044, issue #44). What genuinely cannot be sampled per cell is a
  scroll that is not a multiple of 8, because then a cell straddles two tilemap entries; keep that
  distinction, it is the real one.
- **The DX patch edits metatile tables (bank 08) AND RELOCATES room data into banks the base ROM
  does not have.** Map `$07`'s room stream lives at bank `$18` in the DX image; the base ROM has
  only `$00`-`$0f`. So "use the base ROM" is right for collision analysis and WRONG for comparing
  anything a DX run produced — scoring DX harvests against the base reported 42 phantom differences
  and cost six wrong hypotheses before the watchpoint was taught to print the mapped bank
  (issue #47). A register pointing into `$4000-$7fff` is meaningless without the bank beside it.
- **IPS expansion pads `$00`, not `$ff`** — the other way silently corrupts a growing patch.
- **A verifier that reconstructs the guest's inputs will lie to you, convincingly.** The collision
  probe inferred which frames were tile tests from the player's position delta, and on one fixture
  it counted nine "agreements" on frames where the game made no collision call at all — real
  arithmetic about events that never happened. The cure was to stop reconstructing: hook the
  routine, take the guest's own registers as the inputs and the flag the caller branches on as the
  answer. Prefer asking the guest over modelling it, and treat a green gate whose inputs you
  computed yourself as unproven (instrument I006, claim C027).
- **`ldh A,[C]` hides an I/O read from grep.** Enumerating rLY reads by searching for the symbol
  finds five sites and misses `$1e0e`, which reaches `$ff44` through the C register — and misses
  six rSTAT polling loops entirely. Any "these are all the accesses" claim must enumerate the
  indirect forms and trace each C (claim C026).
- **A fit that plateaus below 100% with close rivals is a wrong MODEL, not a noisy measurement.**
  7135 samples were spent fitting a coordinate origin that was documented in the disassembly's own
  header comment; the real gap was a rule branch the model had no term for (issue #29).
- **Never infer an object's side from one top-down tile, its pixels, or passability bits.** That
  extrusion was built twice and is a recorded dead end; named objects get volume only from `.vox`.
  Map terrain is different evidence: connected oriented cliff runs encode relative crossings, and
  the offline AoM collision oracle supplies explicit multi-level floor topology. Both operate in
  map space and still require FFA cliff/vine art before emitting a wall.

## Working rules that bite here specifically

- Game content never enters the repo — no ROM, no IPS, no extracted graphics or map data.
  `data/generated/` is a gitignored cache. Grep the staged set before committing.
- Scratch output goes to `scratch/`, never `/tmp` (RAM-backed, small quota, shared).
- Every diagnostic goes through `lucent`, channel-gated. No `printf`, no `if (verbose)`.
- A negative result carries its denominator. "Nothing found" without "out of how many" is a lie the
  instruments rule exists to catch, and `--selftest` exists to prove each check can fire.
- Update `codemap.md` and `re-frontier.md` in the **same commit** that changes a subsystem.
