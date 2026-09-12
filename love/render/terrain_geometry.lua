local TerrainGeometry = {}

local LEVEL_COLORS = {
    { 0.16, 0.24, 0.29 }, { 0.18, 0.35, 0.34 }, { 0.22, 0.43, 0.36 },
    { 0.38, 0.49, 0.32 }, { 0.60, 0.54, 0.30 }, { 0.71, 0.45, 0.28 },
    { 0.62, 0.33, 0.32 },
}

local function color_for(level, side)
    local base = LEVEL_COLORS[(level % #LEVEL_COLORS) + 1]
    local shade = side and 0.68 or 1
    return { base[1] * shade, base[2] * shade, base[3] * shade, 1 }
end

local function vertex(position, color)
    return { position[1], position[2], position[3],
        color[1], color[2], color[3], color[4] }
end

local function quad(vertices, a, b, c, d, color)
    vertices[#vertices + 1] = vertex(a, color)
    vertices[#vertices + 1] = vertex(b, color)
    vertices[#vertices + 1] = vertex(c, color)
    vertices[#vertices + 1] = vertex(a, color)
    vertices[#vertices + 1] = vertex(c, color)
    vertices[#vertices + 1] = vertex(d, color)
end

local function top(vertices, x0, x1, z0, z1, y)
    quad(vertices, { x0, y, z0 }, { x1, y, z0 }, { x1, y, z1 }, { x0, y, z1 },
        color_for(y, false))
end

local function side(vertices, surface)
    local x0, x1 = surface.x0, surface.x1
    local z0, z1 = surface.z0, surface.z1
    local y0, y1 = surface.y0, surface.y1
    local color = color_for(y1, true)
    if surface.facing == "west" then
        quad(vertices, { x0, y0, z1 }, { x0, y0, z0 },
            { x0, y1, z0 }, { x0, y1, z1 }, color)
    elseif surface.facing == "east" then
        quad(vertices, { x1, y0, z0 }, { x1, y0, z1 },
            { x1, y1, z1 }, { x1, y1, z0 }, color)
    elseif surface.facing == "north" then
        quad(vertices, { x1, y0, z0 }, { x0, y0, z0 },
            { x0, y1, z0 }, { x1, y1, z0 }, color)
    elseif surface.facing == "south" then
        quad(vertices, { x0, y0, z1 }, { x1, y0, z1 },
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

local function append_cells(vertices, cells)
    local levels = {}
    for _, cell in ipairs(cells) do
        levels[cell_key(cell.x, cell.z)] = cell.level
    end
    for _, cell in ipairs(cells) do
        top(vertices, cell.x, cell.x + 1, cell.z, cell.z + 1, cell.level)
        for _, neighbor in ipairs(NEIGHBORS) do
            local adjacent = levels[cell_key(cell.x + neighbor.dx, cell.z + neighbor.dz)] or 0
            if adjacent < cell.level then
                side(vertices, { x0 = cell.x, x1 = cell.x + 1,
                    z0 = cell.z, z1 = cell.z + 1,
                    y0 = math.max(0, adjacent), y1 = cell.level, facing = neighbor.facing })
            end
        end
    end
end

local function depth_extent(vertices)
    local mins = { math.huge, math.huge, math.huge }
    local maxs = { -math.huge, -math.huge, -math.huge }
    for _, point in ipairs(vertices) do
        for axis = 1, 3 do
            mins[axis] = math.min(mins[axis], point[axis])
            maxs[axis] = math.max(maxs[axis], point[axis])
        end
    end
    return math.max(1, maxs[1] - mins[1] + maxs[2] - mins[2] + maxs[3] - mins[3] + 1)
end

function TerrainGeometry.build(world)
    local vertices = {}
    append_cells(vertices, world.cells)
    for _, cap in ipairs(world.support_caps) do
        top(vertices, cap.x0, cap.x1, cap.z0, cap.z1, cap.y)
    end
    for _, surface in ipairs(world.support_sides) do
        side(vertices, surface)
    end
    assert(#vertices > 0 and #vertices % 6 == 0, "authored terrain has no complete surface mesh")
    return { vertices = vertices, depth_extent = depth_extent(vertices), face_count = #vertices / 6 }
end

return TerrainGeometry
