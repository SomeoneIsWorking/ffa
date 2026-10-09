local SupportGeometry = {}

local EPSILON = 0.00001 -- Same inclusive-edge tolerance as the authored topology reference.
local VOXELS_PER_CELL = 16
local SIDE_DIRECTIONS = {
    { dx = -1, dz = 0, facing = "west" },
    { dx = 1, dz = 0, facing = "east" },
    { dx = 0, dz = -1, facing = "north" },
    { dx = 0, dz = 1, facing = "south" },
}

local function on_segment(point, start, finish)
    local cross = (finish.x - start.x) * (point.z - start.z)
        - (finish.z - start.z) * (point.x - start.x)
    return math.abs(cross) <= EPSILON
        and point.x >= math.min(start.x, finish.x) - EPSILON
        and point.x <= math.max(start.x, finish.x) + EPSILON
        and point.z >= math.min(start.z, finish.z) - EPSILON
        and point.z <= math.max(start.z, finish.z) + EPSILON
end

function SupportGeometry.contains(points, point)
    if type(points) ~= "table" or #points < 3 then return false end
    local inside = false
    for index, current in ipairs(points) do
        local previous = points[index == 1 and #points or index - 1]
        if on_segment(point, previous, current) then return true end
        if (previous.z > point.z) ~= (current.z > point.z) then
            local crossing_x = (current.x - previous.x) * (point.z - previous.z)
                / (current.z - previous.z) + previous.x
            if point.x < crossing_x then inside = not inside end
        end
    end
    return inside
end

-- The cells a feet point stands on: its column, and each row whose closed span holds it within a
-- support edge's tolerance, the row whose half-open span holds it first. Only z closes: the feet are
-- an edge in z, while x is the centre of a 16px span (a closed column would leak through corners).
function SupportGeometry.feet_cells(point)
    local column, row = math.floor(point.x), math.floor(point.z)
    local cells = { { x = column, z = row } }
    if point.z - row <= EPSILON then
        cells[2] = { x = column, z = row - 1 }
    elseif row + 1 - point.z <= EPSILON then
        cells[2] = { x = column, z = row + 1 }
    end
    return cells
end

-- The topology reference samples each 1/16 cell at its centre, then shifts only the
-- presentation Z of source-projected supports. Caps and sides retain exact
-- voxel coverage while keeping the GPU mesh owner independent of parsing.
function SupportGeometry.surfaces(supports)
    local voxels = {}
    local occupied = {}
    for _, support in ipairs(supports) do
        local min_x, max_x = support.points[1].x, support.points[1].x
        local min_z, max_z = support.points[1].z, support.points[1].z
        for _, point in ipairs(support.points) do
            min_x, max_x = math.min(min_x, point.x), math.max(max_x, point.x)
            min_z, max_z = math.min(min_z, point.z), math.max(max_z, point.z)
        end
        local level_voxel = support.level * VOXELS_PER_CELL
        assert(level_voxel == math.floor(level_voxel), "support level must use the 1/16 lattice")
        for source_z = math.floor(min_z * VOXELS_PER_CELL), math.ceil(max_z * VOXELS_PER_CELL) - 1 do
            for x = math.floor(min_x * VOXELS_PER_CELL), math.ceil(max_x * VOXELS_PER_CELL) - 1 do
                local centre = { x = (x + 0.5) / VOXELS_PER_CELL,
                    z = (source_z + 0.5) / VOXELS_PER_CELL }
                if SupportGeometry.contains(support.points, centre) then
                    local world_z = source_z + (support.source_projected and level_voxel or 0)
                    local key = string.format("%d,%d,%d", x, level_voxel, world_z)
                    if not occupied[key] then
                        occupied[key] = true
                        voxels[#voxels + 1] = { x = x, y = level_voxel, z = world_z }
                    end
                end
            end
        end
    end
    table.sort(voxels, function(left, right)
        if left.z ~= right.z then return left.z < right.z end
        if left.y ~= right.y then return left.y < right.y end
        return left.x < right.x
    end)
    local caps = {}
    local sides = {}
    for _, voxel in ipairs(voxels) do
        local last = caps[#caps]
        if last and last.z0 == voxel.z / VOXELS_PER_CELL and last.y == voxel.y / VOXELS_PER_CELL
            and last.x1 == voxel.x / VOXELS_PER_CELL then
            last.x1 = last.x1 + 1 / VOXELS_PER_CELL
            last.voxel_count = last.voxel_count + 1
        else
            caps[#caps + 1] = {
                x0 = voxel.x / VOXELS_PER_CELL,
                x1 = (voxel.x + 1) / VOXELS_PER_CELL,
                z0 = voxel.z / VOXELS_PER_CELL,
                z1 = (voxel.z + 1) / VOXELS_PER_CELL,
                y = voxel.y / VOXELS_PER_CELL,
                voxel_count = 1,
            }
        end
        if voxel.y > 0 then
            for _, side in ipairs(SIDE_DIRECTIONS) do
                local neighbor_key = string.format("%d,%d,%d", voxel.x + side.dx,
                    voxel.y, voxel.z + side.dz)
                if not occupied[neighbor_key] then
                    sides[#sides + 1] = {
                        x0 = voxel.x / VOXELS_PER_CELL,
                        x1 = (voxel.x + 1) / VOXELS_PER_CELL,
                        z0 = voxel.z / VOXELS_PER_CELL,
                        z1 = (voxel.z + 1) / VOXELS_PER_CELL,
                        y0 = 0,
                        y1 = voxel.y / VOXELS_PER_CELL,
                        facing = side.facing,
                    }
                end
            end
        end
    end
    return caps, sides
end

return SupportGeometry
