-- sSET_ROOM_TILE ($B0 -> setRoomTile $2400): new art, and a closed or reopened authored cell.
local MapArt = require("love.assets.map_art")
local MapHeader = require("love.assets.map_header")
local KitTiles = require("love.world.kit_tiles")

local Mutation = {}

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
-- The attribute bit of a tile that runs a script when touched.
Mutation.TOUCHED = 0x8000

local function failure(message)
    return { ok = false, error = message }
end

-- checkTileCollision .land ($1983): both land bits ($30) set is open at every quadrant.
function Mutation.open_land(attributes)
    return attributes % 0x40 >= 0x30
end

-- checkProjectileTileCollisions 00:18DD: a tile's attack class is its attribute's low three bits;
-- attackTile 01:51F2 classes 1-6 are the chain post, rocks, stump, bushes and grass an item clears.
function Mutation.attack_class(attributes)
    return attributes % 8
end

-- An FFA gate: a solid tile an attack class removes. The authored world draws its ground; FFA blocks it.
function Mutation.gate(attributes)
    local class = Mutation.attack_class(attributes)
    return class >= 1 and class <= 6 and not Mutation.open_land(attributes)
end

-- Whether a tile lets nobody through in a dungeon room, whose floor lies level under walls and all; nil elsewhere.
-- A door's open tiles are solid words that the door's own state lets the player through.
local function kit_shut(world, word, metatile, cell_x, cell_z)
    local kit = world.kit_at and world:kit_at(cell_x, cell_z)
    if not kit then return nil end
    return not Mutation.open_land(word) and not KitTiles.passage(kit.tiles, metatile)
end

-- A hand-designed stage's plant stands while FFA's tile there is solid, its door while the tile is the shut one (love/world/stage.lua).
local function plant_shut(world, word, metatile, cell_x, cell_z)
    local plant = world.plant_at and world:plant_at(cell_x, cell_z)
    if plant and plant.shut then return metatile == plant.shut end
    return plant ~= nil and not Mutation.open_land(word)
end

-- A door's two cells after it opened or closed: each is shut or not by the metatile now drawn on it.
function Mutation.set_doorway(metatile_attributes, world, room, cells, metatiles)
    for index, cell in ipairs(cells) do
        local cell_x, cell_z = room.x * ROOM_WIDTH + cell % ROOM_WIDTH, room.z * ROOM_HEIGHT + math.floor(cell / ROOM_WIDTH)
        local shut = kit_shut(world, metatile_attributes[metatiles[index] + 1], metatiles[index], cell_x, cell_z)
        if shut == nil then shut = plant_shut(world, metatile_attributes[metatiles[index] + 1], metatiles[index], cell_x, cell_z) end
        world:set_cell_closed(cell_x, cell_z, shut)
    end
end

-- FFA opens the door a room is entered through (loadRoomMetaTilesTemplated 00:256F), whatever its own byte says. The rooms
-- join here, so the far side of an open doorway opens with it. `cells` are this room's, `far` the next one's.
function Mutation.open_far_side(world, room, cells, next_room, far)
    if not world:has_room(world.map, next_room) then return end
    for index, cell in ipairs(cells) do
        local x, z = room.x * ROOM_WIDTH + cell % ROOM_WIDTH, room.z * ROOM_HEIGHT + math.floor(cell / ROOM_WIDTH)
        local door = world.plant_at and world:plant_at(x, z)
        if not world.closed[x .. "," .. z] and (world:kit_at(x, z) or door and door.shut) then
            world:set_cell_closed(next_room.x * ROOM_WIDTH + far[index] % ROOM_WIDTH,
                next_room.z * ROOM_HEIGHT + math.floor(far[index] / ROOM_WIDTH), false)
        end
    end
end

-- A room's tiles with the few that a hand-designed place draws otherwise.
local function designed(world, room, tiles)
    if not world.clearing_at then return tiles end
    local drawn = {}
    for index, metatile in ipairs(tiles) do
        drawn[index] = world:clearing_at(room.x * ROOM_WIDTH + (index - 1) % ROOM_WIDTH,
            room.z * ROOM_HEIGHT + math.floor((index - 1) / ROOM_WIDTH)) or metatile
    end
    return drawn
end

-- loadMap drawing a room on entry: `tiles` replace the room's art and its cells close where FFA's gates stand.
function Mutation.install_room(art_runtime, metatile_attributes, world, room, tiles)
    tiles = designed(world, room, tiles)
    local installed = art_runtime:install_room(room.x, room.z, tiles)
    if not installed.ok then return installed end
    for index, metatile in ipairs(tiles) do
        local word = metatile_attributes[metatile + 1]
        if word == nil then
            return failure(string.format("room (%d,%d) metatile $%02x has no decoded collision word",
                room.x, room.z, metatile))
        end
        local x, z = (index - 1) % ROOM_WIDTH, math.floor((index - 1) / ROOM_WIDTH)
        local cell_x, cell_z = room.x * ROOM_WIDTH + x, room.z * ROOM_HEIGHT + z
        world:set_cell_closed(cell_x, cell_z, kit_shut(world, word, metatile, cell_x, cell_z) or Mutation.gate(word) or plant_shut(world, word, metatile, cell_x, cell_z))
    end
    return installed
end

-- A map installed as the session's world: every room as loadMap draws it with no door entered.
function Mutation.install_map(art_runtime, collision, world)
    for room_z = 0, collision.height - 1 do
        for room_x = 0, collision.width - 1 do
            local room = { x = room_x, z = room_z }
            local installed = Mutation.install_room(art_runtime, collision.metatile_attributes, world, room,
                collision.rooms[MapHeader.room_index(collision.header, room_x, room_z)])
            if not installed.ok then return installed end
        end
    end
    return { ok = true }
end

-- Whether somebody standing beside the cell could walk into it.
local function reached(world, x, z)
    return world:cell_walkable(x - 1, z) or world:cell_walkable(x + 1, z)
        or world:cell_walkable(x, z - 1) or world:cell_walkable(x, z + 1)
end

function Mutation.apply(art_runtime, metatile_attributes, world, room, command)
    if type(metatile_attributes) ~= "table" then
        return failure("room-tile mutation has no decoded collision words")
    end
    local tiles = MapArt.room(art_runtime:current(), room.x, room.z)
    local previous = tiles and tiles[command.y * ROOM_WIDTH + command.x + 1]
    local before, after = metatile_attributes[(previous or -1) + 1], metatile_attributes[command.tile + 1]
    if before == nil or after == nil then
        return failure(string.format("room (%d,%d) sSET_ROOM_TILE $%02x at (%d,%d) names no decoded metatile",
            room.x, room.z, command.tile, command.x, command.y))
    end
    local cell_x, cell_z = room.x * ROOM_WIDTH + command.x, room.z * ROOM_HEIGHT + command.y
    local opens = Mutation.open_land(after)
    -- The authored world has no level for a passage FFA opens over its blocked ground. An open tile inside a wall,
    -- like the falling tower's $43 in map $0F room (1,4), lets nobody in and stays shut.
    local touched = after >= Mutation.TOUCHED
    local groundless = opens and not Mutation.open_land(before) and not world:cell_walkable(cell_x, cell_z)
    -- A cave's mouth or a door in a wall is entered by touching its tile, from the ground before it.
    if groundless and not touched and reached(world, cell_x, cell_z) then
        return failure(string.format("room (%d,%d) sSET_ROOM_TILE $%02x at (%d,%d) opens a cell the authored "
            .. "world has no ground for", room.x, room.z, command.tile, command.x, command.y))
    end
    local changed = art_runtime:set_tile(room.x, room.z, command.x, command.y, command.tile)
    if not changed.ok then return changed end
    local shut = kit_shut(world, after, command.tile, cell_x, cell_z)
    if shut == nil then shut = not opens or groundless end
    world:set_cell_closed(cell_x, cell_z, shut)
    changed.closed = shut
    return changed
end

return Mutation
