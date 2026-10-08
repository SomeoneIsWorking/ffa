local MeshGeometry = require("love.render.mesh_geometry")

local TerrainGeometry = {}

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

local function top(vertices, x0, x1, z0, z1, y)
    MeshGeometry.quad(vertices, { x0, y, z0 }, { x1, y, z0 }, { x1, y, z1 }, { x0, y, z1 },
        color_for(y, false))
end

local function side(vertices, surface)
    local x0, x1 = surface.x0, surface.x1
    local z0, z1 = surface.z0, surface.z1
    local y0, y1 = surface.y0, surface.y1
    local color = color_for(y1, true)
    if surface.facing == "west" then
        MeshGeometry.quad(vertices, { x0, y0, z1 }, { x0, y0, z0 },
            { x0, y1, z0 }, { x0, y1, z1 }, color)
    elseif surface.facing == "east" then
        MeshGeometry.quad(vertices, { x1, y0, z0 }, { x1, y0, z1 },
            { x1, y1, z1 }, { x1, y1, z0 }, color)
    elseif surface.facing == "north" then
        MeshGeometry.quad(vertices, { x1, y0, z0 }, { x0, y0, z0 },
            { x0, y1, z0 }, { x1, y1, z0 }, color)
    elseif surface.facing == "south" then
        MeshGeometry.quad(vertices, { x0, y0, z1 }, { x1, y0, z1 },
            { x1, y1, z1 }, { x0, y1, z1 }, color)
    else
        error("unknown terrain side " .. tostring(surface.facing))
    end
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

local function append_cells(vertices, cells, include_tops)
    local levels = {}
    for _, cell in ipairs(cells) do
        levels[cell_key(cell.x, cell.z)] = cell.level
    end
    for _, cell in ipairs(cells) do
        if include_tops then
            top(vertices, cell.x, cell.x + 1, cell.z, cell.z + 1, cell.level)
        end
        for _, neighbor in ipairs(NEIGHBORS) do
            local adjacent = levels[cell_key(cell.x + neighbor.dx, cell.z + neighbor.dz)] or 0
            if adjacent < cell.level then
                side(vertices, { x0 = cell.x, x1 = cell.x + 1,
                    z0 = cell.z, z1 = cell.z + 1,
                    y0 = adjacent, y1 = cell.level, facing = neighbor.facing })
            end
        end
    end
end

function TerrainGeometry.build(world, include_cell_tops)
    local vertices = {}
    append_cells(vertices, world.cells, include_cell_tops ~= false)
    for _, cap in ipairs(world.support_caps) do
        top(vertices, cap.x0, cap.x1, cap.z0, cap.z1, cap.y)
    end
    for _, surface in ipairs(world.support_sides) do
        side(vertices, surface)
    end
    assert(#world.cells > 0 and #vertices % 6 == 0, "authored terrain has no complete surface mesh")
    return { vertices = vertices, depth_extent = #vertices > 0 and MeshGeometry.depth_extent(vertices) or nil,
        face_count = #vertices / 6 }
end

return TerrainGeometry
