local Input = require("love.input")
local Simulation = require("love.game.simulation")
local Attack = require("love.game.attack")
local Walkability = require("love.world.walkability")
local ActiveAttack = require("love.game.active_attack")
local AttackRuntime = require("love.game.attack_runtime")
local NpcRuntime = require("love.game.npc_runtime")
local ProjectileRuntime = require("love.game.projectile_runtime")
local PlayerCombat = require("love.game.player_combat")
local MessageController = require("love.game.message_controller")
local PlayerStatus = require("love.game.player_status")
local ShieldContactSession = require("love.game.player_shield_contact_session")
local StatusInfliction = require("love.game.status_infliction")
local AudioSession = require("love.game.audio_session")
local RomStore = require("love.assets.rom_store")
local SaveStore = require("love.game.save_store")
local SaveController = require("love.game.save_controller")
local SessionSnapshot = require("love.game.session_snapshot")
local NativeMenu = require("love.game.native_menu")
local TitleScreen = require("love.game.title_screen")
local TitleArtRender = require("love.render.title_art")
local PresentationAssets = require("love.app.presentation_assets")
local RomSetup = require("love.app.rom_setup")
local RoomArea = require("love.app.room_area")
local SessionBootstrap = require("love.app.session_bootstrap")
local RoomStoryBootstrap = require("love.app.room_story_bootstrap")
local RoomTouch = require("love.app.room_touch")
local RoomDoor = require("love.app.room_door")
local WorldMapInstall = require("love.app.world_map_install")
local Diorama = require("love.render.diorama")
local RomSetupRender = require("love.render.rom_setup")
local StatusRender = require("love.render.status")
local NativeMenuRender = require("love.render.native_menu")
local LevelUpRender = require("love.render.level_up")
local MessageRender = require("love.render.message")
local FfaFont = require("love.render.ffa_font")
local StatusHud = require("love.render.status_hud")
local OffstageRender = require("love.render.offstage")

local App = {}
App.__index = App
App.FIXED_STEP_SECONDS = 1 / 59.727500569606
-- FFA's title room is 160x128 source pixels; presented at an integer scale so the art is
-- point-filtered rather than resampled.
App.TITLE_ART_SCALE = 4
local FACING_INDEX = { east = 0, west = 1, north = 2, south = 3 }

local function default_filesystem()
    return {
        read = function(_, path)
            local data, error_message = love.filesystem.read(path)
            assert(data, error_message or ("cannot read " .. path))
            return data
        end,
        list = function(_, path)
            return love.filesystem.getDirectoryItems(path)
        end,
        exists = function(_, path)
            return love.filesystem.getInfo(path) ~= nil
        end,
    }
end

function App.new(filesystem, arguments)
    local app = setmetatable({
        filesystem = filesystem or default_filesystem(),
        rom_path = RomSetup.argument(arguments),
        player_poses = nil,
        room_art_runtime = nil,
        hud_font = nil,
        status_hud = nil,
        input = Input.new(),
        attack = Attack.new(),
        attack_runtime = AttackRuntime.new(),
        npc_runtime = NpcRuntime.new(),
        projectile_runtime = ProjectileRuntime.new(),
        player_combat = nil,
        inventory = nil,
        progression = nil,
        level_up = nil,
        message_controller = MessageController.new(),
        last_level_up = nil,
        player_vitals = nil,
        player_mana = nil,
        player_stats = nil,
        will_charge = nil,
        player_effects = nil,
        last_player_effect = nil,
        player_status = PlayerStatus.new(0),
        status_infliction = StatusInfliction.new(),
        player_object = nil,
        shield_contact = nil,
        last_shield_contact = nil,
        last_status_tick = nil,
        audio_session = nil,
        random_state = nil,
        rom_bytes = nil,
        item_tables = nil,
        progression_tables = nil,
        behavior_table = nil,
        projectile_definitions = nil,
        attack_frame = nil,
        attack_programs = nil,
        item_attack_frames = nil,
        accumulator = 0,
        world_maps = nil,
        world = nil,
        props = {},
        prop_collision = nil,
        actors = {},
        targets = {},
        chests = {},
        room_npc_lifecycle = nil,
        room_session = nil,
        chest_session = nil,
        room_story_session = nil,
        room_story_events = nil,
        room_story_visual_effects = nil,
        simulation = nil,
        title_screen = nil,
        control = nil,
        error_message = nil,
        rom_ready = false,
    }, App)
    local rom_store
    if love and love.filesystem then
        rom_store = RomStore.new()
    else
        rom_store = RomStore.unavailable()
    end
    app.rom_setup = RomSetup.new(function(selection)
        app:load(selection.bytes)
    end, rom_store)
    local save_store = love and love.filesystem and SaveStore.new() or SaveStore.unavailable()
    app.player_menu = NativeMenu.new(nil, function()
        return PlayerCombat.refresh_from_inventory(app.player_combat, app.inventory, app.player_stats.values)
    end)
    app.save_controller = SaveController.new(save_store,
        function() return app:capture_save() end,
        function(snapshot) return app:restore_save(snapshot) end)
    app.title_screen = TitleScreen.new(save_store, function(choice)
        return app:start_session(choice)
    end)
    return app
end

-- Everything a live session owns. The startup path clears it before a decision exists and the
-- failed-load path clears it again, so a session is never half-installed and drawable.
function App:clear_session()
    self.simulation, self.actors, self.targets, self.chests = nil, {}, {}, {}
    self.room_npc_lifecycle, self.room_session, self.chest_session = nil, nil, nil
    self.room_story_session, self.room_story_events, self.room_story_visual_effects = nil, nil, nil
    self.level_up, self.last_level_up, self.player_effects = nil, nil, nil
    self.player_combat, self.inventory, self.progression = nil, nil, nil
    self.player_vitals, self.player_mana, self.player_stats, self.will_charge = nil, nil, nil, nil
    self.random_state, self.accumulator = nil, 0
    self.player_object, self.shield_contact, self.last_shield_contact = nil, nil, nil
    self.projectile_runtime:clear()
end

-- The one path from a decision to a live session. The canonical new-game owner installs every
-- player owner, the room session binds to those owners, and the authored room activates around the
-- player's spawn. Nothing here restates a startup value: the projection is the authority.
function App:start_new_game()
    local started, start_error = SessionBootstrap.start(self)
    if not started then return { ok = false, error = start_error } end
    self.player_combat, self.inventory, self.progression = started.combat, started.inventory,
        started.progression
    self.level_up, self.player_vitals, self.player_mana = started.level_up, started.vitals, started.mana
    self.player_stats, self.player_status, self.will_charge = started.stats, started.status, started.will
    self.random_state, self.player_effects, self.room_session = started.random_state,
        started.player_effects, started.room_session
    self.attack_runtime:configure(started.combat, started.random_state,
        function(anchor) return self.world:source_pixel_position(anchor) end,
        function(flags, source, anchor, animation)
            return self.attack_collision:probe(flags, source, anchor, animation)
        end,
        function(request_id) return self.audio_session:sound_effect(request_id) end)
    self.projectile_runtime:configure(self.projectile_definitions, self.world, self.random_state,
        self.player_combat, self.prop_collision)
    self.player_menu:set_inventory(self.inventory)
    self.simulation = Simulation.new(self.world_maps.spawn, self.world, self.prop_collision)
    -- `poses`/`status` are render handles, not state: the sprite set and the authoritative
    -- wPlayerSpecialFlags owner, both minted once per new game and restored in place on load. Without the
    -- status handle the Moogle pose family and the Dark palette are unselectable.
    self.simulation.poses, self.simulation.status = self.player_poses, self.player_status
    -- The player's body object record and the composed shield-contact pass. The guest runs
    -- checkNpcsForCollisions from moveObject ($0988), so the record must exist before the first movement.
    local body = ShieldContactSession.new_player_object(self.simulation.position)
    assert(body.ok, body.error)
    self.player_object = body.record
    assert(ShieldContactSession.face(self.player_object, self.simulation.facing).ok)
    self.shield_contact = ShieldContactSession.new(self.player_object,
        Walkability.step_query(self.world, self.prop_collision),
        function(position) return self.world:source_pixel_position(position) end)
    self.last_shield_contact = nil
    WorldMapInstall.install(self, self.world_maps:entry(self.world_maps.spawn.map))
    local activated = self:activate_room(true)
    if not activated.ok then
        self:clear_session()
        return { ok = false, error = activated.error }
    end
    return { ok = true, kind = "new_game", projection = started.projection }
end

-- New Game enters the canonical projection. Load enters it and then restores the chosen slot through
-- the transactional controller, so a refused load leaves the title screen rather than a world that
-- does not match the save the player asked for.
function App:start_session(choice)
    local started = self:start_new_game()
    if not started.ok or choice.kind ~= "load" then return started end
    local loaded = self.save_controller:execute("load", choice.slot)
    if not loaded.ok then
        self:clear_session()
        return { ok = false, error = loaded.error }
    end
    return { ok = true, kind = "load", slot = choice.slot }
end

-- The startup menu owns input until it decides; the frame it consumes carries the confirm edge, so
-- the session never sees the button that started it.
function App:advance_title_screen()
    if not self.title_screen:is_active() then return end
    self.title_screen:handle(self.input:consume_frame().newly_pressed_buttons)
end

function App:capture_save()
    return SessionSnapshot.capture(self)
end

function App:restore_save(snapshot)
    if self.room_session and (self.room_session.runner:is_active()
        or self.room_story_session and self.room_story_session:is_active()) then
        return { ok = false, error = "cannot load during an active room script" }
    end
    local restored = SessionSnapshot.restore(self, snapshot)
    if not restored.ok or not self.room_session then return restored end
    WorldMapInstall.install(self, self.room_session:enter_map(snapshot.map))
    local activated = self:activate_room(true)
    if activated.ok then activated = RoomDoor.restore_doorway(self) end
    if not activated.ok then
        self.error_message = activated.error
        self.simulation = nil
    end
    return activated
end

function App:activate_room(force)
    if not self.room_session then return { ok = true, changed = false } end
    local activated = self.room_session:activate(self.simulation.position, force)
    if activated.ok and activated.exit_story then
        local exit = self:start_room_story(activated.current, activated.exit_story)
        if not exit.ok then return exit end
    end
    if not activated.ok or not activated.changed then return activated end
    local current = activated.current
    local installed = RoomArea.install(self, current)
    if not installed.ok then return installed end
    self.room_story_session, self.room_story_events, self.room_story_visual_effects = nil, nil, nil
    if current.entry_story then
        local story = self:start_room_story(current, current.entry_story)
        if not story.ok then return story end
    end
    return activated
end

function App:start_room_story(current, area_story, trigger)
    local story = RoomStoryBootstrap.start(self, current, area_story, FACING_INDEX, trigger)
    if not story.ok then return story end
    self.room_story_session, self.room_story_events = story.session, story.events
    self.room_story_visual_effects = story.visual_effects
    return story
end

function App:check_all_enemies_defeated()
    if not self.room_session then return end
    local running = self.room_session.runner:is_active()
        or self.room_story_session ~= nil and self.room_story_session:is_active()
    local checked = self.room_session:check_all_enemies_defeated(running)
    assert(checked.ok, checked.error)
    if checked.story then
        local started = self:start_room_story(self.room_session.current, checked.story)
        assert(started.ok, started.error)
    end
end

function App:advance_save_menu(frame)
    if not self.player_menu:is_open() then
        local menu_pressed = math.floor(frame.newly_pressed_buttons / Input.MENU) % 2 == 1
        if menu_pressed and not self.status_infliction:is_active() and not self.attack_runtime:is_active() then
            self.player_menu:handle(frame.newly_pressed_buttons)
            return true
        end
        return false
    end
    local action = self.player_menu:handle(frame.newly_pressed_buttons)
    if action and action.kind == "execute" then
        local result = self.save_controller:execute(action.operation, action.slot)
        if result.ok then
            local verb = action.operation == "save" and "Saved" or "Loaded"
            self.player_menu:set_message(string.format("%s slot %d", verb, action.slot))
        else
            self.player_menu:set_message(result.error)
        end
    end
    return true
end

function App:advance_level_up(frame)
    if not self.level_up then return false end
    local result = self.level_up:handle(frame.newly_pressed_buttons, self.player_stats.values,
        self.player_vitals, self.player_mana, self.player_effects.stat_buff,
        function() return PlayerCombat.refresh(self.player_combat, self.player_stats.values) end)
    assert(result.ok, result.error)
    if result.changed or result.started or result.completed or result.stats_applied then
        self.last_level_up = result
    end
    return result.blocks_gameplay == true
end

function App:advance_status_window(held_buttons)
    local was_active = self.status_infliction:is_active()
    local result = self.status_infliction:tick(held_buttons)
    assert(result.ok, result.error)
    if result.completed then
        local applied = self.player_status:inflict(result.status_mask)
        assert(applied.ok, applied.error)
        assert(self.audio_session:music_request(result.music_id))
    end
    return was_active or result.blocks_gameplay
end

function App:tick_player_status()
    local result = self.player_status:tick(self.player_vitals.max_hp, self.player_vitals.current_hp, 0)
    assert(result.ok, result.error)
    if result.damage > 0 then
        assert(self.player_vitals:subtract_damage(result.damage).ok)
    end
    if result.healing > 0 then
        assert(self.player_vitals:restore_health(result.healing).ok)
    end
    self.last_status_tick = result
end

function App:queue_status_after_hit(hit)
    if self.status_infliction:is_active() or not self.random_state
        or hit.damage == nil or hit.damage <= 0 then
        return false
    end
    local roll = PlayerStatus.resolve_infliction(hit.status_effect or 0, self.random_state:next_byte())
    assert(roll.ok, roll.error)
    hit.status_inflicted = roll.inflicted
    hit.status_random_byte = roll.random_byte
    if roll.inflicted ~= 0 then
        local queued = self.status_infliction:begin(roll.inflicted, self.input.held_buttons)
        assert(queued.ok, queued.error)
        if queued.started then assert(self.audio_session:sound_effect(queued.sfx_id)) end
        return queued.started
    end
    return false
end

-- Decodes the presentation assets and opens the startup menu. It installs no player owner and no
-- simulation: a session exists only after the title screen decides, so nothing here advances a tick.
function App:load(rom_bytes)
    self:release()
    self.rom_ready = false
    self.error_message = nil
    self:clear_session()
    self.message_controller:reset()
    local rom = self.rom_setup:resolve(rom_bytes, self.rom_path)
    self.rom_bytes = rom
    self.rom_ready = rom ~= nil
    -- The playback owner exists for the whole session, ROM or not: the source owners call its
    -- request boundary unconditionally, so it must always answer.
    self.audio_session = AudioSession.new({ rom = rom })
    if rom then self.title_screen:attach_rom(rom) end
    -- A decoder that raises is as much a provisioning failure as one that refuses, and both must land on
    -- the error panel rather than tearing down the callback: the decoders index the ROM directly.
    local ok, decoded = pcall(PresentationAssets.decode, self.filesystem, rom)
    if not ok then
        self.error_message = tostring(decoded)
        return
    end
    if not decoded.ok then
        self.error_message = decoded.error
        return
    end
    self.world_maps = decoded.world_maps
    WorldMapInstall.install(self, self.world_maps:entry(self.world_maps.spawn.map))
    if decoded.hud_tiles then
        local font, font_error = FfaFont.new(decoded.hud_tiles)
        assert(font, font_error)
        self.hud_font = font
        local hud, hud_error = StatusHud.new(decoded.hud_tiles, font)
        assert(hud, hud_error)
        self.status_hud = hud
    end
    self.player_poses = decoded.player_poses
    self.behavior_table = decoded.behavior_table
    self.projectile_definitions = decoded.projectile_definitions
    self.attack_frame = decoded.attack_frame
    self.attack_programs = decoded.attack_frame and decoded.attack_frame.programs
    self.item_attack_frames = decoded.item_attack_frames
    self.item_tables = decoded.item_tables
    self.progression_tables = decoded.progression_tables
    if self.rom_ready then
        self.rom_setup.ready = true
        self.rom_setup.status = ""
        -- The title screen is open before the first update and consumes the frame that carries a
        -- decision, so no gameplay tick can be spent before the player has chosen.
        self.title_screen:open()
    end
end

function App:begin_message(bytes, hero_name, heroine_name)
    if not self.simulation or not self.world then
        return { ok = false, error = "message requires an initialized native session" }
    end
    local source = self.world:source_pixel_position(self.simulation.position)
    if not source then return { ok = false, error = "message player position has no source projection" } end
    return self.message_controller:begin(bytes, source.y, hero_name, heroine_name)
end

function App:keypressed(key)
    if not self.rom_ready then
        local setup_result = self.rom_setup:keypressed(key)
        if setup_result.handled ~= false then
            return
        end
    end
    self.input:keypressed(key)
end

function App:textinput(text)
    if not self.rom_ready then
        self.rom_setup:textinput(text)
    end
end

function App:filedropped(file)
    if self.rom_ready then
        return
    end
    self.rom_setup:accept_file(file)
end

function App:start_attack(frame)
    if not self.attack_frame or not self.attack_programs then
        self.attack:finish_dispatch(false)
        return
    end
    local facing = FACING_INDEX[self.simulation.facing]
    self.player_combat.will_charge = self.will_charge.charge
    local holding_direction = frame.actions.right or frame.actions.left
        or frame.actions.up or frame.actions.down
    local stream_index = ActiveAttack.normal_stream_index(facing, holding_direction)
    local program = self.attack_programs[stream_index + 1]
    if not self.attack_runtime:begin(self.attack_frame, program, facing, self.simulation.position,
        self.targets) then
        self.attack:finish_dispatch(false)
        return
    end
end

function App:start_spell_attack(effect, frame)
    if not self.item_attack_frames or not effect or not (effect.attack_spell or effect.no_effect) then return false end
    local public_id = effect.spell_id or effect.item_id
    local frame_type = self.item_attack_frames.animation_types[public_id]
    local frame_definition = frame_type and self.item_attack_frames.frames[frame_type]
    if not frame_definition then return false end
    local facing = FACING_INDEX[self.simulation.facing]
    local holding_direction = frame.actions.right or frame.actions.left
        or frame.actions.up or frame.actions.down
    local stream_index = ActiveAttack.normal_stream_index(facing, holding_direction)
    effect.animation_type, effect.follow_up_frames, effect.stream_index = frame_type,
        self.item_attack_frames.frames, stream_index
    return self.attack_runtime:begin(frame_definition, frame_definition.programs[stream_index + 1], facing,
        self.simulation.position, self.targets, effect)
end

function App:attach_control(control)
    self.control = control
end

function App:publish_control()
    if self.control then
        self.control:publish(self)
    end
end

-- The startup decision comes before any tick: with no session there is nothing to advance, and the
-- title screen's own release gate keeps the confirming button out of the first gameplay frame.
function App:update(delta_seconds)
    if self.control then
        self.control:poll_input(self.input)
    end
    if not self.rom_ready then
        self:publish_control()
        return
    end
    if not self.simulation then
        self:advance_title_screen()
        self:publish_control()
        return
    end
    if not self.title_screen:input_released(self.input.held_buttons) then
        self:publish_control()
        return
    end
    self.accumulator = self.accumulator + math.max(0, delta_seconds)
    local tick_limit = 8
    local ticks = 0
    while self.accumulator >= App.FIXED_STEP_SECONDS and ticks < tick_limit do
        local frame = self.input:consume_frame()
        local story_active = self:advance_room_story()
        local chest_active = not story_active and self:advance_chest_script()
        local message_active = not story_active and not chest_active and self:advance_message()
        local menu_active = not chest_active and not message_active and self:advance_save_menu(frame)
        local level_up_active = not chest_active and not message_active and not menu_active
            and self:advance_level_up(frame)
        local status_active = not chest_active and not message_active and not menu_active and not level_up_active
            and self:advance_status_window(self.input.held_buttons)
        -- Offstage there is no authored world to simulate; only a load to an authored map or a save load leaves.
        if not story_active and not chest_active and not message_active and not menu_active and not level_up_active
            and not status_active and not self.room_session:offstage() then
            self:tick_player_status()
            local timer_result = self.player_effects:advance_normal_timers()
            assert(timer_result.ok, timer_result.error)
            assert(self.player_effects:advance_stat_buff().ok)
            local expired = self.player_effects:expire_stat_buff()
            assert(expired.ok, expired.error)
            local item_pressed = math.floor(frame.newly_pressed_buttons / Input.ITEM) % 2 == 1
            local spell_pressed = math.floor(frame.newly_pressed_buttons / Input.SPELL) % 2 == 1
            local effect_requested = self.simulation:can_combat() and (item_pressed or spell_pressed)
            self.last_player_effect = nil
            if self.simulation:can_combat() and item_pressed then
                self.last_player_effect = self.player_effects:use_equipped_item(self.targets,
                    self.item_attack_frames.animation_types)
            elseif self.simulation:can_combat() and spell_pressed then
                self.last_player_effect = self.player_effects:cast_equipped_spell(self.targets)
            end
            local launched = self.last_player_effect and self.last_player_effect.ok
            if launched and (self.last_player_effect.attack_spell or self.last_player_effect.no_effect) then
                assert(self:start_spell_attack(self.last_player_effect, frame),
                    "offensive attack frame could not start")
            end
            local started = self.simulation:can_combat() and not effect_requested
                and self.attack:route_input(frame.newly_pressed_buttons, false, 0)
            if started then
                self:start_attack(frame)
            else
                -- bank01 $4eae-$4ede: gated on state $02, then $4eca runs the pass unconditionally,
                -- so an empty slot table still completes -- issue 0142's whole content.
                self.attack_runtime:tick(self.targets)
                self.attack:advance_attack_state(function()
                    return self.attack_runtime.last_pass or { survivors = 0 }
                end)
            end
            local movement = self.attack_runtime:is_active() and {} or frame.actions
            local npc_update = self.npc_runtime:tick(self.simulation.position, self.player_vitals.current_hp)
            assert(npc_update.ok, "NPC runtime failed")
            local settled = self.room_session:settle_actors(npc_update.chest_selections, self.npc_runtime,
                self.simulation.position)
            assert(settled.ok, settled.error)
            for _, request in ipairs(npc_update.spawn_requests) do
                local spawned = self.projectile_runtime:spawn(request, self.simulation.position)
                assert(spawned.ok, spawned.error)
            end
            local player_facing = FACING_INDEX[self.simulation.facing]
            local projectile_update = self.projectile_runtime:tick(self.simulation.position, player_facing,
                self.targets)
            assert(projectile_update.ok, projectile_update.error)
            for _, hit in ipairs(projectile_update.hits) do
                assert(self.player_vitals:subtract_damage(hit.damage).ok)
                self:queue_status_after_hit(hit)
            end
            local before_move = self.simulation.position
            local door = RoomDoor.before_move(self, movement)
            assert(door.ok, door.error)
            self.simulation:tick(door.started and {} or movement)
            -- checkNpcsForCollisions runs from moveObject, so the pass follows the move and precedes
            -- activate_room; the owner keeps the direction byte's $40 pushed bit across the facing change.
            local followed = ShieldContactSession.follow(self.player_object, self.simulation.position,
                self.simulation.facing)
            assert(followed.ok, followed.error)
            local contact = self.shield_contact:resolve(self.targets,
                self.player_combat.shield_elements or 0, self.player_combat.main_game_state or 0)
            assert(contact.ok, contact.error)
            self.last_shield_contact = contact.blocked and contact.object_id or nil
            local activated = self:activate_room(false)
            assert(activated.ok, activated.error)
            if self.chest_session and (not self.room_story_session or not self.room_story_session:is_active()) then
                local touched = self.chest_session:try_touch()
                assert(touched.ok, touched.error)
            end
            local probed = RoomTouch.after_move(self, before_move)
            assert(probed.ok, probed.error)
        end
        self:check_all_enemies_defeated()
        -- One sound tick per fixed step: the source runs soundEffectPlayStep once per frame, and
        -- the decoded voice renders a frame of PCM per advance.
        assert(self.audio_session:tick())
        self.accumulator = self.accumulator - App.FIXED_STEP_SECONDS
        ticks = ticks + 1
    end
    if ticks == tick_limit then
        self.accumulator = 0
    end
    self:publish_control()
end

function App:advance_chest_script()
    if not self.chest_session then return false end
    local result = self.chest_session:tick(self.input.held_buttons)
    assert(result.ok, result.error)
    return result.blocks_gameplay
end

function App:advance_room_story()
    if not self.room_story_session then return false end
    local result = self.room_story_session:tick(self.input.held_buttons)
    assert(result.ok, result.error)
    -- The exit script has finished, so the area the player crossed into loads now.
    if not self.room_story_session:is_active() and self.room_session:is_departing() then
        local activated = self:activate_room(false)
        assert(activated.ok, activated.error)
    end
    return result.blocks_gameplay
end

function App:advance_message()
    if not self.message_controller:is_active() then return false end
    local result = self.message_controller:tick(self.input.held_buttons)
    assert(result.ok, result.error)
    return true
end

function App:draw()
    local width, height = love.graphics.getDimensions()
    if self.error_message then
        love.graphics.clear(0.035, 0.047, 0.075, 1)
        love.graphics.setColor(1, 0.45, 0.4, 1)
        love.graphics.printf("LÖVE2D migration could not load authored terrain:\n" .. tostring(self.error_message),
            32, height * 0.4, width - 64, "center")
        return
    end
    if not self.rom_ready then
        RomSetupRender.draw(self.rom_setup:view(), width, height)
        return
    end
    -- The title screen is the whole presentation until there is a session to draw, and the session
    -- cannot exist without a decision, so the gameplay view is unreachable from here.
    if not self.simulation then
        love.graphics.clear(0.035, 0.047, 0.075, 1)
        local title = self.title_screen:view()
        NativeMenuRender.draw(title, width, height)
        -- FFA's crest and wordmark above the panel; a refused decode draws nothing.
        if title.art then
            if not self.title_art then self.title_art = assert(TitleArtRender.new(title.art)) end
            self.title_art:draw(width, height, 1)
        end
        return
    end
    local offstage = self.room_session and self.room_session:offstage()
    if offstage then
        OffstageRender.draw(offstage, width, height)
    else
        Diorama.draw(self.world, self.simulation, width, height, self.props, self.actors,
            self.projectile_runtime.projectiles, self.chests, self.room_art_runtime:current(),
            self.room_story_visual_effects)
    end
    local hud_drawn, hud_error = self.status_hud:draw({ hp = self.player_vitals.current_hp,
        mana = self.player_mana.current_mana, money = self.progression.money,
        will_charge = self.will_charge.charge }, width, height)
    assert(hud_drawn, hud_error)
    StatusRender.draw(self.status_infliction:view(), width, height, self.hud_font)
    MessageRender.draw(self.message_controller:view(), width, height, self.hud_font)
    if self.level_up then
        LevelUpRender.draw(self.level_up:view(self.player_stats.values), width, height)
    end
    NativeMenuRender.draw(self.player_menu:view(self.inventory.item_definitions, self.inventory.spell_definitions,
        self.inventory.equipment_definitions), width, height)
    if self.room_story_visual_effects then
        self.room_story_visual_effects:draw_overlay(width, height)
    end
end

function App:release()
    if self.audio_session then assert(self.audio_session:release()) end
    self.audio_session = nil
    if self.title_art then self.title_art:release() end
    self.title_art = nil
    if self.status_hud then self.status_hud:release() end
    if self.hud_font then self.hud_font:release() end
    self.status_hud, self.hud_font = nil, nil
    Diorama.release()
end
return App
