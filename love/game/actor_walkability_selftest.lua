local Npc = require("love.assets.npc")
local NpcMotion = require("love.game.npc_motion")
local Placement = require("love.game.room_spawn_placement")
local RoomArtRuntime = require("love.game.room_art_runtime")
local RoomTileMutation = require("love.game.room_tile_mutation")
local Props = require("love.world.props")
local PropCollision = require("love.world.prop_collision")
local Terrain = require("love.world.terrain")
local Walkability = require("love.world.walkability")

local Selftest = {}

-- Room (0,0) at level 0 with one blocked cell `x0` at (2,0), on the level its neighbours walk.
local function fixture_world(row_zero)
    local rows = { "level-row 0 " .. row_zero }
    for z = 1, 7 do rows[#rows + 1] = "level-row " .. z .. " 0 0 0 0 0 0 0 0 0 0" end
    local files = {
        ["fixture/00-00-00.terrain"] = table.concat(rows, "\n") .. "\n",
        ["data/diorama/native-start.txt"] = "spawn 0.5 0.5 0\n",
    }
    return Terrain.from_filesystem({
        read = function(_, path) return assert(files[path], path) end,
        exists = function(_, path) return files[path] ~= nil end,
        list = function() return { "00-00-00.terrain" } end,
    }, "fixture")
end

local function check_marker()
    local world = fixture_world("0 0 x0 0 0 0 0 0 0 0")
    assert(world:floor_at({ x = 2.5, z = 0.5 }) == 0 and world:ground_at({ x = 2.5, z = 0.5 }) == nil
        and world:ground_at({ x = 1.5, z = 0.5 }) == 0,
        "a blocked cell keeps its floor for presentation and has no ground")
    assert(world:floor_for_step({ x = 1.9375, z = 0.5 }, { x = 2, z = 0.5 }) == nil
        and world:floor_for_step({ x = 1.875, z = 0.5 }, { x = 1.9375, z = 0.5 }) == 0,
        "a step into blocked ground is refused even on the level it shares")
    assert(world:cell_walkable(2, 0) == false and world:cell_walkable(1, 0) == true
        and world:cell_walkable(20, 0) == nil)
    local refused = pcall(fixture_world, "0 0 x. 0 0 0 0 0 0 0")
    assert(not refused, "a blocked marker on a cell with no floor is refused")
end

-- (7,5): tile (2,8) is FFA open land on AoM water; (2,2) is AoM ground FFA closes.
local function check_placement(filesystem, rom)
    local world = Terrain.from_filesystem(filesystem, "data/diorama/terrain")
    local props = PropCollision.new(Props.from_filesystem(filesystem, "data/diorama/native-props.txt",
        "data/diorama/voxels"))
    local definition = assert(Npc.decode_actor_definition(rom, 0x10))
    assert(definition.collision_byte % 8 == 1, "NPC $10 collides as land")
    local placement = Placement.new(world, props, { [0x10] = definition }, { x = 7, z = 5 })
    local far = { x = -100, y = -100 }
    local water = placement:allow(0x10, { x = 2, y = 8 }, far)
    assert(water.ok and not water.allowed and water.reason == "authored_ground",
        "a spawn on AoM water is refused where FFA's land bits allow it")
    local ground = placement:allow(0x10, { x = 2, y = 2 }, far)
    assert(ground.ok and ground.allowed, "a spawn on AoM ground is accepted where FFA's tiles refuse it")
    local free = Placement.new(world, props, { [0x10] = { collision_byte = 0x80 } }, { x = 7, z = 5 })
    assert(free:allow(0x10, { x = 2, y = 8 }, far).allowed, "collision mode 0 ignores the world")

    -- NPC $10 at (1,4) of (7,5), grid-aligned: south is the water strip, north is level-0 ground.
    local function step(direction)
        return NpcMotion.dispatch({ direction = direction, phase = 0, position = { x = 71.5, y = 0, z = 44.5 },
            source = { x = 24, y = 72 }, object_speed = 8, collision_flags = definition.collision_byte,
            floor_query = Walkability.step_query(world, props) })
    end
    local south, north = step(8), step(4)
    assert(south.ok and south.movement == "authored_obstruction" and north.ok and north.position.z == 44)
end

local function check_mutation()
    local world = fixture_world("0 0 x0 0 0 0 0 0 0 0")
    local rooms = {}
    for index = 1, 256 do
        rooms[index] = {}
        for tile = 1, 80 do rooms[index][tile] = 0 end
    end
    rooms[1][3] = 1
    local art = assert(RoomArtRuntime.new({ rooms = rooms, metatiles = { {}, {}, {} }, metatile_count = 3 }))
    local attributes = { 0x0530, 0x0400, 0x0410 }
    local room = { x = 0, z = 0 }
    local closed = RoomTileMutation.apply(art, attributes, world, room, { tile = 2, x = 1, y = 0 })
    assert(closed.ok and closed.closed and world:ground_at({ x = 1.5, z = 0.5 }) == nil,
        "a story tile that is not FFA open land closes the authored cell")
    local reopened = RoomTileMutation.apply(art, attributes, world, room, { tile = 0, x = 1, y = 0 })
    assert(reopened.ok and not reopened.closed and world:ground_at({ x = 1.5, z = 0.5 }) == 0)
    local version = art.version
    local opened = RoomTileMutation.apply(art, attributes, world, room, { tile = 0, x = 2, y = 0 })
    assert(not opened.ok and art.version == version and world:ground_at({ x = 2.5, z = 0.5 }) == nil,
        "opening a cell the authored world blocks is refused and changes nothing")
end

function Selftest.run(filesystem, rom)
    check_marker()
    check_placement(filesystem, rom)
    check_mutation()
    print("actor walkability: blocked marker, AoM spawn placement in (7,5), NPC steps and story tile "
        .. "closures all ask the authored world")
    return true
end

return Selftest
