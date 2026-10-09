-- sSET_ROOM_TILE ($B0 -> setRoomTile $2400): new art, and a closed or reopened authored cell.
local MapArt = require("love.assets.map_art")

local Mutation = {}

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8

local function failure(message)
    return { ok = false, error = message }
end

-- checkTileCollision .land ($1983): both land bits ($30) set is open at every quadrant.
function Mutation.open_land(attributes)
    return attributes % 0x40 >= 0x30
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
    -- The authored world has no level for a passage FFA opens over its blocked ground.
    if opens and not Mutation.open_land(before) and not world:cell_walkable(cell_x, cell_z) then
        return failure(string.format("room (%d,%d) sSET_ROOM_TILE $%02x at (%d,%d) opens a cell the authored "
            .. "world has no ground for", room.x, room.z, command.tile, command.x, command.y))
    end
    local changed = art_runtime:set_tile(room.x, room.z, command.x, command.y, command.tile)
    if not changed.ok then return changed end
    world:set_cell_closed(cell_x, cell_z, not opens)
    changed.closed = not opens
    return changed
end

return Mutation
