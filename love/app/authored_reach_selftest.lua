-- The player walks from the New Game spawn into story area (8,7) and, with the flag its setup
-- prefix gates on set, its entry story starts; areas
-- (3,8) and (7,3) walk within their own AoM regions and are not reachable from the spawn (issue 0161:
-- AoM's start region reaches them only through other maps or warps).
-- The searches and the walk use the shipping movement owner over the App's own world and props; the
-- walk runs the App's movement-then-activation order, so every crossing activates its area.
local Reach = require("love.game.navigation_reach")
local Activation = require("love.app.room_story_activation_selftest")

local Selftest = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8
local LATTICE_TICKS = Reach.LATTICE_TICKS
local TARGET = { x = 8, z = 7 }
local EXIT_STORY_TICKS = 60
-- script_0485's prefix reaches its sCALL script_0475 at 0e:5b4f only with wScriptFlags0C.0 set.
local TARGET_STORY_FLAG, TARGET_STORY_ENTRY = 0x60, 0x39B4F
-- AoM's room route from the spawn to the target.
local AOM_ROUTE = { { x = 7, z = 5 }, { x = 8, z = 5 }, { x = 8, z = 6 }, TARGET }
-- Story areas in AoM components the spawn's does not touch: water strips cut (3,8)'s off, `$02`
-- cliff caps the (7,3) mountain's.
local SEPARATE = { { x = 3, z = 8 }, { x = 7, z = 3 } }
-- Rooms that walk exactly AoM's walkable ground (G001), from the spawn or a separate area.
local MASKED_ROOMS = require("love.app.authored_reach_pilot_walkable")
local RoomFlow = require("love.app.room_flow")

local function room_of(position)
    return math.floor(position.x / ROOM_WIDTH), math.floor(position.z / ROOM_DEPTH)
end

local function label(room)
    return string.format("(%d,%d)", room.x, room.z)
end

function Selftest.search(app)
    return Reach.search(app.world, app.prop_collision, app.simulation.position)
end

local function mask_of(room)
    for _, masked in ipairs(MASKED_ROOMS) do
        if masked.x == room.x and masked.z == room.z then return masked end
    end
    error("no AoM walkability mask for " .. label(room))
end

-- A point of the room's first AoM-walkable cell (a hand-designed room's first walked cell) on the spawn's half-cell lattice, so a region the
-- spawn's search can enter shares its positions.
local function region_start(app, room)
    local spawn = app.simulation.position
    if app.world:stage_at({ x = room.x * ROOM_WIDTH, z = room.z * ROOM_DEPTH }) then
        for cell = 0, ROOM_WIDTH * ROOM_DEPTH - 1 do
            local x, z = room.x * ROOM_WIDTH + cell % ROOM_WIDTH, room.z * ROOM_DEPTH + math.floor(cell / ROOM_WIDTH)
            local position = { x = x + spawn.x % 1, z = z + spawn.z % 1 }
            position.y = app.world:ground_at(position)
            if position.y then return position end
        end
    end
    local mask = mask_of(room)
    for cell_z = 0, ROOM_DEPTH - 1 do
        local cell_x = mask.rows[cell_z + 1]:find("#", 1, true)
        if cell_x then
            local position = { x = room.x * ROOM_WIDTH + cell_x - 1 + spawn.x % 1,
                z = room.z * ROOM_DEPTH + cell_z + spawn.z % 1 }
            position.y = assert(app.world:floor_at(position), label(room) .. " has no floor at its AoM ground")
            return position
        end
    end
    error(label(room) .. " has no AoM-walkable cell")
end

local function rooms_reached(seen)
    local rooms = {}
    for _, node in pairs(seen) do
        local room_x, room_z = room_of(node.position)
        rooms[string.format("(%d,%d)", room_x, room_z)] = true
    end
    return rooms
end

local function path_to(seen, target)
    local best
    for node_key, node in pairs(seen) do
        local room_x, room_z = room_of(node.position)
        if room_x == target.x and room_z == target.z and (not best or node_key < best) then best = node_key end
    end
    if not best then return nil end
    local directions, cursor = {}, best
    while seen[cursor].from do
        table.insert(directions, 1, seen[cursor].direction)
        cursor = seen[cursor].from
    end
    return directions
end

-- A node marks the cell its feet stand on; a node on an edge of a blocked cell stands on the ground
-- beside it, so the mask is compared cell for cell with AoM's.
local function check_walkability(world, searches, mask)
    local reached = {}
    for _, seen in ipairs(searches) do
        for _, node in pairs(seen) do
            local cell = world:standing_cell(node.position)
            reached[string.format("%d,%d", cell.x, cell.z)] = true
        end
    end
    for cell_z = 0, ROOM_DEPTH - 1 do
        for cell_x = 0, ROOM_WIDTH - 1 do
            local open = mask.rows[cell_z + 1]:sub(cell_x + 1, cell_x + 1) == "#"
            local walked = reached[string.format("%d,%d", mask.x * ROOM_WIDTH + cell_x,
                mask.z * ROOM_DEPTH + cell_z)] == true
            assert(open == walked, string.format("room (%d,%d) cell (%d,%d) is %s in AoM but %s",
                mask.x, mask.z, cell_x, cell_z, open and "walkable" or "blocked",
                walked and "walkable" or "unreachable"))
        end
    end
end

-- Each separate area walks its own region, which shares no position with the spawn's.
local function check_separate_regions(app, spawn_seen, spawn_rooms)
    local regions, searches = {}, { spawn_seen }
    for _, area in ipairs(SEPARATE) do
        assert(not spawn_rooms[label(area)], string.format("the spawn walks into %s, which AoM keeps in "
            .. "another region reached only through other maps or warps (issue 0161)", label(area)))
        local seen = Reach.search(app.world, app.prop_collision, region_start(app, area))
        for key, node in pairs(seen) do
            assert(not spawn_seen[key], string.format("%s's region joins the spawn's at (%g,%g)",
                label(area), node.position.x, node.position.z))
        end
        local count = 0
        for _ in pairs(rooms_reached(seen)) do count = count + 1 end
        assert(count > 1, label(area) .. " does not walk out of its own room")
        searches[#searches + 1] = seen
        regions[#regions + 1] = string.format("%s %d rooms", label(area), count)
    end
    for _, mask in ipairs(MASKED_ROOMS) do
        -- A hand-designed room walks FFA's ground instead (love/app/stage_design_selftest.lua).
        if not app.world:stage_at({ x = mask.x * ROOM_WIDTH, z = mask.z * ROOM_DEPTH }) then check_walkability(app.world, searches, mask) end
    end
    return regions
end

-- An area with an exit story (room (9,8)'s music change) hands over to its neighbour once the story has run, as in the App's
-- modal ladder; nobody presses a button, so a story that waits for one fails here.
local function finish_exit_story(app)
    for _ = 1, EXIT_STORY_TICKS do
        if not app.room_session:is_departing() then return end
        RoomFlow.advance_story(app)
    end
    assert(not app.room_session:is_departing(), "an area's exit story does not end by itself")
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    assert(app.progression:set_script_flag(TARGET_STORY_FLAG, true).ok)
    local seen = Selftest.search(app)
    local spawn_rooms = rooms_reached(seen)
    for _, room in ipairs(AOM_ROUTE) do
        assert(spawn_rooms[label(room)], "the spawn does not walk to " .. label(room) .. " on AoM's route to (8,7)")
    end
    local regions = check_separate_regions(app, seen, spawn_rooms)
    local directions = assert(path_to(seen, TARGET), "no authored path from the spawn reaches area (8,7)")
    local rooms = {}
    for _, direction in ipairs(directions) do
        for _ = 1, LATTICE_TICKS do
            assert(app.simulation:tick({ [direction] = true }), "the searched path refused a step")
            local activated = RoomFlow.activate(app, false)
            assert(activated.ok, activated.error)
            finish_exit_story(app)
        end
        local room_x, room_z = room_of(app.simulation.position)
        local room = string.format("(%d,%d)", room_x, room_z)
        if rooms[#rooms] ~= room then rooms[#rooms + 1] = room end
    end
    local active = app.room_session.active_room
    assert(active and active.x == TARGET.x and active.z == TARGET.z, "the walk did not activate area (8,7)")
    assert(app.room_story_session and app.room_story_session:is_active()
        and app.room_story_session.runner.frames[1].source_key == TARGET_STORY_ENTRY,
        "area (8,7) with wScriptFlags0C.0 set activated without starting its entry story at 0e:5b4f")
    local spawn_count = 0
    for _ in pairs(spawn_rooms) do spawn_count = spawn_count + 1 end
    print(string.format("authored reach: the spawn walks %d rooms; %d half-cell steps walk it to (8,7) through %s "
        .. "and start its entry story; separate regions %s; the masked rooms walk exactly AoM's walkable ground",
        spawn_count, #directions, table.concat(rooms, " "), table.concat(regions, ", ")))
    return true
end

return Selftest
