-- The authored terrain's visible surfaces: each piece's top (love/render/terrain_shape.lua), the side
-- wherever the shape beside it stands lower, and, when a diorama base is asked for, the drop from the outermost cells to their room's base
-- and the base's own band. love/render/terrain_art_geometry.lua paints these surfaces with FFA's
-- pixels; the flat-colour build here is the presentation for a world drawn without ROM art.
local MeshGeometry = require("love.render.mesh_geometry")
local TerrainShape = require("love.render.terrain_shape")

local TerrainGeometry = {}

-- How far the diorama base sits below its room's lowest authored level, and how thick its band is.
TerrainGeometry.BASE_DROP = 1
TerrainGeometry.BASE_BAND = 0.25

local LEVEL_COLORS = {
    { 0.16, 0.24, 0.29 }, { 0.18, 0.35, 0.34 }, { 0.22, 0.43, 0.36 },
    { 0.38, 0.49, 0.32 }, { 0.60, 0.54, 0.30 }, { 0.71, 0.45, 0.28 },
    { 0.62, 0.33, 0.32 },
}

local function color_for(level, side)
    -- Levels sit on the 1/16 lattice and may be negative; the palette cycles per whole level.
    local base = LEVEL_COLORS[(math.floor(level) % #LEVEL_COLORS) + 1]
    local shade = side and 0.68 or 1
    return { base[1] * shade, base[2] * shade, base[3] * shade, 1 }
end

-- The four corners of a side, bottom-left first as seen from outside the cell.
function TerrainGeometry.side_corners(surface)
    local x0, x1, z0, z1, y0, y1 = surface.x0, surface.x1, surface.z0, surface.z1, surface.y0, surface.y1
    if surface.facing == "west" then
        return { x0, y0, z0 }, { x0, y0, z1 }, { x0, y1, z1 }, { x0, y1, z0 }
    elseif surface.facing == "east" then
        return { x1, y0, z1 }, { x1, y0, z0 }, { x1, y1, z0 }, { x1, y1, z1 }
    elseif surface.facing == "north" then
        return { x1, y0, z0 }, { x0, y0, z0 }, { x0, y1, z0 }, { x1, y1, z0 }
    elseif surface.facing == "south" then
        return { x0, y0, z1 }, { x1, y0, z1 }, { x1, y1, z1 }, { x0, y1, z1 }
    end
    error("unknown terrain side " .. tostring(surface.facing))
end

local NEIGHBORS = {
    { dx = -1, dz = 0, facing = "west" },
    { dx = 1, dz = 0, facing = "east" },
    { dx = 0, dz = -1, facing = "north" },
    { dx = 0, dz = 1, facing = "south" },
}

local function cell_key(x, z)
    return string.format("%d,%d", x, z)
end

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8

local function room_key(cell)
    return cell_key(math.floor(cell.x / ROOM_WIDTH), math.floor(cell.z / ROOM_HEIGHT))
end

-- The diorama base's level under each room, below the room's lowest cell, so one deep room does not
-- sink the base of every other room of its map.
function TerrainGeometry.base_levels(world)
    local bases = {}
    for _, cell in ipairs(world.cells) do
        local key = room_key(cell)
        bases[key] = math.min(bases[key] or math.huge, math.floor(cell.level) - TerrainGeometry.BASE_DROP)
    end
    return bases
end

-- Where along a cell's edge a stretch from a0 to a1 lies, as picture columns seen from outside.
local function edge_columns(facing, cell, a0, a1)
    if facing == "south" then return a0 - cell.x, a1 - cell.x end
    if facing == "north" then return cell.x + 1 - a1, cell.x + 1 - a0 end
    if facing == "west" then return a0 - cell.z, a1 - cell.z end
    return cell.z + 1 - a1, cell.z + 1 - a0
end

local EDGE_PROBE = 1 / 1024

-- The surfaces of love/render/terrain_shape.lua's pieces: their tops, a side wherever the shape beside
-- an edge stands lower, and the base under open edges. `bases` (from base_levels) nil keeps the open
-- edge at level 0, the world without a diorama base.
function TerrainGeometry.surfaces(world, bases, shape)
    shape = shape or TerrainShape.new(world)
    local sides, base = {}, {}
    for _, piece in ipairs(shape.pieces) do
        local cell = piece.cell
        local base_level = bases and bases[room_key(cell)]
        for _, neighbor in ipairs(NEIGHBORS) do
            local along_x = neighbor.dz ~= 0
            local a_start, a_end = piece.x0, piece.x1
            if not along_x then a_start, a_end = piece.z0, piece.z1 end
            local edge_at = ({ west = piece.x0, east = piece.x1, north = piece.z0, south = piece.z1 })[neighbor.facing]
            local outside = edge_at + (neighbor.dx + neighbor.dz) * EDGE_PROBE
            local fine = shape:split(cell.x, cell.z)
                or shape:split(cell.x + neighbor.dx, cell.z + neighbor.dz)
            local step = fine and 1 / shape.steps or a_end - a_start
            local runs = {}
            local a = a_start
            while a < a_end - EDGE_PROBE do
                local b = math.min(a_end, a + step)
                local middle = (a + b) / 2
                local adjacent
                if along_x then adjacent = shape:height_at(middle, outside) else adjacent = shape:height_at(outside, middle) end
                local last = runs[#runs]
                if last and last.adjacent == adjacent then
                    last.b = b
                else
                    runs[#runs + 1] = { a = a, b = b, adjacent = adjacent }
                end
                a = b
            end
            for _, run in ipairs(runs) do
                local edge = run.adjacent == nil
                local bottom = run.adjacent or base_level or 0
                local x0, x1, z0, z1 = piece.x0, piece.x1, piece.z0, piece.z1
                if along_x then x0, x1 = run.a, run.b else z0, z1 = run.a, run.b end
                local u0, u1 = edge_columns(neighbor.facing, cell, run.a, run.b)
                if bottom < piece.level then
                    sides[#sides + 1] = { cell = cell, facing = neighbor.facing, x0 = x0, x1 = x1, z0 = z0, z1 = z1,
                        y0 = bottom, y1 = piece.level, edge = edge, u0 = u0, u1 = u1 }
                end
                if edge and base_level then
                    base[#base + 1] = { cell = cell, facing = neighbor.facing, x0 = x0, x1 = x1, z0 = z0, z1 = z1,
                        y0 = base_level - TerrainGeometry.BASE_BAND, y1 = base_level, u0 = u0, u1 = u1 }
                end
            end
        end
    end
    return { tops = shape.pieces, sides = sides, base = base }
end

local function side(vertices, surface, color)
    local a, b, c, d = TerrainGeometry.side_corners(surface)
    MeshGeometry.quad(vertices, a, b, c, d, color)
end

local function top(vertices, x0, x1, z0, z1, y)
    MeshGeometry.quad(vertices, { x0, y, z0 }, { x1, y, z0 }, { x1, y, z1 }, { x0, y, z1 },
        color_for(y, false))
end

-- The untextured mesh: supports always, and the cells themselves only when no art paints them.
function TerrainGeometry.build(world, include_cells)
    local vertices = {}
    if include_cells ~= false then
        local surfaces = TerrainGeometry.surfaces(world)
        for _, piece in ipairs(surfaces.tops) do top(vertices, piece.x0, piece.x1, piece.z0, piece.z1, piece.level) end
        for _, surface in ipairs(surfaces.sides) do side(vertices, surface, color_for(surface.y1, true)) end
    end
    for _, cap in ipairs(world.support_caps) do
        top(vertices, cap.x0, cap.x1, cap.z0, cap.z1, cap.y)
    end
    for _, surface in ipairs(world.support_sides) do
        side(vertices, surface, color_for(surface.y1, true))
    end
    assert(#world.cells > 0 and #vertices % 6 == 0, "authored terrain has no complete surface mesh")
    return { vertices = vertices, depth_extent = #vertices > 0 and MeshGeometry.depth_extent(vertices) or nil,
        face_count = #vertices / 6 }
end

return TerrainGeometry
