-- FFA's overworld is round: its room numbers are two nibbles, so past column 15 comes column 0 and past row 15 row 0. Four
-- openings lead over its edges: the beach at the foot of map $00 to the northern island (picture x 134-138), and that
-- island's eastern end to the north-western shore (picture rows 2, 3, 11 and 12). The hero walks on there (love/world/terrain.lua,
-- love/game/simulation.lua), and the land beyond is drawn a second time where it is seen from the edge.
local RoundWorld = {}

RoundWorld.MAP = 0
local COLUMNS, ROWS = 160, 128

-- The drawn land lies apart from the picture (docs/plans/0188): the beach's row r at z r - 1, the island's at r + 1 and the
-- shore's at r. So the land over the edge is moved by these to go on from the ground before it. Its sea lies a hair lower.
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

-- What a frame round this position shows a second time: how far each copy of the land is moved.
function RoundWorld.copies(position)
    local copies = {}
    if position.x >= ISLAND_X then
        if position.z >= ROWS - AHEAD_Z then copies[#copies + 1] = { x = 0, y = UNDER, z = ISLAND_TO_BEACH } end
        if position.z < AHEAD_Z then copies[#copies + 1] = { x = 0, y = UNDER, z = -ISLAND_TO_BEACH } end
    end
    if position.z < SHORE_Z then
        if position.x >= COLUMNS - AHEAD_X then copies[#copies + 1] = { x = COLUMNS, y = UNDER, z = SHORE_TO_ISLAND } end
        if position.x < AHEAD_X then copies[#copies + 1] = { x = -COLUMNS, y = UNDER, z = -SHORE_TO_ISLAND } end
    end
    return copies
end

return RoundWorld
