-- FFA's overworld is round: its room numbers are two nibbles, so past column 15 comes column 0 and past row 15 row 0. The sea goes on
-- over nearly the whole edge, and four openings lead over it on foot: the beach at the foot of map $00 to the northern island
-- (picture x 134-138), and that island's eastern end to the north-western shore (picture rows 2, 3, 11 and 12). Hero and boat go on
-- there (love/world/terrain.lua, love/world/water.lua, love/game/simulation.lua), and what lies beyond is drawn a second time where it
-- is seen from the edge.
local RoundWorld = {}

RoundWorld.MAP, RoundWorld.COLUMNS, RoundWorld.ROWS = 0, 160, 128
local COLUMNS, ROWS = RoundWorld.COLUMNS, RoundWorld.ROWS

-- What lies over the edge is moved by the size of the map to go on from the ground before it, and its sea lies a hair lower. The
-- drawn land of the openings lies apart from the picture (docs/plans/0188): the beach's row r at z r - 1, the island's at r + 1 and
-- the shore's at r.
local UNDER = -1 / 64
local ISLAND_TO_BEACH, SHORE_TO_ISLAND = ROWS - 2, 1
-- From how far off, in picture places, the land over an edge comes into the frame.
local AHEAD_X, AHEAD_Z = 14, 14
local ISLAND_X, SHORE_Z = 130, 24

function RoundWorld.inside(position)
    if position.x >= 0 and position.x < COLUMNS and position.z >= 0 and position.z < ROWS then return position end
    return { x = position.x % COLUMNS, y = position.y, z = position.z % ROWS }
end

function RoundWorld.cell(cell_x, cell_z)
    return cell_x % COLUMNS, cell_z % ROWS
end

-- The cell of the drawn land that lies over the edge from a cell past it.
function RoundWorld.beyond(x, z)
    if x < 0 or x >= COLUMNS then
        return x % COLUMNS, z < SHORE_Z and z + (x < 0 and SHORE_TO_ISLAND or -SHORE_TO_ISLAND) or z
    end
    if x >= ISLAND_X and z <= 0 then return x, z + ISLAND_TO_BEACH end
    if x >= ISLAND_X and z > ISLAND_TO_BEACH then return x, z - ISLAND_TO_BEACH end
    return x, z
end

-- What a frame round this position shows a second time: how far each copy of the land is moved.
function RoundWorld.copies(position)
    local across = position.x >= COLUMNS - AHEAD_X and 1 or position.x < AHEAD_X and -1 or 0
    local along = position.z >= ROWS - AHEAD_Z and 1 or position.z < AHEAD_Z and -1 or 0
    local tall = position.x >= ISLAND_X and ISLAND_TO_BEACH or ROWS
    local copies = {}
    if along ~= 0 then copies[#copies + 1] = { x = 0, y = UNDER, z = along * tall } end
    if across ~= 0 then
        copies[#copies + 1] = { x = across * COLUMNS, y = UNDER, z = position.z < SHORE_Z and across * SHORE_TO_ISLAND or 0 }
        if along ~= 0 then copies[#copies + 1] = { x = across * COLUMNS, y = 2 * UNDER, z = along * ROWS } end
    end
    return copies
end

return RoundWorld
