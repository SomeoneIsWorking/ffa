local MeshGeometry = {}

local function vertex(position, color)
    return { position[1], position[2], position[3],
        color[1], color[2], color[3], color[4] }
end

function MeshGeometry.quad(vertices, a, b, c, d, color)
    vertices[#vertices + 1] = vertex(a, color)
    vertices[#vertices + 1] = vertex(b, color)
    vertices[#vertices + 1] = vertex(c, color)
    vertices[#vertices + 1] = vertex(a, color)
    vertices[#vertices + 1] = vertex(c, color)
    vertices[#vertices + 1] = vertex(d, color)
end

function MeshGeometry.depth_extent(vertices, additional_vertices)
    local mins = { math.huge, math.huge, math.huge }
    local maxs = { -math.huge, -math.huge, -math.huge }
    local function include(points)
        for _, point in ipairs(points or {}) do
            for axis = 1, 3 do
                mins[axis] = math.min(mins[axis], point[axis])
                maxs[axis] = math.max(maxs[axis], point[axis])
            end
        end
    end
    include(vertices)
    include(additional_vertices)
    assert(mins[1] < math.huge, "mesh depth extent requires vertices")
    return math.max(1, maxs[1] - mins[1] + maxs[2] - mins[2] + maxs[3] - mins[3] + 1)
end

return MeshGeometry
