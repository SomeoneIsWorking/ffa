-- The player walks from the New Game spawn into area (3,8) and its entry story starts (issue 0156).
-- The search and the walk both use the shipping movement owner over the App's own world and props;
-- the walk then runs the App's movement-then-activation order, so every crossing activates its area.
local Reach = require("love.game.navigation_reach")
local Activation = require("love.app.room_story_activation_selftest")

local Selftest = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8
local LATTICE_TICKS = Reach.LATTICE_TICKS
local TARGET = { x = 3, z = 8 }
-- Pilot rooms whose walkable cells must be exactly AoM's walkable ground (G001).
local PILOT_ROOMS = require("love.app.authored_reach_pilot_walkable")

local function room_of(position)
    return math.floor(position.x / ROOM_WIDTH), math.floor(position.z / ROOM_DEPTH)
end

function Selftest.search(app)
    return Reach.search(app.world, app.prop_collision, app.simulation.position)
end

local function path_to_target(seen)
    local best
    for node_key, node in pairs(seen) do
        local room_x, room_z = room_of(node.position)
        if room_x == TARGET.x and room_z == TARGET.z and (not best or node_key < best) then best = node_key end
    end
    if not best then return nil end
    local directions, cursor = {}, best
    while seen[cursor].from do
        table.insert(directions, 1, seen[cursor].direction)
        cursor = seen[cursor].from
    end
    return directions
end

local function check_pilot_walkability(seen)
    local reached = {}
    for _, node in pairs(seen) do
        reached[string.format("%d,%d", math.floor(node.position.x), math.floor(node.position.z))] = true
    end
    for _, room in ipairs(PILOT_ROOMS) do
        for cell_z = 0, ROOM_DEPTH - 1 do
            for cell_x = 0, ROOM_WIDTH - 1 do
                local open = room.rows[cell_z + 1]:sub(cell_x + 1, cell_x + 1) == "#"
                local walked = reached[string.format("%d,%d", room.x * ROOM_WIDTH + cell_x,
                    room.z * ROOM_DEPTH + cell_z)] == true
                assert(open == walked, string.format("room (%d,%d) cell (%d,%d) is %s in AoM but %s",
                    room.x, room.z, cell_x, cell_z, open and "walkable" or "blocked",
                    walked and "walkable" or "unreachable"))
            end
        end
    end
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local seen = Selftest.search(app)
    local directions = assert(path_to_target(seen), "no authored path from the spawn reaches area (3,8)")
    check_pilot_walkability(seen)
    local rooms = {}
    for _, direction in ipairs(directions) do
        for _ = 1, LATTICE_TICKS do
            assert(app.simulation:tick({ [direction] = true }), "the searched path refused a step")
            local activated = app:activate_room(false)
            assert(activated.ok, activated.error)
            assert(not (app.room_story_session and app.room_session:is_departing()),
                "the walk crossed an area whose exit story needs ticking")
        end
        local room_x, room_z = room_of(app.simulation.position)
        local label = string.format("(%d,%d)", room_x, room_z)
        if rooms[#rooms] ~= label then rooms[#rooms + 1] = label end
    end
    local active = app.room_session.active_room
    assert(active and active.x == TARGET.x and active.z == TARGET.z, "the walk did not activate area (3,8)")
    assert(app.room_story_session and app.room_story_session:is_active(),
        "area (3,8) activated without starting its entry story")
    print(string.format("authored reach: %d half-cell steps walk the spawn to (3,8) through %s and start "
        .. "its entry story; (3,7) and (3,8) walk exactly AoM's walkable ground", #directions,
        table.concat(rooms, " ")))
    return true
end

return Selftest
