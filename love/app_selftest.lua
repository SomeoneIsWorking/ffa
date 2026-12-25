local App = require("love.app")
local Attack = require("love.game.attack")
local ModalLadder = require("love.app.modal_ladder")
local PlayerStatusFlow = require("love.app.player_status_flow")

local AppSelftest = {}
AppSelftest.ROM_PATH = "third_party/FFA-Disassembly/rom.gb"

-- A session begins at the title screen from the canonical new-game projection, and that projection
-- is decoded from the ROM. The authored terrain stays this module's fixture; only the ROM is real,
-- because no session exists without one.
local function read_rom()
    if love and love.filesystem then
        return assert(love.filesystem.read(AppSelftest.ROM_PATH))
    end
    local file = assert(io.open(AppSelftest.ROM_PATH, "rb"))
    local bytes = file:read("*a")
    file:close()
    return bytes
end

-- bank02 titleScreenOptions lists New Game first, so one Z press on the title is the whole decision.
local function decide_new_game(app)
    app.input:keypressed("z")
    app:advance_title_screen()
    app.input:keyreleased("z")
    app:update(App.FIXED_STEP_SECONDS)
    return app
end

function AppSelftest.run(filesystem, sword_frame)
    local rom = read_rom()
    local app = App.new(filesystem)
    app:load(rom)
    assert(app.world ~= nil and app.simulation == nil,
        "a loaded ROM must reach the title screen, not a running session")
    -- startTitleScreenMusicScript 02:7b9c asks for song 1; it plays there and behind the options, before any session.
    local heard = app.audio_session.rendered_frames
    for _ = 1, 10 do app:update(App.FIXED_STEP_SECONDS) end
    app:toggle_options()
    for _ = 1, 10 do app:update(App.FIXED_STEP_SECONDS) end
    app:toggle_options()
    assert(app.audio_session.song == 1 and app.audio_session.sound:is_playing_music()
        and app.audio_session.rendered_frames >= heard + 19, "the title screen must play its song")
    decide_new_game(app)
    assert(app.simulation ~= nil and app.simulation.tick_count == 1 and not app.error_message,
        "the New Game decision must install the canonical session and start ticking")
    -- The simulation's status handle must be the authoritative owner, by identity: it is what
    -- `PlayerRender.pose_index` and the Dark palette read, and a nil handle silently pins every
    -- pose to the base one. Assert the identity rather than the flag value, because a copy would
    -- read correctly here and go stale on the first infliction.
    assert(app.simulation.status == app.player_status,
        "the session must carry the authoritative status owner the render path reads")
    -- The Moogle bit is the one status flag that selects a different pose, and the base pose is
    -- facing-dependent rather than index 0, so this compares against the same session's own clear
    -- pose instead of a constant. Dark deliberately does not move the pose; it changes the palette
    -- (love/render/status_palette_render_selftest.lua owns that claim).
    local pose_with = require("love.render.player").pose_index
    local clear_pose = pose_with(app.simulation)
    assert(type(clear_pose) == "number", "a clear status must still select the base pose")
    assert(app.player_status:inflict(require("love.game.player_status").MOOGLE).ok,
        "the Moogle status must be inflicting for this check to mean anything")
    assert(pose_with(app.simulation) ~= clear_pose,
        "an active Moogle status must select a different pose, not merely mark the code path present")
    -- The shield-contact pass is wired from here (issue 0124). The record and the pass are the same
    -- table, so this is the wiring and not two parallel copies; the facing rule itself is asserted
    -- through its owner rather than through app:update, because the gameplay branch that runs the pass
    -- is gated on no active story and a fresh session opens with one.
    local CollisionDirection = require("love.game.collision_direction")
    local ShieldContact = require("love.game.player_shield_contact_session")
    assert(app.player_object ~= nil and app.shield_contact ~= nil,
        "the session must own the player's body record and the composed shield-contact pass")
    assert(app.shield_contact.player == app.player_object,
        "the pass must hold the session's own body record, not a copy of it")
    assert(app.player_object.object_id == 4 and app.player_object.collision_flags == 0xC9,
        "the player body object is object 4 with collision class $c9")
    local function nibble_of(facing)
        return CollisionDirection[facing:upper()]
    end
    for _, facing in ipairs({ "east", "west", "north", "south" }) do
        local faced = ShieldContact.face(app.player_object, facing)
        assert(faced.ok and app.player_object.direction % 16 == nibble_of(facing),
            "facing " .. facing .. " must give the direction byte's low nibble, got "
            .. tostring(app.player_object.direction % 16))
    end
    -- The pushed bit survives a facing change: $46c5-$46ce ORs $40 on, and rewriting the nibble must not
    -- clear it, or the player would stop reading as pushed the moment they turned.
    app.player_object.direction = app.player_object.direction - app.player_object.direction % 0x10
        + ShieldContact.PUSHED_BIT + CollisionDirection.NORTH
    assert(ShieldContact.face(app.player_object, "east").ok)
    assert(math.floor(app.player_object.direction / 0x40) % 2 == 1,
        "the $40 pushed bit must survive a facing change")
    assert(app.player_object.direction % 16 == CollisionDirection.EAST,
        "the facing nibble must still follow the record after the pushed bit is set")
    app.player_object.direction = app.player_object.direction - ShieldContact.PUSHED_BIT
    local message = string.char(0x10, 0xBA, 0x12, 0x1A, 0x14, 0x11)
    local message_source = assert(app.world:source_pixel_position(app.simulation.position))
    assert(app.message_controller:begin(message, message_source.y, "HERO", "HEROINE").started)
    assert(ModalLadder.advance_message(app))
    app.message_controller:reset()
    -- Without a ROM there is no title screen to decide on and therefore no session at all, however
    -- much input arrives.
    local no_asset_app = App.new(filesystem)
    no_asset_app:load()
    no_asset_app.input:keypressed("z")
    no_asset_app:update(1 / 59.727500569606)
    assert(no_asset_app.attack.state == Attack.NORMAL and not no_asset_app.attack_runtime:is_active()
        and no_asset_app.simulation == nil and not no_asset_app.title_screen:is_active())
    -- The playback owner exists for the whole session and is ticked by the fixed step even with no
    -- ROM bytes to decode a request against; it reports that rather than failing the update.
    assert(no_asset_app.audio_session ~= nil
        and no_asset_app.audio_session:state().sound_source == "no_sound_source"
        and no_asset_app.audio_session:state().device ~= "open")
    -- The attack dispatch runs against the session the title screen installed, not against owners
    -- rebuilt here; only the sword frame is this module's fixture, whose
    -- first control byte asks for the spin.
    app.attack_animations = { weapon_types = { [app.player_combat.weapon_id] = 1 }, frames = { [1] = sword_frame } }
    app.random_state = { next_byte = function() return 0 end }
    app.attack_runtime:configure(app.player_combat, app.random_state,
        function() return { x = 64, y = 64 } end,
        function() return { ok = true, allowed = true } end)
    app.input:keypressed("z")
    app:update(1 / 59.727500569606)
    -- gameStateNormal 01:4A29: a moogle's A and B do nothing.
    assert(app.simulation.tick_count == 2 and app.attack.state == Attack.NORMAL)
    app.input:keyreleased("z")
    assert(app.player_status:clear(require("love.game.player_status").MOOGLE).ok)
    app.input:keypressed("z")
    app:update(1 / 59.727500569606)
    assert(app.simulation.tick_count == 3 and app.attack.state == Attack.SPINNING
        and app.attack_runtime:is_active())
    -- The status window's recorded sound request reaches the playback owner instead of being read
    -- for its started flag and dropped.
    local sound_requests = app.audio_session.sound_effect_requests
    app.random_state = { next_byte = function() return 0xFF end }
    local inflicted = PlayerStatusFlow.queue_after_hit(app, { damage = 5, status_effect = 0x1F })
    app.random_state = { next_byte = function() return 0 end }
    assert(inflicted and app.audio_session.sound_effect_requests == sound_requests + 1,
        "the status window's sound request never reached the playback owner")
    -- And the window's closing music request reaches it the same way. The window advances one
    -- label per FRESH button press -- bank02's scan waits for a rising edge, not a held button --
    -- so the loop releases the attack key and presses it again for each label it is waiting on.
    app.input:keyreleased("z")
    local music_requests = app.audio_session.music_requests
    local completed = false
    for _ = 1, 64 do
        local waiting = app.status_infliction.phase == "waiting"
        if waiting then app.input:keypressed("z") end
        PlayerStatusFlow.advance_window(app, app.input.held_buttons)
        app.input:consume_frame()
        if waiting then app.input:keyreleased("z") end
        if not app.status_infliction:is_active() then completed = true break end
    end
    assert(completed and app.audio_session.music_requests == music_requests + 1,
        "the status window's music request never reached the playback owner")
    local blocked_app = App.new(filesystem)
    blocked_app:load(rom)
    decide_new_game(blocked_app)
    local initial_x, ticks_before = blocked_app.simulation.position.x,
        blocked_app.simulation.tick_count
    blocked_app.chest_session = { is_active = function() return true end,
        tick = function() return { ok = true, blocks_gameplay = true } end,
        try_touch = function() error("blocked chest script must not enter gameplay") end }
    blocked_app.input:keypressed("right")
    blocked_app:update(App.FIXED_STEP_SECONDS)
    assert(blocked_app.simulation.position.x == initial_x
        and blocked_app.simulation.tick_count == ticks_before)
    return true
end

return AppSelftest
