-- The host's room-script operations against a live App: the player's facing, place, speed, poses, jump
-- and scroll. Every host operation has a handler.
local Activation = require("love.app.room_story_activation_selftest")
local Opcodes = require("love.assets.room_story_opcodes")
local StoryOperations = require("love.app.story_operations")
local VisualEffects = require("love.game.room_story_visual_effects")

local Selftest = {}

local function assert_handlers()
    for name in pairs(Opcodes.host_names) do
        assert(StoryOperations.performs(name), name .. " has no handler")
    end
end

local function finish(operations, limit)
    for tick = 1, limit do
        local result = operations:tick()
        assert(result.ok, result.error)
        if result.complete then return tick end
    end
    error("the operation did not finish in " .. limit .. " ticks")
end

local function run(operations, op, fields)
    local command = fields or {}
    command.op = op
    local result = operations:execute(command)
    assert(result.ok, op .. ": " .. tostring(result.error))
    return result
end

local function assert_player(app, operations)
    local simulation = app.simulation
    for facing, compass in pairs({ right = "east", left = "west", up = "north", down = "south" }) do
        run(operations, "player_face_" .. facing)
        assert(simulation.facing == compass)
    end
    simulation:snap_to_grid()
    run(operations, "player_face_right")
    local x = simulation.position.x
    assert(run(operations, "player_step_backward").complete == false)
    local slow = finish(operations, 32)
    assert(simulation.position.x == x - 0.5 and simulation.facing == "east" and slow == 8,
        "a backward step goes back eight pixels and keeps the facing")
    run(operations, "set_fast_movement")
    run(operations, "player_step_backward")
    assert(finish(operations, 32) == 4 and simulation.position.x == x - 1, "$88 doubles the step's speed")
    run(operations, "clear_fast_movement")

    local room, source = app.world:room_position(simulation.position), app.world:source_pixel_position(simulation.position)
    local tile_x, tile_y = (source.x - 8) / 8, (source.y - 16) / 8
    run(operations, "player_set_position", { x = 20, y = 16 })
    assert(simulation.out_of_view, "a tile past the screen's edge hides the player")
    run(operations, "player_set_position", { x = tile_x, y = tile_y })
    local back = app.world:source_pixel_position(simulation.position)
    assert(not simulation.out_of_view and back.x == source.x and back.y == source.y
        and app.world:room_position(simulation.position).x == room.x, "tile * 8 + 8 and tile * 8 + 16")

    run(operations, "player_laydown_sprite")
    assert(simulation.script_pose == "down")
    run(operations, "player_normal_sprite")
    assert(simulation.script_pose == nil and simulation.speed == 1)
    run(operations, "player_on_chocoboat")
    assert(simulation.form == "chocoboat" and simulation.speed == 2)
    run(operations, "player_normal_sprite")
    assert(simulation.form == "normal" and simulation.speed == 1)

    run(operations, "player_jump", { operand = 104 })
    local top, ticks = 0, 0
    repeat
        local result = operations:tick()
        assert(result.ok, result.error)
        top, ticks = math.max(top, simulation.jump_height or 0), ticks + 1
    until result.complete or ticks > 400
    assert(ticks > 8 and ticks <= 400 and simulation.jump_height == nil,
        "a jump holds the script for its phases and ends on the ground")
    assert(top == 32, "a jump rises by its secondary profile: " .. top)
end

local function assert_session_state(app, operations, effects)
    assert(app.progression:add_experience(50).ok)
    run(operations, "take_xp", { operand = 20 })
    assert(app.progression.experience == 30)
    run(operations, "take_xp", { operand = 9999 })
    assert(app.progression.experience == 0, "$D3 stops at zero")
    run(operations, "check_can_open_map")
    assert(app.progression:get_script_flag(StoryOperations.CAN_OPEN_MAP_FLAG).set, "map $00 has an overview")
    run(operations, "text_speed_lock")
    assert(app.message_controller.speed_locked)
    run(operations, "text_speed_unlock")
    run(operations, "dark_effect")
    assert(require("love.render.player").dark_active(app.simulation))
    run(operations, "clear_dark_effect")
    assert(not require("love.render.player").dark_active(app.simulation))
    run(operations, "fade_to_white")
    assert(finish(operations, 80) == VisualEffects.FADE_CALLS - 1 and effects.white_alpha == 1)
    assert(effects:start_fade_to_normal().ok)
    for _ = 2, VisualEffects.FADE_CALLS do assert(effects:tick().ok) end
    assert(effects.white_alpha == 0 and effects.fade_alpha == 0, "the way back from white ends at the normal palette")
    run(operations, "chest_script_2", { script_index = 0x0451 })
    assert(app.chest_scripts[2] == 0x0451)
end

local function assert_scroll(app, operations)
    local from = app.room_session.active_room
    run(operations, "scroll_up")
    assert(finish(operations, 64) == 32, "a scroll up takes the room's 128 pixels at four a tick")
    local room = app.room_session.active_room
    assert(room.x == from.x and room.z == from.z - 1 and app.simulation.facing == "north")
    run(operations, "set_next_room", { x = from.x, y = from.z })
    run(operations, "scroll_right")
    assert(finish(operations, 64) == 40 and app.room_session.active_room.x == from.x and app.next_room == nil,
        "$EF names the room the next scroll reaches")
end

-- The desert cave's corridor: its exit script leads east back to itself, and lets the player out by the north.
local function assert_endless_corridor(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    local RoomLoad = require("love.app.room_load")
    local function leave(button, tile_x, tile_y)
        assert(RoomLoad.place(app, { map = 0x08, room_x = 0, room_y = 3, tile_x = tile_x, tile_y = tile_y }).ok)
        Activation.finish_story(app)
        app.input:keypressed(button)
        for _ = 1, 400 do
            local last = app.simulation.position.x
            app:update(1 / 60)
            local at, room = app.simulation.position, app.room_session.location.room
            if room.z ~= 3 or room.x ~= 0 or math.abs(at.x - last) > 5 then
                app.input:keyreleased(button)
                return room
            end
        end
        error(string.format("nobody leaves the corridor by the %s, from %.2f %.2f", button, app.simulation.position.x, app.simulation.position.z))
    end
    local room = leave("up", 10, 4)
    assert(room.x == 0 and room.z == 2, "the corridor's north leads back to it")
    room = leave("right", 16, 8)
    assert(room.x == 0 and room.z == 3, "the corridor ends in the east")
end

function Selftest.run(filesystem, rom)
    assert_endless_corridor(filesystem, rom)
    assert_handlers()
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    local effects, rebound = VisualEffects.new(), 0
    local operations = StoryOperations.new(app, effects, function()
        rebound = rebound + 1
        return { ok = true }
    end)
    assert_player(app, operations)
    assert_session_state(app, operations, effects)
    assert_scroll(app, operations)
    assert(rebound == 2, "a scroll rebinds the script's owners to the room it reaches")
    print("story operations: every host operation has a handler; the player, palettes, chests and scrolls run")
    return true
end

return Selftest
