-- Script room loads ($F3/$F4) through the shipping App (issue 0156): (3,8)'s poison-gas story loads
-- map $0F, which has no authored world, and then map $00 room (2,8), where play resumes.
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local Offstage = require("love.render.offstage")
local Program = require("love.assets.room_story_program")
local RoomLoad = require("love.app.room_load")
local Scripts = require("love.assets.map00_room_scripts")
local Snapshot = require("love.game.session_snapshot")

local Selftest = {}

-- PLAYER_POISON is status bit 0, the mask script_03d6's sPLAYER_GIVE_STATUS 1 hands over.
local PLAYER_POISON = 0x01

local function tick(app, frame)
    if frame % 30 == 0 then app.input:keypressed("z") elseif frame % 30 == 5 then app.input:keyreleased("z") end
    app:update(App.FIXED_STEP_SECONDS)
end

local function in_room(app, x, z)
    local room = app.world:room_position(app.simulation.position)
    return room.x == x and room.z == z
end

local function poison_gas(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    app.simulation.position = assert(Activation.floor_in(app.world, 3, 8))
    local activated = app:activate_room(true)
    assert(activated.ok, activated.error)
    assert(app.room_story_session and app.room_story_session:is_active(), "(3,8) must start script_03d6")
    local seen, frames = nil, 0
    for frame = 1, 4000 do
        local offstage = app.room_session:offstage()
        if offstage and not seen then
            local head = app.room_session.history:snapshot()
            seen = { map = offstage.map, x = offstage.room.x, z = offstage.room.z, head_map = head[1],
                head_room = head[2], label = Offstage.label(offstage), save = Snapshot.capture(app),
                position = { x = app.simulation.position.x, z = app.simulation.position.z } }
        end
        if not app.room_story_session:is_active() then break end
        tick(app, frame)
        frames = frame
    end
    assert(not app.room_story_session:is_active(), "the poison-gas story must run to its end: "
        .. tostring(app.room_story_session.runner.error))
    assert(seen and seen.map == 0x0F and seen.x == 5 and seen.z == 5 and seen.head_map == 0x0F
        and seen.head_room == 0x55, "$F3 to map $0F room (5,5) must go offstage and enter the cleared history")
    assert(seen.label == "Offstage: map $0F room (5,5) has no authored world")
    assert(not seen.save.ok and seen.save.error == "cannot save offstage")
    -- Back on map $00: room (2,8) at showPlayerAtTile's (11*8+8, 6*8+16), the room's own quest area.
    assert(app.room_session:offstage() == nil and app.room_session.location.map == 0x00)
    local active = app.room_session.active_room
    assert(active.x == 2 and active.z == 8 and in_room(app, 2, 8), "$F3 to 00(2,8) must move the player there")
    local source = app.world:source_pixel_position(app.simulation.position)
    assert(source.x == 96 and source.y == 64, string.format("player at source (%d,%d), not (96,64)",
        source.x, source.y))
    local head = app.room_session.history:snapshot()
    assert(head[1] == 0x00 and head[2] == 0x28 and head[3] == 0x0F and head[4] == 0x55)
    local record = app.room_session:record({ x = 2, z = 8 })
    assert(app.room_session.current.all_enemies_defeated_story == record.all_enemies_defeated_story
        and app.room_session.current.entry_story == nil and #app.actors == 0,
        "the load installs (2,8)'s area without running its entry script ($EC does that)")
    assert(app.player_status:has(PLAYER_POISON), "the story ends by poisoning the player")
    assert(app.room_story_visual_effects.fade_alpha == 0, "$BC must restore the normal palette")
    -- Play resumes on map $00 and the loaded area is left like any other.
    for frame = 1, 10 do tick(app, frame + 1) end
    assert(Snapshot.capture(app).ok, "a save is possible again on map $00")
    app.simulation.position = assert(Activation.floor_in(app.world, 2, 7))
    for frame = 1, 120 do
        if app.room_session.active_room.z == 7 then break end
        tick(app, frame)
    end
    assert(app.room_session.active_room.x == 2 and app.room_session.active_room.z == 7,
        "walking out of the loaded area activates its neighbour")
    return frames
end

-- A load to a map with no world, made through the same final setup the runner reaches, blocks play,
-- and a later load to map $00 restores it. The return targets the spawn's own 8px tile.
local function press_right(app)
    app.input:keypressed("right")
    for _ = 1, 30 do app:update(App.FIXED_STEP_SECONDS) end
    app.input:keyreleased("right")
    app:update(App.FIXED_STEP_SECONDS)
end

local function offstage_round_trip(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    local room = app.world:room_position(app.simulation.position)
    local spawn = app.world:source_pixel_position(app.simulation.position)
    local tile_x, tile_y = math.floor((spawn.x - 8) / 8), math.floor((spawn.y - 16) / 8)
    local before = { x = app.simulation.position.x, z = app.simulation.position.z, facing = app.simulation.facing }
    assert(before.facing ~= "east")
    local away = RoomLoad.place(app, { map = 0x0E, room_x = 1, room_y = 7, tile_x = 11, tile_y = 12 })
    assert(away.ok and away.offstage and app.room_session.active_room == nil)
    press_right(app)
    assert(app.simulation.position.x == before.x and app.simulation.position.z == before.z
        and app.simulation.facing == before.facing, "offstage no gameplay tick runs")
    local back = RoomLoad.place(app, { map = 0x00, room_x = room.x, room_y = room.z, tile_x = tile_x, tile_y = tile_y })
    assert(back.ok and not back.offstage and app.room_session:offstage() == nil)
    local placed = app.world:source_pixel_position(app.simulation.position)
    local expected = RoomLoad.player_source(tile_x, tile_y)
    assert(in_room(app, room.x, room.z) and placed.x == expected.x and placed.y == expected.y)
    press_right(app)
    assert(app.simulation.facing == "east", "gameplay ticks again after the return to map $00")
end

-- Every map-$00 story program set (entry, exit and all-enemies-defeated) now decodes through its
-- room loads: no program stops at $F3 or $F4.
local function corpus(rom)
    local scripts = assert(Scripts.decode(rom))
    local seen, loads, stops, stopped_at_load = {}, 0, 0, 0
    local function count(programs)
        for key, program in pairs(programs or {}) do
            if not seen[key] then
                seen[key] = true
                for _, instruction in ipairs(program.instructions) do
                    if instruction.op == "load_room" or instruction.op == "load_room_instant" then loads = loads + 1 end
                end
                if program.unsupported then
                    stops = stops + 1
                    local opcode = program.unsupported.opcode
                    if opcode == 0xF3 or opcode == 0xF4 then stopped_at_load = stopped_at_load + 1 end
                end
            end
        end
    end
    for _, record in ipairs(scripts.rooms) do
        count(record.story_programs)
        count(record.exit_story.programs)
        count(record.all_enemies_defeated_story.programs)
    end
    assert(Program.handler_for(0xF3) == 0x11CE and Program.handler_for(0xF4) == 0x11B7)
    assert(stopped_at_load == 0 and loads > 0, string.format(
        "map-$00 stories: %d programs still stop at $F3/$F4", stopped_at_load))
    return loads, stops
end

function Selftest.run(filesystem, rom)
    local loads, stops = corpus(rom)
    local frames = poison_gas(filesystem, rom)
    offstage_round_trip(filesystem, rom)
    print(string.format("room loads: map-$00 stories run past %d room loads and none stops at $F3/$F4 "
        .. "(%d programs stop at other opcodes); (3,8)'s poison gas goes offstage at 0F(5,5), returns to "
        .. "00(2,8) at source (96,64) and poisons in %d frames; an offstage round trip blocks and restores play",
        loads, stops, frames))
    return true
end

return Selftest
