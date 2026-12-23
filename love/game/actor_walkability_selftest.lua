local MapArt = require("love.assets.map_art")
local MapCollision = require("love.assets.map_collision")
local Npc = require("love.assets.npc")
local NpcMotion = require("love.game.npc_motion")
local Placement = require("love.game.room_spawn_placement")
local RoomArtRuntime = require("love.game.room_art_runtime")
local RoomTileMutation = require("love.game.room_tile_mutation")
local Props = require("love.world.props")
local PropCollision = require("love.world.prop_collision")
local Stage = require("love.world.stage")
local Terrain = require("love.world.terrain")
local Walkability = require("love.world.walkability")

local Selftest = {}

-- Room (0,0) at level 0 with one blocked cell `x0` at (2,0), on the level its neighbours walk.
local function fixture_world(row_zero)
    local rows = { "level-row 0 " .. row_zero }
    for z = 1, 7 do rows[#rows + 1] = "level-row " .. z .. " 0 0 0 0 0 0 0 0 0 0" end
    local files = {
        ["fixture/00-00-00.terrain"] = table.concat(rows, "\n") .. "\n",
    }
    return Terrain.from_filesystem({
        read = function(_, path) return assert(files[path], path) end,
        exists = function(_, path) return files[path] ~= nil end,
        list = function() return { "00-00-00.terrain" } end,
    }, "fixture", 0x00)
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

-- (7,5): tile (2,9) puts the feet inside AoM's row-5 water strip; tile (2,8) puts them on the strip's
-- north edge, and checkNpcPotentialPlacement 03:449D probes its 8px row 9, metatile row 4, open land
-- on AoM ground; (2,2) is AoM ground FFA closes.
local function check_placement(filesystem, rom)
    local world = Terrain.from_filesystem(filesystem, "data/diorama/terrain", 0x00)
    local props = PropCollision.new(Props.from_filesystem(filesystem, "data/diorama/props/00.props",
        "data/diorama/voxels"))
    local definition = assert(Npc.decode_actor_definition(rom, 0x10))
    assert(definition.collision_byte % 8 == 1, "NPC $10 collides as land")
    local placement = Placement.new(world, props, { [0x10] = definition }, { x = 7, z = 5 })
    local far = { x = -100, y = -100 }
    local water = placement:allow(0x10, { x = 2, y = 9 }, far)
    assert(water.ok and not water.allowed and water.reason == "authored_ground",
        "a spawn standing in AoM's water is refused")
    local shore = placement:allow(0x10, { x = 2, y = 8 }, far)
    assert(shore.ok and shore.allowed, "a spawn whose feet touch the water's edge stands on the land north of it")
    local ground = placement:allow(0x10, { x = 2, y = 2 }, far)
    assert(ground.ok and ground.allowed, "a spawn on AoM ground is accepted where FFA's tiles refuse it")
    local free = Placement.new(world, props, { [0x10] = { collision_byte = 0x80 } }, { x = 7, z = 5 })
    assert(free:allow(0x10, { x = 2, y = 9 }, far).allowed, "collision mode 0 ignores the world")

    -- NPC $10 in (7,5) column 1, grid-aligned. From source y 72 a south step reaches the water strip's
    -- north edge (y 80; FFA probes 8px row 9, metatile row 4); from there the next south step would put
    -- the feet inside the strip (FFA probes row 10, metatile row 5) and is refused.
    local function step(direction, z, y)
        return NpcMotion.dispatch({ direction = direction, phase = 0, position = { x = 71.5, y = 0, z = z },
            source = { x = 24, y = y }, object_speed = 8, collision_flags = definition.collision_byte,
            floor_query = Walkability.step_query(world, props) })
    end
    local shore, south, north = step(8, 44.5, 72), step(8, 45, 80), step(4, 44.5, 72)
    assert(shore.ok and shore.position.z == 45 and south.ok and south.movement == "authored_obstruction"
        and north.ok and north.position.z == 44)
end

local function check_mutation()
    local world = fixture_world("0 0 x0 0 0 0 0 0 0 0")
    local rooms = {}
    for index = 1, 256 do
        rooms[index] = {}
        for tile = 1, 80 do rooms[index][tile] = 0 end
    end
    rooms[1][3] = 1
    local art = assert(RoomArtRuntime.new({ rooms = rooms, metatiles = { {}, {}, {} }, metatile_count = 3, map = 0x00, width = 16, height = 16 }))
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

-- Topple (map $0E) is 8 rooms wide. In 0E(0,1) tile (7,1) is $1d, not open land, on a cell the
-- authored world blocks; a 16-room row reads 0E(0,2)'s $18 there, which is open land.
local function check_narrow_map_mutation(filesystem, rom)
    local collision = assert(MapCollision.decode(rom, 0x0E))
    local decoded = assert(MapArt.decode(rom, collision))
    assert(decoded.width == 8, "Topple is 8 rooms wide")
    local art = assert(RoomArtRuntime.new(decoded))
    local world = Terrain.from_filesystem(filesystem, "data/diorama/terrain", 0x0E,
        Stage.from_filesystem(filesystem, "data/diorama/stages", 0x0E))
    local room, version = { x = 0, z = 1 }, art.version
    assert(MapArt.room(decoded, 0, 1)[1 * 10 + 7 + 1] == 0x1D and not world:cell_walkable(7, 9))
    local opened = RoomTileMutation.apply(art, collision.metatile_attributes, world, room, { tile = 0x00, x = 7, y = 1 })
    assert(not opened.ok and opened.error:find("no ground", 1, true) and art.version == version,
        "0E(0,1)'s own previous tile decides the verdict: " .. tostring(opened.error))
    local closed = RoomTileMutation.apply(art, collision.metatile_attributes, world, room, { tile = 0x1D, x = 8, y = 3 })
    assert(closed.ok and closed.closed and MapArt.room(art:current(), 0, 1)[3 * 10 + 8 + 1] == 0x1D
        and world:ground_at({ x = 8.5, z = 11.5 }) == nil, "a closing write lands in 0E(0,1)")
end

function Selftest.run(filesystem, rom)
    check_marker()
    check_placement(filesystem, rom)
    check_mutation()
    check_narrow_map_mutation(filesystem, rom)
    print("actor walkability: blocked marker, AoM spawn placement in (7,5), NPC steps and story tile "
        .. "closures all ask the authored world")
    return true
end

return Selftest
