# Codemap

This is the ownership and placement map. Capability coverage belongs to
project-state.md, epic intent to project-goals.md, and atomic work to issues/.

## Architecture

The intended shipping product is the maintained LÖVE2D application. Root main.lua is the thin engine
entry point; love/app.lua composes lifecycle and fixed-step scheduling, love/input.lua owns physical
key translation, love/game owns deterministic rules, love/world owns authored terrain and actor
placement, and love/render owns the 3D scene and UI adapters.

The C++ path is a development oracle and probe host. src/gb owns the embedded guest, src/hooks owns
guest-call interception, src/probe owns observations and diagnostic input, src/game owns
guest-independent rules, src/world owns decoded/authored geometry, src/render owns GPU passes, and
src/app composes executables. Guest execution never enters the shipping LÖVE session.

## Source tree

text
src/
├── app/       C++ executable composition and oracle host subsystems
├── core/      ROM provisioning, configuration, logging and data contracts
├── game/      guest-independent C++ rules and combat seams
├── gb/        embedded guest wrapper and symbol table
├── hooks/     symbol-keyed overrides and isolated guest fixtures
├── probe/     traces, observations, exploration and checkpoints
├── render/    SDL_GPU renderer, camera, lighting, shadows and shaders
└── world/     ROM decoding, authored geometry, collision and meshes
tools/         extraction, oracle comparison and build-check tools
love/
├── app.lua    lifecycle and fixed-step composition
├── assets/    bounded ROM asset and actor-roster bindings
├── input.lua  physical key-to-action translation
├── game/      source-preserving deterministic gameplay owners
├── oracle/    LÖVE native legs of the guest-vs-native differentials
├── world/     authored terrain, navigation and actor placement
└── render/    projected scene, sprites and UI overlays
data/diorama/  checked-in authored terrain, scenes and voxel models
packaging/     redistributable application identity assets
text

## Ownership table

| Subsystem | Responsibility | Current location | Entry point or interface |
| --- | --- | --- | --- |
| Product entry | Start the maintained fork and delegate lifecycle | main.lua, conf.lua | love.load, love.update, love.draw |
| Application lifecycle | Compose setup, room/session state, fixed-step scheduling and capture. love/app.lua only composes; each tick's owners are split by stage: the modal ladder (story, chest script, message, menu, level-up, status window) holds the tick before gameplay, the gameplay tick runs effects, attacks, actors and the move, room flow activates areas and starts stories, session lifecycle installs, clears and restores a session, the frame view draws, and game files reads what the game ships with | love/app.lua, love/app/game_files.lua, love/app/modal_ladder.lua, love/app/gameplay_tick.lua, love/app/room_flow.lua, love/app/attack_launch.lua, love/app/player_status_flow.lua, love/app/session_lifecycle.lua, love/app/frame_view.lua | love.app.new, update, draw; ModalLadder.advance, GameplayTick.run, RoomFlow.start_story/activate, SessionLifecycle.start/clear/restore_save, FrameView.draw |
| Input | Translate host keys into the shared action frame | love/input.lua | sample, keypressed |
| Deterministic simulation | Own player, NPC, combat, progression, menus, messages and save state | love/game/ | module-specific new, tick, handle_input |
| Combat reactions | Own the post-decision transitions of one outcome each: shield-contact block reaction, NPC damage reaction, and the push/step motion gates | love/game/player_shield_contact_reaction.lua, love/game/damage_reaction.lua, love/game/npc_motion.lua | Reaction.apply, DamageReaction.begin/tick, NpcMotion.dispatch |
| Attack objects | Own one slot of the guest's seven-slot attack-object table — its function state (1/3/7/8), speed timer, program step, steer vectors and both retirement paths — and the table's dispatcher pass, launch frame, 480-tick special timer and the script special-effect launch (call_01_5db6/5c9f) | love/game/active_attack.lua, love/game/attack_runtime.lua, love/game/attack_record_placement.lua | ActiveAttack.tick, AttackRuntime.begin/tick/is_active, AttackRuntime.begin_special_effect/dispatch_pass |
| Attack tiles | moveGridlessObject's probe (00:0938) and attackTile 01:51E1: an attack object's tile class and the setRoomTile its animation type earns (Mattock, Axe, Sickle); the Mattock and other no-effect items launch their own frame | love/game/attack_object_tile_collision.lua, love/game/attack_tile.lua, love/game/player_effects.lua, love/game/item_effects.lua | AttackObjectCollision:probe, AttackTile.resolve, PlayerEffects:use_equipped_item |
| Felled trees | What an axe clears topples, sounds and leaves a stump; what a sickle cuts flies apart and leaves stubble; for the eye and ear only | love/game/tree_felling.lua, love/game/wood_sounds.lua, data/sounds, love/render/stage_felling.lua | TreeFelling:strike, StageFelling.projection, Session:sample |
| Bends | Where water meets land the bank is drawn as an arc; the plan and the walk stay in cells | love/render/stage_bends.lua | StageBends.at, StageBends.polygons, StageBends.path |
| Room story special effect | Own room-script `$BA`'s two states: the anchor object and the per-frame pass on the player's attack table that holds the script until no slot survives | love/game/room_story_special_effect.lua | SpecialEffect.start/tick |
| NPC actors | Own the guest's per-tick NPC runtime: the collision preflight and its `wNpcRuntimeData+6` byte, the object direction, the behaviour-delay gate, the cadenced/melee/alternate action families and the pose selection | love/game/npc_actor.lua, love/game/npc_collision_adapter.lua, love/game/npc_cadenced_motion.lua, love/game/npc_melee_motion.lua, love/game/npc_action.lua | NpcActor.tick, NpcCollisionAdapter.preflight |
| Leaps and carrying floors | The gridless jump profiles with their one preflight, a jump's height, the player's `$8B` jump, and the floors that carry the player and NPCs along | love/game/npc_object_jump.lua, love/game/npc_object_jump_handler.lua, love/app/player_jump.lua, love/game/object_slide.lua, love/game/npc_slide.lua, love/app/live_tiles.lua | NpcObjectJump.fly, Handler.height_after, PlayerJump.start, Slide.way, NpcSlide.tick, LiveTiles.words |
| Audio | Decode the guest's bank $0F sound-effect and music programs, synthesise DMG-PCM for the DMG's two pulse channels, wave channel and noise channel, and own request playback through the host device | love/assets/apu_program.lua, love/assets/music_program.lua, love/game/music_state.lua, love/game/music_player.lua, love/game/music_voice.lua, love/game/channel1_restore.lua, love/game/dmg_synth.lua, love/game/audio.lua; tools/check_sound.py (is it what the original sounds like: src/app/original_sound_main.cpp, love/oracle/sound.lua) | decode, MusicVoice.new, DmgSynth.write_square, Channel1Restore.apply, Audio.request, Audio.music_request |
| Audio session | Collect each tick's sound-effect and music requests and dispatch them into the playback owner, and own the host audio device boundary | love/game/audio_session.lua, love/game/audio_sink.lua | AudioSession.sound_effect, AudioSession.music_request, AudioSink |
| New game | Project FFA's startup routine into the state a fresh session adopts | love/game/new_game_state.lua | NewGameState.from_rom |
| Title screen | Own the New Game / Continue decision, the load-slot list and the cancel route, so no session exists before a choice | love/game/title_screen.lua, love/app/session_bootstrap.lua | TitleScreen.open, TitleScreen:tick |
| Title art | Decode FFA's own title — room (1,1) of map `$07` through the guest-map decoders — and present it; refuse rather than substitute | love/assets/title_art.lua, love/render/title_art.lua, love/game/title_screen.lua | TitleArt.decode, TitleArtRender:draw, TitleScreen:attach_rom |
| Menu dispatcher | Own the per-tick ladder every menu hop costs, so no press advances the route on the call that carried it | love/game/menu_dispatch_latency.lua | Latency.dispatch, Latency.effects, Latency.shares_frame_tick |
| Presentation assets | Own the one decode of every ROM-side presentation asset a session needs before a player owner exists, including each authored map's art and collision | love/app/presentation_assets.lua | PresentationAssets.decode |
| Guest maps | Decode any guest map the way loadMap 00:26DC does: the 11-byte header at 08:4000 + map * $0B, the room table (encoding, RLE run, height, width), RLE and templated rooms with their door tiles, metatile art and attributes, and each room's scripts; the room index `y * width + x` | love/assets/map_header.lua, love/assets/map_collision.lua, love/assets/map_art.lua, love/assets/room_scripts.lua | MapHeader.decode/room_entry/room_index, MapCollision.decode/room_tiles, MapArt.decode/room, RoomScripts.decode/record |
| Authored maps | Discover every authored guest map from its terrain file names and compose its terrain and props; hold the New Game spawn; install a map's world, art, collision and props into the App when the session's location changes map | love/world/world_maps.lua, love/app/world_map_install.lua, love/app/room_session.lua | WorldMaps.from_filesystem/entry/authors/read_spawn, WorldMapInstall.install, RoomSession:enter_map |
| ROM assets | Validate the supplied ROM and decode bounded presentation tables | love/assets/, love/rom_source.lua, love/rom_store.lua | load, decode, provision |
| Authored world | Parse one map's terrain, props, supports, rooms and navigation (one `Terrain` per guest map); half-cell reach search over the shipping movement; terrain authoring guide in data/diorama/terrain/README.md | love/world/, love/game/navigation_reach.lua, data/diorama/ | Terrain.from_filesystem(fs, root, map), floor_for_step, blocks_step, Reach.search |
| Enemy movement tables | The curves monsters, companions and the jumping hero move by, and the cadenced and melee delays, read from the ROM once | love/assets/npc_motion_tables.lua | Tables.load/current |
| Actor walkability | The one ground and step query every actor uses (player, NPCs, projectiles, pushes, scripted moves, attack objects, spawn placement, save restore): authored terrain ground plus props. FFA's collision byte only picks free / blocked / ask-the-world; a room drawn from the ROM closes its FFA gates (attack class 1-6, not open land), and `$B0` and attackTile writes close or reopen authored cells | love/world/walkability.lua, love/game/object_collision_mode.lua, love/game/room_spawn_placement.lua, love/game/attack_object_tile_collision.lua, love/game/room_tile_mutation.lua | Walkability.floor_for_step, ground_at, step_query; CollisionMode.verdict; RoomTileMutation.apply/install_room/install_map/gate |
| Face editor | Offline maintainer tool, never read by the product: a LAN web page over FFA's map where a person marks which cells, or which corner triangles of cells, are vertical faces (cliff walls), painting on a 3D view of the lifted terrain (optionally one map's room rectangle, `--area`) that shows FFA's picture under FFA's camera and rotates to check the sides; the marks are the hand-authored record in `data/diorama/faces/<map>.faces` | tools/face_editor.py, tools/face_editor.html, tools/extract/dump_room.py | FaceFile.read/write, MapSource.room/tiles, png_bytes |
| Room loads | Own script room loads `$F3`/`$F4`: the guest's per-call step sequence, the shutter and fades, the final setup that moves the player and the session's `{ map, room }` location, the one area install shared with walking in, `$EC` RunRoomScript populating the loaded room and nesting its entry story, and the offstage state for a map with no authored world | love/game/room_load_sequence.lua, love/game/room_story_visual_effects.lua, love/app/room_load.lua, love/app/room_area.lua, love/app/room_session.lua, love/app/room_story_bootstrap.lua, love/game/room_story_runner.lua, love/render/offstage.lua | Sequence.start/tick, RoomLoad.place, RoomArea.install, RoomSession:load/populate/run_room_script/offstage, Offstage.draw |
| Touch triggers | Own a room's `SCRIPT_AT_POS` triggers: moveObject's 8px-grid probe and direction byte, call_00_1815's probe tiles, getRoomMetaTileAttributes' tile clamp and live attribute word, the `(Y<<4)\|X` lookup in the room's list, and starting the story after the player's move | love/game/room_touch_trigger.lua, love/game/room_metatile_attributes.lua, love/app/room_touch.lua, love/assets/room_scripts.lua | Touch.direction/probes/position_byte/find, Attributes.clamp_tile/word, RoomTouch.after_move |
| Room doors | Own a templated room's doors: the four door bytes, wDoorStates at room install (bit-7 doors and the door entered through start open; A = 0 on New Game and save loads), getDoorStatus's slots, checkTileCollision's land door branch, `.blocked`'s script choice and the door story before the move; openDoor/closeDoor for `$E0`-`$E7` (state, picture, close push) and the save load's doorway reopen (02:7ABF) | love/game/room_door.lua, love/app/room_door.lua, love/app/room_session.lua, love/assets/map_collision.lua, love/assets/map_header.lua, love/assets/room_scripts.lua | Door.initial_states/entered_through/status/land/script/doorway/close_push, RoomDoor.before_move/execute/restore_doorway, RoomSession:install_room/set_door, MapCollision.install_tiles/door_picture |
| Dialog window | scriptOpCodeMsg's window as a code stream: the decoder's steps (`<10>` open, `<11>` close, `<12>` release-then-press wait, `<1B>` clear, `<13>` Yes/No), window state kept across messages, the Yes/No answer into flag 127 with sound $12 | love/game/message_decoder.lua, love/game/message_controller.lua, love/render/message.lua, love/game/script_events.lua | Decoder.decode, Controller:begin/tick/view, ScriptEvents `yes_no_answer` |
| Vendor shop | sOPEN_SHOP `$F6`: vendorInventories 02:64EA, the buy/sell rules (purchaseFromVendor, sellToVendor) and the window flow the room story waits on | love/assets/vendor_inventories.lua, love/game/vendor.lua, love/game/shop_window.lua, love/game/room_story_runner.lua, love/game/room_story_session.lua | VendorInventories.decode, Vendor.stock/buy/sell_list/sell, ShopWindow:open/tick/view |
| NPC talk | The player's move against class-$8x objects: 02:4244's overlap, 03:4574's push-or-script decision, 01:5010's face-off, and the talk script started as a room story (an NPC) or on the chest runner (a death chest) | love/game/player_script_touch.lua, love/app/object_touch.lua, love/app/chest_session.lua, love/assets/room_scripts.lua | Touch.overlaps/decide/face_off, ObjectTouch.after_move, ChestSession:start, RoomScripts.story_for_index |
| NPC death script | The script of an enemy or a struck object that dies: secret walls, the desert cave stone, Amanda | love/app/npc_death_script.lua | NpcDeathScript.queue |
| Handier play | Deliberate departures from FFA (docs/plans/0195): what a locked door asks or says, the Mattock's own button, and the weapon and magic wheels | love/app/locked_door.lua, love/app/mattock_button.lua, love/game/quick_wheel.lua, love/render/quick_wheel.lua | LockedDoor.ask/special, MattockButton.ready, QuickWheel:show/handle/view |
| Playfield bounds | Where objects stop inside a room | love/game/playfield.lua | Playfield.MIN_X… |
| Inventory conditions | Unified inventory IDs (spells $01-$08, items $09-$41, equipment from $42) and the owned/equipped queries `$09`/`$0A` branch on | love/game/inventory.lua, love/game/script_events.lua | Inventory.resolve_unified, Inventory:owns/has_equipped |
| Room presentation | Reconstruct room art and map-local visual events | love/game/room_art_runtime.lua, love/app/room_session.lua | room activation and draw projection |
| Quest areas | Own each guest room as an area: the cleared-area history and script flag 7 (`wRoomClearedStatus`), the living-enemy census over the NPC runtime records (`wNumberOfLivingEnemies`), and when the area's exit and all-enemies-defeated stories run | love/game/room_cleared_history.lua, love/game/room_enemy_census.lua, love/app/room_session.lua, love/app/room_story_bootstrap.lua | History:enter/mark_cleared/clear (`$AB`), Census:prime/check, RoomSession:activate/check_all_enemies_defeated |
| Passive respawn | Port enhancement, not guest behaviour: refill a dead activation spawn of an ordinary area at its own spawn point once the player is `RESPAWN_DISTANCE` away; quest areas never refill | love/game/room_passive_respawn.lua, love/app/room_session.lua | Respawn.new/tick, Respawn.is_quest_area, RoomSession:settle_actors |
| Rendering | Own projection, terrain, sprites, props, depth ordering and UI | love/render/ | draw, geometry builders and GPU adapters |
| DX colour | Own the DX palette/attribute derivation, both sentinels and world coverage; refuse rather than invent a colour | tools/extract/dx_palette.py | dx_palette.coverage, block/palette selectors |
| Guest probe guards | Own the in-guest origin oracle, the script-stall refusal and ROM room facts the probes share | src/probe/script_stall.h, src/probe/collision_check.cpp, src/world/collision.cpp, src/world/rom_data.cpp | ScriptStallWatch, world::tile_origin, RomData::far_side_open |
| Billboard flip | Decode the guest's OAM attributes byte and mirror per tile, once, for player and NPC alike | love/assets/player.lua, love/assets/npc.lua, love/render/sprite_geometry.lua | Player.decode_pose, Npc.decode_pose, SpriteGeometry.build |
| Saves | Encode, validate, persist and restore user data; a save names its guest map | love/game/save_*.lua, love/game/session_snapshot.lua, love/rom_store.lua | save, load, inspect |
| Save resume | What loadSRAMCreateInitScript 02:7A7F runs back after a load: names, form, companion, song and the tiles underfoot | love/app/save_resume.lua | SaveResume.capture/prepare/finish |
| Guest oracle | Execute the supplied ROM only for development comparison | src/gb/, src/hooks/, src/probe/, src/app/*_oracle_main.cpp | oracle executables and probes |
| Differential oracles | Compare the byte-identical guest trace with the LÖVE owners | tools/check_*_oracle.py, love/oracle/ | a live guest-vs-LÖVE run |
| C++ native rules | Provide independently testable reference algorithms | src/game/, src/world/ | focused classes and pure functions |
| Verification | Enforce structure, portability, format, build, tests and fork-only headless smoke | scripts/verify.py, tools/ | standalone verifier commands |
| Scene capture | Render a named scene (spawn, topple, topple-inn, cave) of the shipping App in the fork's `--hidden` window mode, reached along the App selftests' walks, to scratch/screenshots/<scene>.png (`-colour` suffix for the colour mode); the LÖVE project gate renders `spawn` and checks the PNG | tools/capture_scene.py, love/app/render_capture.lua, main.lua | capture_scene.py [SCENE...] [--suffix=S] [--colour gb\|colour\|both] / --check; RenderCapture.from_arguments/stage/after_draw |
| Story play | A scripted player that presses keys only and walks FFA's story chapter by chapter from New Game, counting the help it is given | tools/play_story.lua, tools/story/player.lua, tools/story/chapters.lua | luajit tools/play_story.lua [CHAPTERS]; Player:leave/travel/walk/fight/beat/talk |
| Side by side | Films the original (played by a key recording in SameBoy) and our game (by the story player), lines both up at the rooms and flags they share, and makes the page with one slider and a view of every room, scene by scene | src/app/original_film_main.cpp, tools/film_original.py, tools/film_story.py, tools/story/film.lua, tools/compare_rooms.py, tools/story/album.lua, tools/compare_games.py, tools/compare/scenes.py, tools/compare/aom_archive.py, tools/compare/aom_draw.py, tools/compare/aom_rooms.py, tools/compare/aom_rooms.txt, tools/compare/viewer.html | film_original.py MOVIE; film_story.py --first N; compare_rooms.py --missing --aom APK --sheets FOLDER; compare_games.py --clip MINUTE:SECONDS |
| Teaser | Films shots for a trailer inside the shipping App: a camera that glides through a place without menus, the original's picture that rises into ours, fights played by the story player | tools/film_teaser.py, tools/story/teaser.lua, tools/story/teaser_shots.lua | python3 tools/film_teaser.py SHOTS.lua OUT [--only NAMES] [--stills] |
| Room script play | Play every script of every built room to its end; minutes long, so not in the selftest | tools/play_room_scripts.lua | luajit tools/play_room_scripts.lua MAP clear\|set |
| Palette registers | Decode DMG BGP/OBP bytes (bits 1-0 = colour 0) into shade tables and resolve them on a four-colour ramp; the Game Boy ramp | love/render/status_palette.lua, love/render/palette.lua | StatusPalette.shade_numbers/colors/resolve/background_colors/object_colors, Palette.GB_RAMP |
| Sun shadows | What the sun reaches in a frame of a hand-designed place: its map, what can shade the frame, a figure turned to the sun, the walls only the sun sees, the light asked for in the shaders | `love/render/sun_shadow.lua`, `love/render/stage_curtains.lua`, `love/render/sun_shadow_selftest.lua` | SunShadow.new/:over/:send/.GLSL, SunShadow.footprint/reaches/view/figure, StageCurtains.vertices |
| Packages | What a player downloads for each system, and the icon. | `.github/workflows/release.yml` (builds LÖVE for each), `tools/release/package.py` (puts the game in), `tools/release/sign_android.py`, `tools/release/set_up_android.py` (installs it with the ROM over adb), `packaging/make_icons.py` |
| Buttons on the glass | A phone's direction pad and buttons, which press the keys. | `love/app/glass.lua` (joins them to the app), `love/app/touch_controls.lua`, `love/render/touch_controls.lua`, `main.lua` |
| Hand-designed stages | One 3D place designed by hand (plan 0188): plan of areas, cliffs, climbs, water; where picture coordinates stand in 3D; its blocks, baked corner light, moving water and fire. | `data/diorama/stages/`, `love/world/stage.lua` (composes the sheets), `love/world/stage_records.lua` (the file's records), `love/render/stage_geometry.lua`, `love/render/stage_models.lua`, `love/render/stage_furniture.lua`, `love/render/stage_village.lua`, `love/render/stage_grove.lua`, `love/render/stage_chasm.lua`, `love/render/stage_highland.lua`, `love/render/stage_remains.lua`, `love/render/stage_gangway.lua`, `love/render/stage_marsh.lua`, `love/render/stage_mire.lua`, `love/render/stage_shore.lua`, `love/render/stage_forest.lua`, `love/render/stage_moat.lua`, `love/render/stage_castle.lua`, `love/render/stage_palace.lua`, `love/render/stage_sands.lua`, `love/render/stage_water.lua`, `love/render/stage_fire.lua`, `love/render/stage_hearth_fire.lua`, `love/render/stage_giants.lua` (FFA's giant trees), `love/render/stage_mana_tree.lua` (the Mana Tree's other shapes), `love/render/stage_gpu.lua` |
| Water under the boat | Where a chocoboat swims (collision mode 5 over FFA's live tiles) and how high the water lies there; it stands in for the terrain while the player is afloat. | love/world/water.lua, love/world/stage.lua | Water.new, Water:floor_for_step, Stage:water_at, Simulation:surface |
| Map screen | FFA's overview of the land or of a dungeon's seen rooms, from the ROM's map $07, and script $1F's shutter, wait and marker. | love/assets/overview.lua, love/app/map_overview.lua, love/render/map_overview.lua | Overview.picture, MapOverview.open/wait/close |
| Picture room | The rooms that are flat pictures: map $07's and the ending's black room, drawn as FFA's tiles | love/app/picture_room.lua | PictureRoom.draw |
| Colour mode | The authored palette file and its assignment rules: ramp per map and AoM class (an upright class falls back to its class; `unseen` for a picture no cell shows), sprite class, HUD and diorama base; Game Boy mode is the scheme without a file | data/palettes/colour.txt, love/render/colour_scheme.lua | ColourScheme.parse/load/GAME_BOY, :class_ramp/base_ramp/sprite_ramp/hud_ramp |
| Presentation settings | The player's persisted presentation settings (colour mode, tilt-shift, contact shadows, diorama base, camera lean, FFA's own vines) in settings.txt apart from the saves; the options menu (Escape, the title, the game menu) changes them; the lean itself follows a gyro or the mouse | love/app/settings.lua, love/app/options_menu.lua, love/app/camera_lean.lua, love/app.lua | Settings.load/memory_store, :get/toggle, OptionsMenu:handle/view, App:colour_scheme |
| Diorama effect | The axis-aligned 58° camera, the presented shape (a stone block merged into the plateau beside it; a cell AoM cuts along a diagonal drawn as 8x8 voxel columns), which FFA picture each terrain top and side shows (AoM's shape painted with FFA pixels as materials: a top the map's ground picture of its AoM class, an object's cell the land nearest it; a side a house front once, else the map's face picture of its AoM class tiled per level, else the dominant face over a drop of a level, else its top continuing; a side a steep AoM climb crosses the map's vine picture; a one-pixel dark contour along every top edge above a drop; FFA's own layout is never projected, because it does not line up with AoM's), the voxel trees standing where AoM places trees, the per-room diorama base under open edges, sprites anchored at their feet, contact shadows (outside hand-designed places) and the tilt-shift lens | love/render/projection.lua, love/render/terrain_shape.lua, love/render/terrain_geometry.lua, love/render/terrain_pictures.lua, love/render/terrain_art_geometry.lua, love/render/terrain_art_gpu.lua, love/render/surface_models.lua, love/render/prop_paint.lua, love/render/contact_shadow.lua, love/render/tilt_shift.lua, love/render/diorama.lua, love/render/indoor_place.lua (sprites beside indoor walls), love/render/outdoor_place.lua (sprites beside outdoor walls), love/render/boss_camera.lua (a boss's room shown whole and still) | Projection.new, TerrainShape.new/:height_at/:split, TerrainGeometry.surfaces/base_levels, TerrainPictures.new/:top/:side, TerrainArtGeometry.build/atlas_colors, SurfaceModels.groups, ContactShadow.vertices, TiltShift.radius, Diorama.draw/sprite_anchor |

## Dependency direction

text
main.lua
  └── love/app.lua
      ├── love/input.lua
      ├── love/game/* ──> love/assets/*, love/world/*
      └── love/render/*

src/app/* ──> src/game/*, src/world/*, src/render/*, src/gb/*, src/probe/*
text

The LÖVE runtime does not import C++ implementation details. The C++ oracle and the LÖVE rules
share only source-grounded data and testable behavioral contracts.

## Mapped source roots

`src/app/`, `src/core/`, `src/game/`, `src/gb/`, `src/hooks/`, `src/probe/`, `src/render/`,
`src/world/`, `love/`, and `tools/` are all covered by the ownership table above.

`love/oracle/` is deliberately outside the product composition: nothing under `love/game/`,
`love/render/` or `love/world/` requires it, and its modules compose shipping owners rather than
owning rules. Each module composes shipping owners and observes them; none re-implements a rule.
A differential whose LÖVE owner does not exist yet has no `love/oracle/` module and no comparator —
the NPC damage-recovery differential is the one still in that state (issue 0146).
