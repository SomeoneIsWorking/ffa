-- The player walks from the New Game spawn into area (3,8) and its entry story starts (issue 0156).
-- The search and the walk both use the shipping movement owner over the App's own world and props;
-- the walk then runs the App's movement-then-activation order, so every crossing activates its area.
local Simulation = require("love.game.simulation")
local Collision = require("love.game.map00_tile_collision")
local Activation = require("love.app.room_story_activation_selftest")

local Selftest = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8
local LATTICE_TICKS = 8 -- half a cell of 1/16 steps
local DIRECTIONS = { "right", "left", "down", "up" }
local TARGET = { x = 3, z = 8 }
-- Pilot rooms whose walkable cells must be exactly FFA's open land.
local PILOT_ROOMS = { { x = 3, z = 7 }, { x = 3, z = 8 } }

local function key(position)
    return string.format("%.4f,%.4f", position.x, position.z)
end

local function room_of(position)
    return math.floor(position.x / ROOM_WIDTH), math.floor(position.z / ROOM_DEPTH)
end

local function step(app, position, direction)
    local probe = Simulation.new(position, app.world, app.prop_collision)
    for _ = 1, LATTICE_TICKS do
        if not probe:tick({ [direction] = true }) then return nil end
    end
    return probe.position
end

function Selftest.search(app)
    local start = app.simulation.position
    local seen = { [key(start)] = { position = start } }
    local queue, head = { start }, 1
    while head <= #queue do
        local position = queue[head]
        head = head + 1
        for _, direction in ipairs(DIRECTIONS) do
            local reached = step(app, position, direction)
            if reached and not seen[key(reached)] then
                seen[key(reached)] = { position = reached, from = key(position), direction = direction }
                queue[#queue + 1] = reached
            end
        end
    end
    return seen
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

local function cell_is_open(collision, cell_x, cell_z)
    for d = cell_z * 2, cell_z * 2 + 1 do
        for e = cell_x * 2, cell_x * 2 + 1 do
            if not collision:_land(collision:attribute_at(d, e), 0, d, e) then return false end
        end
    end
    return true
end

local function check_pilot_walkability(app, seen)
    local reached = {}
    for _, node in pairs(seen) do
        reached[string.format("%d,%d", math.floor(node.position.x), math.floor(node.position.z))] = true
    end
    for _, room in ipairs(PILOT_ROOMS) do
        local collision = Collision.new(app.room_session.collision_data, room.x, room.z)
        assert(not collision.error, collision.error)
        for cell_z = 0, ROOM_DEPTH - 1 do
            for cell_x = 0, ROOM_WIDTH - 1 do
                local open = cell_is_open(collision, cell_x, cell_z)
                local walked = reached[string.format("%d,%d", room.x * ROOM_WIDTH + cell_x,
                    room.z * ROOM_DEPTH + cell_z)] == true
                assert(open == walked, string.format("room (%d,%d) cell (%d,%d) is %s in FFA but %s",
                    room.x, room.z, cell_x, cell_z, open and "open" or "blocked",
                    walked and "walkable" or "unreachable"))
            end
        end
    end
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local seen = Selftest.search(app)
    local directions = assert(path_to_target(seen), "no authored path from the spawn reaches area (3,8)")
    check_pilot_walkability(app, seen)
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
        .. "its entry story; (3,7) and (3,8) walk exactly FFA's open land", #directions,
        table.concat(rooms, " ")))
    return true
end

return Selftest
