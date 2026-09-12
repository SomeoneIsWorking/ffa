local App = require("love.app")
local Attack = require("love.game.attack")
local PlayerEffects = require("love.game.player_effects")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local PlayerVitals = require("love.game.player_vitals")
local WillCharge = require("love.game.will_charge")

local AppSelftest = {}

function AppSelftest.run(filesystem, sword_frame)
    local app = App.new(filesystem)
    app:load()
    assert(app.simulation ~= nil and app.world ~= nil)
    local message = string.char(0x10, 0xBA, 0x12, 0x1A, 0x14, 0x11)
    assert(app:begin_message(message, "HERO", "HEROINE").started)
    assert(app:advance_message())
    app.message_controller:reset()
    local no_asset_app = App.new(filesystem)
    no_asset_app:load()
    no_asset_app.input:keypressed("z")
    no_asset_app:update(1 / 59.727500569606)
    assert(no_asset_app.attack.state == Attack.NORMAL and not no_asset_app.attack_runtime:is_active()
        and no_asset_app.simulation.tick_count == 0)
    app.attack_frame, app.attack_programs, app.rom_ready = sword_frame, sword_frame.programs, true
    app.player_vitals = assert(PlayerVitals.new(19, 19))
    app.player_mana = assert(PlayerMana.new(6, 6))
    app.player_stats = assert(PlayerStats.new())
    app.will_charge = WillCharge.new(1, 0)
    app.player_combat = { will_charge = 1 }
    app.random_state = { next_byte = function() return 0 end }
    app.attack_runtime:configure(app.player_combat, app.random_state,
        function() return { x = 64, y = 64 } end,
        function() return { ok = true, allowed = true } end)
    app.player_effects = PlayerEffects.new(nil, nil, nil, app.player_vitals, app.player_mana,
        app.player_status, app.random_state, app.will_charge, app.player_stats)
    app.input:keypressed("z")
    app:update(1 / 59.727500569606)
    assert(app.simulation.tick_count == 1 and app.attack.state == Attack.ATTACK
        and app.attack_runtime:is_active())
    local blocked_app = App.new(filesystem)
    blocked_app:load()
    blocked_app.rom_ready = true
    local initial_x = blocked_app.simulation.position.x
    blocked_app.chest_session = { tick = function() return { ok = true, blocks_gameplay = true } end,
        try_touch = function() error("blocked chest script must not enter gameplay") end }
    blocked_app.input:keypressed("right")
    blocked_app:update(App.FIXED_STEP_SECONDS)
    assert(blocked_app.simulation.position.x == initial_x
        and blocked_app.simulation.tick_count == 0)
    return true
end

return AppSelftest
