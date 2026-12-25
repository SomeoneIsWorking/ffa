local Input = require("love.input")
local Attack = require("love.game.attack")
local AttackRuntime = require("love.game.attack_runtime")
local NpcRuntime = require("love.game.npc_runtime")
local ProjectileRuntime = require("love.game.projectile_runtime")
local PlayerCombat = require("love.game.player_combat")
local MessageController = require("love.game.message_controller")
local PlayerStatus = require("love.game.player_status")
local StatusInfliction = require("love.game.status_infliction")
local AudioSession = require("love.game.audio_session")
local RomStore = require("love.assets.rom_store")
local SaveStore = require("love.game.save_store")
local SaveController = require("love.game.save_controller")
local SaveResume = require("love.app.save_resume")
local SessionSnapshot = require("love.game.session_snapshot")
local NativeMenu = require("love.game.native_menu")
local QuickWheel = require("love.game.quick_wheel")
local TitleScreen = require("love.game.title_screen")
local ShopWindow = require("love.game.shop_window")
local GameplayTick = require("love.app.gameplay_tick")
local ModalLadder = require("love.app.modal_ladder")
local PresentationAssets = require("love.app.presentation_assets")
local RomSetup = require("love.app.rom_setup")
local RoomFlow = require("love.app.room_flow")
local SessionLifecycle = require("love.app.session_lifecycle")
local WorldMapInstall = require("love.app.world_map_install")
local FrameView = require("love.app.frame_view")
local GameFiles = require("love.app.game_files")
local CameraLean = require("love.app.camera_lean")
local Diorama = require("love.render.diorama")
local ColourScheme = require("love.render.colour_scheme")
local Glass = require("love.app.glass")
local OptionsMenu = require("love.app.options_menu")
local Settings = require("love.app.settings")
local FfaFont = require("love.render.ffa_font")
local StatusHud = require("love.render.status_hud")

local App = {}
App.__index = App
App.FIXED_STEP_SECONDS = 1 / 59.727500569606

function App.new(filesystem, arguments)
    local app = setmetatable({
        filesystem = filesystem or GameFiles.new(),
        rom_path = RomSetup.argument(arguments),
        player_poses = nil,
        room_art_runtime = nil,
        hud_font = nil, status_hud = nil,
        input = Input.new(),
        camera_lean = CameraLean.new(),
        attack = Attack.new(),
        attack_runtime = AttackRuntime.new(),
        npc_runtime = NpcRuntime.new(),
        projectile_runtime = ProjectileRuntime.new(),
        player_combat = nil,
        inventory = nil,
        progression = nil,
        level_up = nil,
        message_controller = MessageController.new(),
        shop_window = nil,
        last_level_up = nil,
        player_vitals = nil, player_mana = nil,
        player_stats = nil, will_charge = nil,
        player_effects = nil,
        last_player_effect = nil,
        player_status = PlayerStatus.new(0),
        status_infliction = StatusInfliction.new(),
        player_object = nil,
        player_hurt = nil,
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
        attack_animations = nil,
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
        chest_scripts = {}, touched_object_id = nil, -- wOpenChestScript1..3, wNPCDroppingChest
        room_story_session = nil,
        room_story_events = nil,
        room_story_visual_effects = nil,
        simulation = nil,
        title_screen = nil,
        control = nil,
        error_message = nil,
        rom_ready = false,
        settings = Settings.load(),
        options_menu = OptionsMenu.new(),
        colours = nil,
    }, App)
    app.glass = Glass.new(app)
    local rom_store = love and love.filesystem and RomStore.new() or RomStore.unavailable()
    app.rom_setup = RomSetup.new(function(selection)
        app:load(selection.bytes)
    end, rom_store)
    local save_store = love and love.filesystem and SaveStore.new() or SaveStore.unavailable()
    local function equipment_changed()
        return PlayerCombat.refresh_from_inventory(app.player_combat, app.inventory, app.player_stats.values)
    end
    app.player_menu, app.quick_wheel = NativeMenu.new(nil, equipment_changed), QuickWheel.new(equipment_changed)
    app.save_controller = SaveController.new(save_store,
        function() return SessionSnapshot.capture(app, SaveResume.capture(app)) end,
        function(snapshot) return SessionLifecycle.restore_save(app, snapshot) end)
    app.title_screen = TitleScreen.new(save_store, function(choice)
        return SessionLifecycle.start(app, choice)
    end)
    return app
end

-- The startup menu owns input until it decides; the frame it consumes carries the confirm edge, so
-- the session never sees the button that started it.
function App:advance_title_screen()
    if not self.title_screen:is_active() then return end
    local result = self.title_screen:handle(self.input:consume_frame().newly_pressed_buttons)
    if result.kind == "options" then self:toggle_options() end
end

-- Decodes the presentation assets and opens the startup menu. It installs no player owner and no
-- simulation: a session exists only after the title screen decides, so nothing here advances a tick.
function App:load(rom_bytes)
    self:release()
    self.rom_ready = false
    self.error_message = nil
    SessionLifecycle.clear(self)
    self.message_controller:reset()
    local rom = self.rom_setup:resolve(rom_bytes, self.rom_path)
    self.rom_bytes = rom
    self.rom_ready = rom ~= nil
    -- The playback owner exists for the whole session, ROM or not: the source owners call its
    -- request boundary unconditionally, so it must always answer.
    self.audio_session = AudioSession.new({ rom = rom, filesystem = self.filesystem, apart = true })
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
    self.colours = ColourScheme.load(self.filesystem)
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
    self.attack_animations = decoded.attack_animations
    self.item_tables = decoded.item_tables
    self.progression_tables = decoded.progression_tables
    if decoded.vendor_inventories then
        self.shop_window = assert(ShopWindow.new(decoded.vendor_inventories, decoded.item_tables,
            function(request_id) return self.audio_session:sound_effect(request_id) end))
    end
    if self.rom_ready then
        self.rom_setup.ready = true
        Diorama.open(rom, self.world_maps:in_order())
        self.rom_setup.status = ""
        SessionLifecycle.open_title(self) -- before the first update, so no gameplay tick comes before the player's choice
    end
end

-- The scheme every surface resolves through: the authored colour palettes or the Game Boy shades.
function App:colour_scheme()
    return self.settings:get("colour_mode") == "colour" and self.colours or ColourScheme.GAME_BOY
end

function App:keypressed(key)
    if not self.rom_ready then
        local setup_result = self.rom_setup:keypressed(key)
        if setup_result.handled ~= false then
            return
        end
    end
    if key == "escape" then
        self:toggle_options()
        return
    end
    self.input:keypressed(key)
end

-- Presses made before it opened or closed belong to neither side.
function App:toggle_options()
    self.options_menu:toggle()
    self.input:consume_frame()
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
    if self.options_menu:is_open() then
        self.audio_session:play_on(delta_seconds)
        self.options_menu:handle(self.input:consume_frame().newly_pressed_buttons, self.settings)
        self:publish_control()
        return
    end
    if not self.simulation then
        self:advance_title_screen()
        self.audio_session:play_on(delta_seconds)
        self:publish_control()
        return
    end
    if self:resting() then self.audio_session:play_on(delta_seconds) return end
    self.camera_lean:update(delta_seconds, self.settings:get("camera_lean"))
    if not self.title_screen:input_released(self.input:settle()) then
        self:publish_control(self.input:consume_frame()) -- a press made meanwhile is nobody's
        return
    end
    self.accumulator = self.accumulator + math.max(0, delta_seconds)
    local tick_limit, ticks = 8, 0
    while self.accumulator >= App.FIXED_STEP_SECONDS and ticks < tick_limit do
        local frame = self.input:consume_frame()
        -- Offstage there is no authored world to simulate; only a load to an authored map or a save load leaves.
        if not ModalLadder.advance(self, frame) and not self.room_session:offstage() then
            GameplayTick.run(self, frame)
        end
        if SessionLifecycle.reset(self) then break end
        RoomFlow.check_all_enemies_defeated(self)
        -- One sound tick per fixed step: the source runs soundEffectPlayStep once per frame, and
        -- the decoded voice renders a frame of PCM per advance.
        assert(self.audio_session:tick())
        self.random_state:next_byte() -- VBlankInterruptHandler 00:0074 draws once a frame, whatever goes on
        if self.tree_felling then self.tree_felling:tick() end
        self.accumulator = self.accumulator - App.FIXED_STEP_SECONDS
        ticks = ticks + 1
    end
    if ticks == tick_limit then self.accumulator = 0 end
    self:publish_control()
end

-- Whether there is no game going on that moves.
function App:resting() return not self.simulation or Diorama.waits() end

function App:draw() FrameView.draw(self) end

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
