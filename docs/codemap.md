# Codemap

This is the ownership and placement map. Capability coverage belongs to
[`project-state.md`](project-state.md), epic intent to [`project-goals.md`](project-goals.md),
atomic work to [`issues/`](issues/), evidence to [`info/`](info/), and ordered binary-grounding
work to [`re-frontier.md`](re-frontier.md).

## Architecture

The shipping product is the Godot scene. `godot/app/native_game_shell.gd` composes pre-game UI
and the process-held native session; `godot/app/native_game_session.gd` composes gameplay owners
but does not own startup presentation or save-slot discovery. `godot/game` owns deterministic
gameplay rules and state, `godot/world` owns authored topology and occupancy, `godot/assets` owns
bounded FFA ROM selection, validation, transactional private import, decoder execution, and the
versioned asset-cache bundle, while `godot/app` owns scene lifecycle, provisioning composition, and
presentation adapters.

The C++ path is a development oracle and renderer/probe host. `src/gb` owns the SameBoy guest,
`src/hooks` owns guest-call interception, `src/probe` owns observation, `src/game` owns
guest-independent native rules, `src/world` owns decoded/authored geometry, `src/render` owns GPU
passes, and `src/app` composes executables. Neither FFA nor AoM runtime state enters the shipping
session.

## Source tree

```text
godot/
├── app/       scene shell, session composition, input translation, overlays, actor presentation
├── assets/    FFA ROM selection/validation/private import and bounded table/art decoders
├── editor/    terrain authoring dock and inspection overlay
├── game/      deterministic gameplay, startup/menu state, inventory, progression, saves, actors
├── world/     authored terrain/topology, navigation, event triggers, voxel props and occupancy
├── game.tscn  shipping scene composition
└── main.tscn  editor-focused authored-world preview
src/
├── app/       C++ executable composition and development-oracle host subsystems
├── core/      ROM provisioning, configuration, logging and shared data contracts
├── game/      guest-independent C++ simulation and combat seams
├── gb/        SameBoy wrapper and symbol table
├── hooks/     symbol-keyed overrides and isolated guest fixtures
├── probe/     traces, differential observations, exploration and checkpoints
├── render/    SDL_GPU renderer, camera, lighting, shadows and shaders
└── world/     ROM world decode, authored geometry, collision and voxel meshes
tools/
├── extract/   ROM/world extraction and raster comparison instruments
├── vox/       authored voxel conversion and validation
└── *.py       project registries, verifiers, RE/oracle composition and maintenance
data/diorama/  checked-in authored terrain, scenes, actor/prop placement and voxel models
packaging/      redistributable desktop identity assets; never supplied or derived game content
```

## Ownership table

| Subsystem | Responsibility | Current / target location | Entry point or interface | Deep doc |
|---|---|---|---|---|
| Native game shell | Compose missing-ROM setup, startup state, save-slot summaries, and the process-held session; reload after accepting a ROM and release gameplay only after input release | `godot/app/native_game_shell.gd`, `godot/game.tscn` | `handle_startup_input`, `_accept_rom_selection`, `refresh_slot_summaries` | [`orientation.md`](orientation.md) |
| Native startup UI | Own pure New Game/two-slot navigation and missing-ROM file selection separately from drawing and gameplay state | `godot/game/native_startup_menu.gd`, `godot/app/native_startup_overlay.gd`, `godot/app/native_rom_setup_overlay.gd` | `FfaNativeStartupMenu.handle_input`, overlay `present`/`dismiss` | [`orientation.md`](orientation.md) |
| Native session composition | Initialize decoded/native owners; advance one deterministic gameplay session; route source script-on-touch chest interactions through player displacement, visible message acknowledgement, and roster-confirmed conversion; compose validated durable snapshots and presentation-only status text without absorbing either implementation | `godot/app/{native_game_session,native_game_status_text,native_message_controller,native_message_overlay}.gd`, `godot/game/native_session_snapshot.gd` | `startup_status`, `execute_native_save_command`, `native_snapshot`, `_fixed_tick`, `_try_script_on_touch`, `_tick_chest_script`, `FfaNativeSessionSnapshot.capture`/`restore`, `FfaNativeGameStatusText.compose` | [`orientation.md`](orientation.md), [issue #127](issues/0127-native-death-chest-production-lacks-room-spawn-context.md) |
| Physical input | Translate host keyboard state into the shared native button mask only | `godot/app/physical_input.gd` | `FfaPhysicalInput.sample_keyboard` | [`orientation.md`](orientation.md) |
| Native menu presentation | Own in-session item/magic/equipment/system navigation separately from overlay drawing | `godot/game/native_menu.gd`, `godot/app/native_menu_overlay.gd` | `FfaNativeMenu.handle_input`, `FfaNativeMenuOverlay.present` | [`orientation.md`](orientation.md) |
| Native level-up presentation | Draw the active progression modal without owning its mechanics | `godot/app/native_level_up_overlay.gd` | `FfaNativeLevelUpOverlay.present` | [claim C117](info/claims/117-ffa-levels-use-a-101-entry-indexed-xp-table-and.md) |
| Native status-infliction transaction | Own `giveStatusEffect`'s deferred open/scan/dismiss/close state separately from its drawing adapter and session composition; apply status only at completion | `godot/game/player_status_infliction.gd`, `godot/app/native_status_infliction_{controller,overlay}.gd` | `FfaPlayerStatusInfliction.begin`/`tick`, controller `queue`/`tick`, overlay `present` | [issue #135](issues/0135-native-damage-applies-status-before-ffa-s-inflic.md) |
| Native save storage | Encode, checksum, inspect and load two native envelopes in Godot user storage | `godot/game/native_save_store.gd` | `save_slot`, `load_slot`, `inspect_slot` | [`orientation.md`](orientation.md) |
| Native save transactions | Bind storage to durable session snapshot/restore, use a non-reconstructing rollback seam on refused loads, and leave successful room reconstruction to the session | `godot/game/native_save_controller.gd`, `godot/app/native_game_session.gd` | `FfaNativeSaveController.execute`, `_restore_native_snapshot`, `_restore_native_rollback_snapshot` | [claim C116](info/claims/116-ffa-battery-saves-persist-four-bounded-payload-r.md) |
| Canonical new-game state | Own deterministic fields written by FFA startup, including the cleared script-flag bank, and validate decoded starting equipment | `godot/game/new_game_state.gd` | `FfaNewGameState.create`, `oracle_projection` | [claim C115](info/claims/115-ffa-initstartingstatsandtimers-produces-the-cano.md) |
| Native inventory and effects | Own carried/equipped state, category-routed equipment selection, item/spell selection, effect rules, and their ordered application through vitals, mana, status, Will, timed-stat, and NPC-status owners | `godot/game/inventory.gd`, `godot/game/item_effects.gd`, `godot/game/spell_effects.gd`, `godot/game/native_player_effects.gd`, `godot/game/player_{vitals,mana,status}.gd`, `godot/game/player_status_runtime.gd`, `godot/game/will_charge.gd`, `godot/game/player_stat_buff.gd`, `godot/game/npc_status_effects.gd` | `FfaInventory`, `equip_equipment`, effect `resolve`, `use_equipped_item`, `cast_equipped_spell`, `FfaPlayerStatusRuntime.resolve_effective_defense`/`blocks_player_actions`, `FfaWillCharge.fill`, `FfaPlayerStatBuff.apply`, `FfaNpcStatusEffects.apply`/`resolve_action` | [`orientation.md`](orientation.md), [claims C119](info/claims/119-ffa-crystal-item-32-fills-will-charge-to-40-with.md), [C120](info/claims/120-ffa-items-34-37-share-one-timed-four-stat-backup.md), [C121](info/claims/121-ffa-mute-sleep-spells-03-04-and-items-13-14-repl.md), [C123](info/claims/123-ffa-equipment-combat-projections-use-current-wea.md), [C127](info/claims/127-ffa-moogle-status-exposes-zero-total-dp-while-pr.md), and [C128](info/claims/128-ffa-moogle-status-blocks-the-normal-a-b-equipped.md) |
| Native progression and events | Decode indexed XP/growth data; own durable progression, modal level-up transitions, and semantic authored effects | `godot/assets/ffa_progression_decoder.gd`, `godot/game/progression_state.gd`, `godot/game/level_up_state.gd`, `godot/game/native_script_events.gd`, `godot/game/native_authored_event_runner.gd` | `decode`, `handle_input`, `snapshot`/`restore`, `execute`, `start`/`tick` | [claim C117](info/claims/117-ffa-levels-use-a-101-entry-indexed-xp-table-and.md) |
| Native player/combat | Own fixed-step player movement and object-direction byte, equipped AP/DP/element/resistance/shield projection, source-selected player attack-frame programs, bounded attack-object dispatch/slots/timelines, source screen-coordinate termination, full-Will flying-sword lifecycle rules, physical and magic damage arithmetic, shared collision direction, directional NPC/player shield decisions and the pure contact reaction, Will, RNG and status transitions | `godot/assets/ffa_attack_frame_decoder.gd`, `godot/game/player_state.gd`, `godot/game/ffa_player_combat_inputs.gd`, `godot/game/{active_attack,attack_object_screen_bounds,native_player_attack_runtime,player_attack_objects,flying_sword_special}.gd`, `godot/game/object_collision_direction.gd`, `godot/game/{combat_resolver,player_shield_block,player_shield_contact_reaction}.gd`, `godot/game/{weapon,magic}_damage_resolver.gd`, `godot/game/player_{status,status_runtime,status_infliction}.gd`, `godot/game/will_charge.gd`, `godot/game/ffa_random.gd` | `FfaAttackFrameDecoder.decode_item_animation_set`/`decode_program`, `FfaAttackObjectScreenBounds.evaluate`, `FfaNativePlayerAttackRuntime.start`/`tick`/`resolve_hit`, `FfaPlayerAttackObjects.begin`/`tick`, `FfaFlyingSwordSpecial.begin`/`begin_return`/`follow_target`/`finish_return`, `FfaPlayerCombatInputs.refresh_state`/`resolve_magic_power`, `FfaMagicDamageResolver.resolve`, `FfaPlayerStatusRuntime.roll_after_hit`/`tick`/`blocks_player_actions`, `FfaPlayerStatusInfliction.begin`/`tick`, `FfaObjectCollisionDirection.between`, `FfaCombatResolver.first_player_attack_hit`, `FfaPlayerShieldBlock.contact`/`projectile`, `FfaPlayerShieldContactReaction.resolve`; `_fixed_tick` composes narrow rule interfaces | [claims C123](info/claims/123-ffa-equipment-combat-projections-use-current-wea.md), [C125](info/claims/125-ffa-directional-shield-collision-uses-the-target.md), [C126](info/claims/126-ffa-contact-shield-reactions-always-set-the-targ.md), [C127](info/claims/127-ffa-moogle-status-exposes-zero-total-dp-while-pr.md), and [C128](info/claims/128-ffa-moogle-status-exposes-zero-total-dp-while-pr.md), [issue #135](issues/0135-native-damage-applies-status-before-ffa-s-inflic.md), [`orientation.md`](orientation.md) |
| Native NPC runtime | Own the shared source-derived runtime collection, FFA-derived definitions, behavior/action/death-reward dispatch, shield-contact mutation/push application, pure death-chest conversion, decoded chest-script control flow, source text decoding, status gating, collision adaptation and projectile slots | `godot/app/native_npc_roster.gd`, `godot/app/native_npc_projectile_roster.gd`, `godot/assets/{ffa_script_pointers,ffa_npc_chest_script_decoder}.gd`, `godot/game/native_npc_runtime_factory.gd`, `godot/game/native_npc_actor.gd`, `godot/game/{native_npc_chest_script_runner,ffa_message_decoder}.gd`, `godot/game/npc_*.gd`, `godot/game/death_chest_conversion.gd` | `FfaNativeNpcRuntimeFactory.create_source_runtime`, `FfaNativeNpcRoster.create_room`/`clear`/`target_states`, `roster.tick`, actor `tick`/`apply_shield_contact_reaction`, `FfaNpcDeathRewards.apply`, `FfaDeathChestConversion.resolve`, `FfaNativeNpcChestScriptRunner.tick`, `FfaMessageDecoder.decode` | [claims C118](info/claims/118-ffa-reward-class-npc-death-adds-independently-ra.md), [C121](info/claims/121-ffa-mute-sleep-spells-03-04-and-items-13-14-repl.md), [C122](info/claims/122-ffa-death-chest-conversion-scans-exactly-three-c.md), and [C126](info/claims/126-ffa-contact-shield-reactions-always-set-the-targ.md) |
| Room-local NPC type selection and lifetime | Resolve the player's authored position to a map-$00 room, evaluate source script flags, retain source-order RNG-selected types, reproduce source random placement/collision/proximity, allocate/free paired source object and NPC-runtime records, replace eligible deaths with source-selected static chest records, replace a confirmed dynamic chest with its empty record, and clear or rebuild the one shared roster on a room transition or save restore | `godot/assets/{ffa_map00_room_script_decoder,ffa_map00_collision_decoder,ffa_npc_spawn_decoder}.gd`, `godot/game/{script_flag_conditions,native_room_npc_spawns,native_room_npc_context,native_room_spawn_coordinates,native_room_spawn_transaction,native_room_spawn_placement,room_object_slots,room_object_collision,player_script_touch,native_death_chest}.gd`, `godot/app/{native_room_npc_lifecycle,native_npc_roster}.gd`, `godot/world/{authored_world_topology,voxel_world_preview}.gd`, `godot/assets/ffa_asset_cache.gd` | `FfaNativeRoomNpcLifecycle.activate_at`/`force_rebuild`, `FfaNativeRoomNpcContext.activate`, `FfaNativeRoomSpawnTransaction.execute`, `FfaRoomObjectSlots.allocate_npc`/`release_npc`, `FfaRoomObjectCollision.first_overlap`, `FfaPlayerScriptTouch.resolve`, `FfaNativeNpcRoster.create_room`/`replace_dynamic_death_chest`/`clear`/`room_object_collision_targets`, `FfaNativeRoomSpawnCoordinates.to_authored_xz`/`runtime_pixels_to_authored_xz`, `FfaVoxelWorldPreview.authored_room_for_position` | [issue #127](issues/0127-native-death-chest-production-lacks-room-spawn-context.md) |
| FFA asset initialization | Discover or accept the user ROM, share transactional private-file replacement, decode the bounded production bundle, and load/rebuild its versioned cache with authored, map-$00 source-spawn, and death-chest-lifetime NPC definitions kept distinct | `godot/assets/ffa_rom_source.gd`, `godot/assets/ffa_private_file_store.gd`, `godot/assets/ffa_asset_cache.gd`, `godot/assets/ffa_*_decoder.gd`, `godot/app/native_asset_provision.gd` | `load_base_rom`, `accept_selection`, `FfaAssetCache.load_or_build`/`provision`, `./run.sh --provision` | [`orientation.md`](orientation.md), [instrument I036](info/instruments/036-godot-assets-ffa-asset-cache-self-test-gd-run-sh.md) |
| Desktop packaging identity | Own the redistributable application icon and its Godot registration without containing supplied or derived game content | `packaging/io.github.SomeoneIsWorking.ffa.svg`, `project.godot` | `application/config/icon` | [`README.md`](../README.md) |
| Actor presentation | Convert cached decoded FFA frames and native actor/status state into Godot billboards | `godot/app/player_billboard.gd`, `godot/app/npc_billboard.gd`, `godot/app/projectile_billboard.gd` | `load_from_pose_set`, player `present`, NPC/projectile `load_from_definition` | [`orientation.md`](orientation.md), [claims C129](info/claims/129-ffa-moogle-presentation-reuses-the-player-metasp.md) and [C130](info/claims/130-ffa-stone-status-preserves-player-movement-but-f.md) |
| Player status visuals | Apply source-grounded player-palette and authored-world lighting consequences without moving visual policy into session orchestration | `godot/app/player_billboard.gd`, `godot/app/dark_world_presentation.gd`, `godot/game/player_status_presentation_self_test.gd` | player `present`, `FfaDarkWorldPresentation.present` | [issues #133](issues/0133-native-dark-status-does-not-change-the-player-palette.md) and [#134](issues/0134-native-dark-status-does-not-affect-the-authored-world.md) |
| Authored world documents | Parse, validate and edit room terrain, map supports, spawn, climbs and scene/prop placement | `godot/world/terrain_document.gd`, `godot/world/authored_world_topology.gd`, `godot/editor/`, `data/diorama/` | topology `_load`, editor dock save boundary | [`orientation.md`](orientation.md) |
| Authored navigation | Resolve same-floor steps and explicit climb-corridor height changes | `godot/world/authored_world_navigation.gd`, `godot/world/voxel_world_preview.gd` | `floor_for_step`, projection/query seams | [`orientation.md`](orientation.md) |
| Authored voxel props | Parse voxel models/placements, emit surfaces, and answer occupancy obstruction | `godot/world/voxel_model.gd`, `godot/world/authored_voxel_props.gd`, `godot/world/authored_voxel_prop_collision.gd`, `data/diorama/voxels/` | `_load`, `blocks_step` | [`orientation.md`](orientation.md) |
| Authored event triggers | Map authored lattice positions to semantic event IDs without mutating game state | `godot/world/authored_event_triggers.gd` | trigger lookup and one-shot consumption | [`orientation.md`](orientation.md) |
| Godot terrain authoring UI | Present/edit the same checked-in terrain documents used by runtime | `godot/editor/terrain_authoring_dock.gd`, `godot/editor/terrain_inspection_overlay.gd`, `godot/main.tscn` | editor plugin/dock and overlay `reload` | [`orientation.md`](orientation.md) |
| Guest machine | Execute the user FFA ROM only in explicit development-oracle binaries and expose symbols/checkpoints/calls | `src/gb/machine.{h,cpp}`, `src/gb/symbols.{h,cpp}` | `Machine`, `SymbolTable` | [`orientation.md`](orientation.md) |
| Native override seam | Route symbol-keyed off/verify/on calls while keeping guest bodies intact | `src/hooks/overrides.cpp` | override registry/dispatch | [`re-frontier.md`](re-frontier.md) |
| Guest probes | Observe trace points, collision, exploration, checkpoints and semantic guest state | `src/probe/` | probe-specific attach/sample APIs | [`orientation.md`](orientation.md) |
| C++ application composition | Wire native/oracle executables from cohesive game, world, render and probe owners | `src/app/` | executable-specific `*_main.cpp` and narrow app owners | [`orientation.md`](orientation.md) |
| C++ native rules | Own guest-independent movement, combat and timing contracts used by C++ oracle hosts | `src/game/` | subsystem classes and pure rule functions | [`orientation.md`](orientation.md) |
| Differential oracles | Compose isolated guest execution, production-native runners, exact comparison and mutation coverage | `src/app/*oracle_main.cpp`, `src/hooks/*fixture*`, `src/probe/*trace*`, `godot/game/*oracle_runner.gd`, `tools/check_*oracle.py` | standalone oracle executables and Python comparators | `docs/info/instruments/` |
| ROM/world extraction | Decode maps, rooms, metatiles, palettes and raster fixtures outside the shipping runtime | `tools/extract/`, `src/world/rom_data.cpp` | extraction CLIs and `RomData` | [`orientation.md`](orientation.md) |
| Ghidra RE helpers | Apply symbols and drive targeted headless disassembly/decompilation into scratch output | `tools/ghidra_scripts/` | project Python RE entry points | [`orientation.md`](orientation.md) |
| Voxel authoring tools | Convert and validate reviewable voxel authoring inputs | `tools/vox/` | Python author/validation CLIs | [`orientation.md`](orientation.md) |
| C++ native simulation oracle | Compose guest-independent movement/navigation against authored geometry | `src/game/native_simulation.{h,cpp}`, `src/app/native_game_session.{h,cpp}`, `src/app/native_world_navigation.{h,cpp}` | `NativeGameSession` | [`orientation.md`](orientation.md) |
| Native authored world (C++) | Load checked-in terrain/scenes/models and assemble bounded room streaming | `src/app/native_authored_world.{h,cpp}`, `src/world/authored_world_geometry.{h,cpp}` | `NativeAuthoredWorld` | [`orientation.md`](orientation.md) |
| SDL_GPU presentation oracle | Own scene assembly, camera, lighting, shadows, GPU resources and passes | `src/app/{scene_assets,live_scene,native_renderer_state}*`, `src/render/`, `src/world/diorama_mesh.cpp` | `Diorama`, `CameraRig`, `Lighting`, `ShadowMap` | [`orientation.md`](orientation.md) |
| Configuration and launch | Provision locked Python inputs, launch the native Godot target, preserve child statuses, and translate user interruption without exposing launcher internals; load ROM paths without embedding machine policy | `run.sh`, `bootstrap.py`, `tools/check_bootstrap.py`, `pyproject.toml`, `uv.lock`, `src/core/rom_source.cpp` | `./run.sh`, `bootstrap.py`, `run_child` | [`README.md`](../README.md), [issue #132](issues/0132-default-launcher-prints-a-python-traceback-on-ct.md) |
| Project information | Validate/query goals, state, issues, ownership, claims, instruments and RE frontier | `tools/info.py`, `tools/project_state.py`, `tools/catalog.py`, `tools/codemap.py`, `tools/re_frontier.py`, `docs/` | documented CLI subcommands | `AGENTS.md` |
| Native audio | Own future native synthesis/device/mixing without entering session or renderer owners | target Godot audio peer; C++ development-oracle peer only if required | target audio service boundary | [`project-goals.md`](project-goals.md) |

| Map-$00 source collision | Retain decoded map-$00 metatile words once, perform source-clamped object/projectile collision-mode decisions, and let callers map a permitted source probe into authored occupancy | `godot/game/map00_tile_collision.gd`, `godot/assets/ffa_map00_collision_decoder.gd` | `FfaMap00TileCollision.object_allows`/`projectile_allows` | [issue #127](issues/0127-native-death-chest-production-lacks-room-spawn-context.md) |
| Attack-object tile adaptation | Convert a state-2 attack’s raw candidate pixels to its source tile verdict before committing, then query the corresponding authored room metatile for final occupancy | `godot/game/attack_object_tile_collision.gd`, `godot/game/player_attack_objects.gd`, `godot/game/native_player_attack_runtime.gd` | `FfaAttackObjectTileCollision.preflight`, `FfaPlayerAttackObjects.tick` | [`re-frontier.md`](re-frontier.md) |

## Where does new work go?

| Responsibility | Owner |
|---|---|
| Pre-game lifecycle, ROM picker, New Game/load choice, setup presentation | native game shell + native startup UI |
| FFA gameplay rule or deterministic state transition | `godot/game/` |
| OS key/controller translation | `godot/app/physical_input.gd` or a new cohesive input owner beside it |
| Runtime scene composition or actor/UI adapter | `godot/app/` |
| FFA ROM selection, validation, private import, or bounded initialization-time decoding | `godot/assets/` |
| Authored topology, navigation, trigger or voxel occupancy | `godot/world/` |
| Terrain inspection/editing | `godot/editor/` |
| Save bytes/checksum/slot inspection | `native_save_store.gd` |
| Transactional save/load and room-reconstruction semantics | `native_save_controller.gd` plus session snapshot/restore/rollback seams and NPC/projectile rosters |
| Guest execution or symbols | `src/gb/` |
| Guest interception/forced routine context | `src/hooks/` |
| Observation, tracing or differential capture | `src/probe/` |
| Exact cross-runtime comparison orchestration | `tools/check_*oracle.py` |
| C++ GPU pass/camera/light/shadow behavior | `src/render/` |
| Epic intent / current coverage / atomic task / proof | project goals / project state / issues / claims respectively |
