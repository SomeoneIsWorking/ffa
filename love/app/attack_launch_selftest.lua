-- The sword launches from the player object's source Y/X, through App:update, at authored positions
-- whose x is not a whole unit: one pixel east of the New Game spawn on map $00, and Topple's arrival
-- 0E(0,1) x = 7.5 after the walk-in touch route (issue 0158).
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local RoomTouch = require("love.app.room_touch_selftest")

local Selftest = {}

-- attackObjectFunctionNormal $5538-$556a: record 0 moves the slot to the player's Y/X plus its offsets.
local function assert_swing(app, label)
    local position = app.simulation.position
    assert(position.x ~= math.floor(position.x), label .. ": the player must stand at a fractional authored x")
    local source = assert(app.world:source_pixel_position(position), label .. ": the player has no source pixels")
    app.input:keypressed("z")
    app:update(App.FIXED_STEP_SECONDS)
    app.input:keyreleased("z")
    local runtime = app.attack_runtime
    local slot = runtime:active_slot()
    assert(runtime.last_error == nil and slot and slot.active,
        label .. ": the sword must launch: " .. tostring(runtime.last_error))
    assert(slot.player_source.x == source.x and slot.player_source.y == source.y,
        label .. ": the slot must be anchored on the player object's source Y/X")
    local record, sample = slot.records[1], slot:sample()
    assert(sample.program_step == 1 and sample.x == (source.x + record.source_x_offset) % 256
        and sample.y == (source.y + record.source_y_offset) % 256,
        string.format("%s: record 0 must place the slot at (%d,%d), not (%d,%d)", label,
            (source.x + record.source_x_offset) % 256, (source.y + record.source_y_offset) % 256, sample.x, sample.y))
    for _ = 1, 120 do app:update(App.FIXED_STEP_SECONDS) end
    assert(not runtime:is_active() and runtime.last_error == nil, label .. ": the swing must finish cleanly")
    return source, sample
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    app.input:keypressed("right")
    app:update(App.FIXED_STEP_SECONDS)
    app.input:keyreleased("right")
    local spawn_source, spawn_slot = assert_swing(app, "map $00 spawn + 1px")

    local topple = RoomTouch.walk_into_topple(filesystem, rom)
    local topple_source, topple_slot = assert_swing(topple, "Topple arrival")
    print(string.format("attack launch: map $00 player (%d,%d) puts record 0 at (%d,%d); Topple 0E(0,1) player "
        .. "(%d,%d) at x = 7.5 puts it at (%d,%d)", spawn_source.x, spawn_source.y, spawn_slot.x, spawn_slot.y,
        topple_source.x, topple_source.y, topple_slot.x, topple_slot.y))
    return true
end

return Selftest
