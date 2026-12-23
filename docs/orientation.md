# Orientation

This document explains how the maintained product is wired and which FFA facts are already known,
so they are not re-derived from `main.cpp`. Ownership lives in `docs/codemap.md`; capability
coverage lives in `docs/project-state.md`; open work lives in `docs/issues/`.

## Runtime flow

main.lua creates the application owner. love/app.lua resolves ROM setup, creates a room session,
advances a fixed-step clock, and submits presentation state to love/render. Input is sampled once
per host frame and converted to an action frame before simulation ticks. Rendering consumes state;
it does not mutate gameplay.

The C++ executables are development oracles. They may execute the user-supplied ROM, capture guest
state, and compare source-grounded behavior, but they are not imported by the LÖVE runtime.

## Data flow

1. love/rom_source.lua validates a user-supplied FFA ROM by identity.
2. love/assets/ decodes only bounded presentation and rule tables needed by the product; each guest
   map's header, rooms, art and scripts through love/assets/map_header.lua and its consumers.
3. love/world/world_maps.lua loads the checked-in terrain and props of every authored guest map.
4. love/game/ owns fixed-step state transitions and emits semantic presentation events.
5. love/render/ projects the shared state into the diorama and UI.

ROM bytes are never committed and are not retained as a second gameplay state authority.

## Important seams

- love/game/simulation.lua owns the deterministic state container and tick order.
- `App:update` composes one fixed step: love/app/modal_ladder.lua advances the running story, the
  chest script, the message, the menu, the level-up and the status window, and only a tick none of them
  holds runs love/app/gameplay_tick.lua (effects, attack dispatch, NPCs and projectiles, the door
  check, the move and its object touch, the shield pass, area activation, touch triggers).
  love/app/room_flow.lua starts every story and activates areas; the door, touch and object-touch
  helpers return the story they found and the tick starts it, so none of them requires room_flow back.
  love/app/session_lifecycle.lua installs, clears and restores sessions; love/app/frame_view.lua draws.
- love/game/room_npc_lifecycle.lua owns room-local NPC activation and lifetime.
- love/app/room_session.lua activates the area under the player. Crossing out of an area whose exit
  script (N+1) does something returns that story instead of activating; App runs it in the old area's
  context and activates the neighbour on the tick it completes. Activation updates the cleared-area
  history and script flag 7 before the setup prefix runs, and primes the enemy census, which App
  checks every tick to start the all-enemies-defeated script (N+2) unless a script is running.
  The entry script (N) is one program from its first byte: love/game/room_setup_runtime.lua runs its
  setup prefix for the roster and returns the pc its control flow leaves the prefix at, and the entry
  story starts at exactly that pc (`Scripts.entry_story`), or not at all when it is a lone `sEND`.
  `RoomSession:settle_actors` commits each tick's source deaths and then ticks the area's passive
  respawn (love/game/room_passive_respawn.lua, a port enhancement, issue 0159).
- Room-script loads `$F3`/`$F4` (issue 0156): love/game/room_load_sequence.lua steps the guest's jump
  table one call per tick, and its final setup is love/app/room_load.lua. `RoomSession:load` moves the
  session's location `{ map, room }`, updates the cleared history, primes the census with the old NPCs
  and installs an empty area; the entry script does not run. `$EC` RunRoomScript (issue 0169) then calls
  `RoomSession:run_room_script`, which populates the loaded room through `RoomSession:populate` (the
  same roster, setup prefix and entry story as walking in) and returns its entry story; the runner
  nests it as a call frame that keeps the caller's trigger. Walking in and loading both install an
  area through love/app/room_area.lua, and the running story's room-bound owners rebind to the
  loaded room. A load onto another authored map calls `RoomSession:enter_map`
  and love/app/world_map_install.lua rebinds the App's world, art, collision, props, attack collision,
  projectiles, navigation and shield floor query to that map (issue 0168). A location no authored map
  holds is offstage (`RoomSession:offstage()`): no gameplay tick, love/render/offstage.lua draws a
  labelled dark frame, saving refuses, and a load to an authored map or a save load leaves it.
- Touch triggers (`SCRIPT_AT_POS`, issue 0170): after the player's move in the gameplay tick,
  love/app/room_touch.lua takes the room-local source pixels before and after the step from
  `Terrain:source_pixel_position`, love/game/room_touch_trigger.lua ports moveObject's probe and
  tileScriptOrSpikeDamage's lookup over the live metatile words (love/game/room_metatile_attributes.lua),
  and a hit starts the room's story with the probe's direction byte and the player's `$C9` flags.
  Only crossing a metatile edge probes; standing on a trigger runs nothing.
- Rooms are drawn from the ROM on entry (loadMap): `RoomSession:install_room` puts the room's tiles
  (a templated room drawn for the door it is entered through, A = 0 on New Game and save loads) into
  the art runtime through love/game/room_tile_mutation.lua, which closes FFA's gates (attack class
  1-6, not open land) on the authored cells; a map install does the same for every room. Writes from
  `$B0` and attackTile last until the room is entered again.
- Doors of templated maps (issue 0171): `RoomSession:install_room` also sets the room's four door
  bytes and wDoorStates. Before the player's move, love/app/room_door.lua hands the requested
  direction and the source pixels to love/game/room_door.lua, which ports checkTileCollision's land
  door branch over the live metatile words; a door whose byte runs refuses the move, turns the player
  and starts the door's story with the door direction as A and `$C9` as C. Whether a move lands stays
  the authored world's answer. `$E0`-`$E7` reach `RoomDoor.execute` (`RoomSession:set_door`, the
  close push), and `SessionLifecycle.restore_save` reopens the door a saved position stands in
  (`RoomDoor.restore_doorway`); the save holds no wDoorStates. The runner sets script flags 1-4 from
  A at every start (setDirectionScriptFlags), which door scripts branch on.
- NPC talk (issue 0182): right after the player's move, love/app/object_touch.lua scans the area's
  class-$8x objects in object order at the new position (strictly under 16 px on both axes) and asks
  love/game/player_script_touch.lua, from the positions before the move, whether to push the object
  (it moves, the scan goes on) or talk: the player snaps to 8 px and stays, the object stands 16 px in
  front facing it, and its script starts with A = the player's side and C = $81, a death chest's on the
  chest runner and an NPC's (NPC data +$14) as a room story. An idle or blocked move only faces off.
- Dialog and shop: the message window keeps its open state across messages; `<12>` waits for every
  button to be released and then a press, and `<13>`'s answer goes through ScriptEvents
  (`yes_no_answer`, flag 127). sOPEN_SHOP parks the runner in `WAITING_SHOP` and the room story session
  drives love/game/shop_window.lua until Exit; the trade rules are love/game/vendor.lua's.
- Attack tiles: each record application of an attack object asks `AttackObjectCollision:probe`, the
  preflight plus attackTile 01:51E1 (love/game/attack_tile.lua) with the launched frame's animation
  type. The Mattock is an item in no effect list: `PlayerEffects:use_equipped_item` spends a use and
  the App launches attackFrames[$46]. Weapons still launch only the sword frame (0176).
- The NPC runtime's target list is the room lifecycle's entry list (one table). A spawn after
  activation is appended by `Lifecycle:add_source_actor`; `NpcRuntime:attach_actor` only builds its
  actor, so a target is never listed twice.
- love/game/attack_runtime.lua owns attack slots and continuation scheduling. A launch projects the
  player's position once into the player object's source Y/X, which every record of the slot is
  placed against (attackObjectFunctionNormal's getPlayerY/X); the authored position only places the
  slot in voxel space. The room story's `$BA`
  special effect (love/game/room_story_special_effect.lua) launches into this same table and drives
  `dispatch_pass(..., script_control = true)`. Under script control the pass makes no tile query and no
  NPC scan, because wMainGameStateFlags bits 2/3 are set.
- love/game/player_shield_block.lua decides whether a frontal contact is blocked;
  love/game/player_shield_contact_reaction.lua owns what the world does after that decision (both
  target timers, the class `$b0` collision byte, the push, both direction bytes) and delegates the
  push's boundary/source-tile/movement gates to love/game/npc_motion.lua. A blocked push and a
  zero-speed push are both "the target did not move", and only a move writes the `$90` target
  direction byte and the player's `$40` bit.
- love/game/window_transition.lua owns source-timed window rows.
- love/game/save_controller.lua owns user-facing save/load transactions.
- love/world/terrain.lua owns one map's walkability: a step lands on ground (a floor not marked `x` blocked)
  and keeps its level, or crosses a climb's guest path between exactly its two levels. A position is
  the actor's feet in AoM's frame; feet on a row edge stand on both rows of their room
  (`Terrain:standing_cell`, own level first, no corner cuts), so they reach a north or south wall's
  line, where FFA fires door touches and lands players. FFA's lower-8px-row probe is one of those
  cells at every 8px-aligned position (issue 0184).
  data/diorama/terrain/README.md is the authoring guide.
- love/world/stage.lua reads a hand-designed 3D place (plan 0188): a map's outdoor data/diorama/stages/<map>-<name>.stage
  files are sheets of one continuous world, an indoor file is a place of its own.
  Its rooms replace their .terrain files. Actors keep FFA's picture coordinates there (`position.z` is the
  picture row); `Stage:lift` gives the 3D place, where high ground lies further south than its picture row.
  love/render/stage_geometry.lua builds its blocks and baked light, stage_models.lua what stands outdoors
  (hut, trees, vines, steps), stage_furniture.lua the rooms' furniture and light, stage_water.lua its water, stage_gpu.lua
  draws them; love/render/diorama.lua draws the stage the player is in, or else the old terrain scene.
- love/world/walkability.lua is the one query actors use: terrain ground and steps, then the props
  on that ground. FFA's per-tile collision is not a walkability authority; an object's collision
  byte only chooses free (mode 0), blocked (modes 6 and 7) or the authored world
  (love/game/object_collision_mode.lua). Story `$B0` tile writes close or reopen authored cells
  through love/game/room_tile_mutation.lua and refuse to open a cell the world has no ground for.
- love/world/support_geometry.lua owns support queries for authored terrain.
- love/render/projection.lua owns the shared camera projection basis: an orthographic camera that
  keeps FFA's axis-aligned view (screen x is world x) and pitches down 58° so heights read while the
  ground stays near top-down. Sprites stand on the camera's right/up axes at full pixel size.
- Every colour in LÖVE resolves through love/render/status_palette.lua: a DMG register's bits 1-0
  hold colour 0's shade (Pan Docs), so BGP $e4 is the identity, and the shade indexes a four-colour
  ramp from love/render/colour_scheme.lua (the GB ramp, or data/palettes/colour.txt in colour mode).
  love/app/settings.lua persists the mode; F1 toggles it, F2 the tilt-shift.
- love/render/diorama.lua composes GPU resources and draw passes.
- love/oracle/ holds the LÖVE native legs of the guest-vs-native differentials. They compose
  shipping owners and never re-implement a rule.

These owners are peers. Entry points compose them but do not absorb their state machines.

## Coordinate and atlas conventions

FFA source positions remain integer pixel coordinates. Authored terrain uses a 1/16-cell lattice;
room-local coordinates are converted to map-space before querying supports or drawing connected
rooms. `Terrain:source_pixel_position` is the one map-to-source projection: a lattice position maps
exactly to the room-local byte Y/X the guest's object routines hold, and an off-lattice position is
refused. `Terrain:position_from_source` is its exact inverse: whole source pixels in an integral room
map to the map-space position `floor_at` reads (never the presentation `project_position` gives). Every guest-pixel consumer (attack launch, touch probes, NPC actors and projectiles, shield
contact, story steps) asks it rather than converting on its own. Sprite and font decoders preserve source tile order and palette indices. Point filtering is
required for source-art presentation and target-size verification.

Conventions that hold for the C++ renderer and the oracle, recorded because they are expensive to
re-derive:

- **World space.** One metatile = 16 guest pixels = **1 world unit**; a room is 10 x 8 units. `x`
  grows east, `z` grows south, `y` is up, and `screen_px / 16.0` converts directly in both axes.
  The camera sits on **+z** looking down and north, so "facing the camera" means +z.
- **Sun.** `render::make_lighting_frame()` places the shared key at world `-x, +y, -z` (top-left in
  the yaw-zero camera). Both the Lambert shading and the 1024x1024 shadow camera consume that one
  frame, so north-facing cliff shadows travel south-east onto the visible lower ground.
- **Actor baseline and OAM bias.** OAM's visible pixels begin at raw `(x - 8, y - 16)`, but entity
  WRAM `x`,`y` match the metasprite's raw OAM anchor: `x` is its horizontal centre and `y` is its
  16px baseline/foot. Do **not** subtract the hardware bias when mapping an entity into world space.
- **Tile atlases.** 128x256 R8, one byte per pixel holding a colour **index 0-3**, never a colour.
  16 slots across, 32 down = 256 slots per VRAM bank, bank 1 stacked under bank 0
  (`slot = tile + 256*bank`). BG honours LCDC bit 4; **OBJ always uses `$8000`**.
- **Billboards are free of the camera.** A character's quads share one world position (its feet) and
  differ only by camera-space offsets applied with the resolved camera-right/up axes, so moving the
  camera never rebuilds sprite geometry. `camera_basis()` resolves a pose into eye/forward/right/up
  and is public precisely so it can be tested without a GPU.
- **Room addressing is one byte everywhere:** `sceneId = (roomX << 4) | roomY`, used by the DX colour
  chain and independently by `scriptOpCodeLoadRoom` (bank00:`$11b7`). A room reading `(0,0)` mid-load
  is the `$2b59` zeroing window, not a decoding error.

## Verification traps

- A room rasteriser checks extraction; it is not the product view.
- A guest trace proves source observation, not native fidelity by itself.
- A headless run must use the maintained fork with dummy video/audio devices.
- A rendering run uses the fork's `--hidden` mode: the window is created unmapped on the user's own
  display session, presents without vsync, logs dialogs and errors and exits 1 on an error; conf.lua
  turns audio off for it. `tools/capture_scene.py` is the maintained capture path; never Xvfb, an
  offscreen video driver or a stripped DISPLAY/WAYLAND_DISPLAY.
- A real-ROM run must use a user-provided path and must never write the ROM to the repository.
- Widescreen coverage changes projection and draw-area policy; it never samples adjacent frames.

Traps this project has actually fallen into, all still live:

- **A stale CMake cache pins SDL3's exact soname.** After a system SDL upgrade the build fails with
  `libSDL3.so.0.4.x ... missing`. Re-run `cmake -S . -B build -G Ninja`; it is not a code problem.
- **ROM metatile tile numbers are source indices, not cache slots.** Reading one as a live atlas slot
  put the HUD font on the terrain. Keep the source-domain answer; do not reintroduce the guest's
  first-use VRAM allocation as a renderer dependency.
- **The DX colour chain has two selector tables and both have sentinels.** Bank `$11` holds two
  identical-shape 16x256 tables — the ATTRIBUTE page at bias `$41` and the PALETTE block at bias
  `$61`. They agree on only 228 of 1100 rooms, so one number standing in for both mis-colours 872.
  Entry **0 means block `$1f`** and **`$7f` is computed at run time** from live `[$d7d4]`, which the
  ROM alone cannot supply (6 rooms). Bank `$11` holds the attribute page; the palette block is its
  own table.
- **A warp that lands the room has not necessarily drawn it.** `--goto` guest-calls
  `drawRoomFromMap`, which never reprograms palette RAM, so a palette derivation "confirms" at 64/64
  against block 0. Use `--goto-script`, which lets the game's own engine load the room. Any
  capture is still checked for blankness first, because a uniform picture otherwise reads as
  catastrophic extraction failure.
- **A clean script load leaves the STATUS WINDOW on screen** (72 cells on map `$00` (5,5)), so a
  pixel comparison must exclude rows at/below WY when the window is enabled.
- **A tile-aligned scroll is not a reason to skip a comparison.** SCX/SCY record where a room sits
  in the wrapping 32x32 BG map, not on screen. What genuinely cannot be sampled per cell is a
  scroll that is not a multiple of 8.
- **The DX patch edits metatile tables (bank 08) and relocates room data into banks the base ROM
  does not have** (map `$07` lives at bank `$18` there). "Use the base ROM" is right for collision
  analysis and wrong for comparing anything a DX run produced.
- **IPS expansion pads `$00`, not `$ff`.** The other way silently corrupts a growing patch.
- **A verifier that reconstructs the guest's inputs will lie to you, convincingly.** The collision
  probe once counted nine "agreements" on frames where the game made no collision call. Hook the
  routine, take the guest's own registers as inputs and the flag the caller branches on as the
  answer.
- **`ldh A,[C]` hides an I/O read from grep.** Enumerating rLY reads by symbol finds five sites and
  misses `$1e0e`, which reaches `$ff44` through C, plus six rSTAT polling loops.
- **A fit that plateaus below 100% with close rivals is a wrong model, not a noisy measurement.**
- **Never infer an object's side from one top-down tile, its pixels, or passability bits.** Named
  objects get volume only from `.vox`; that extrusion is a recorded dead end.

## Differential oracles

The guest-vs-native differentials are two-legged. The guest leg is always the byte-identical C++
producer under `src/app/*_oracle_main.cpp` (built, and `--selftest`-registered as CTest). The native
leg is `love/oracle/<name>.lua` composed of shipping LÖVE owners, and the comparator
`tools/check_<name>_oracle.py` compares the two and refuses a missing or incomplete corpus.
Currently retargeted: NPC death rewards, consumable items (Crystal plus the stat-buff family) and
NPC Mute/Sleep status. The rest are named as missing ports with the oracle to rebuild in
`docs/issues/0145` through `docs/issues/0153`.

When retargeting one: the native leg must read only shipping owners, and a compared field with no
LÖVE owner is a reason to stop and open an issue — never to weaken the comparator or substitute a
neighbouring rule.

## Useful commands

    luajit love/selftest.lua
    uv run --frozen python tools/check_love_project.py
    uv run --frozen python tools/capture_scene.py [hill-whole hill-hut spawn topple topple-inn cave] [--suffix=-after]
    uv run --frozen python scripts/verify.py
    uv run --frozen python tools/aom_room_reference.py room 3,7   # needs the private AoM cache
