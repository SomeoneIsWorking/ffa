-- Hand-woven props as voxel faces. `paint(entry, voxel, column_x, column_z, top)` colours a face
-- (love/render/prop_paint.lua); without one, the model's literal colours are drawn.
local MeshGeometry = require("love.render.mesh_geometry")

local PropGeometry = {}
local VOXEL_SIZE = 1 / 16

local FACES = {
    { dx = -1, dy = 0, dz = 0, corners = { 4, 1, 5, 8 } }, -- west
    { dx = 1, dy = 0, dz = 0, corners = { 2, 3, 7, 6 } }, -- east
    { dx = 0, dy = 1, dz = 0, corners = { 2, 1, 5, 6 } }, -- north in VOX space
    { dx = 0, dy = -1, dz = 0, corners = { 4, 3, 7, 8 } }, -- south in VOX space
    { dx = 0, dy = 0, dz = -1, corners = { 1, 2, 3, 4 } }, -- bottom
    { dx = 0, dy = 0, dz = 1, corners = { 8, 7, 6, 5 }, top = true },
}

local function key(x, y, z)
    return string.format("%d,%d,%d", x, y, z)
end

-- The world x and z of a voxel's column's minimum corner.
function PropGeometry.column(model, anchor, voxel)
    return anchor.x - model.size.x * VOXEL_SIZE * 0.5 + voxel.x * VOXEL_SIZE,
        anchor.z - model.size.y * VOXEL_SIZE * 0.5 + (model.size.y - 1 - voxel.y) * VOXEL_SIZE
end

local function corners(model, anchor, voxel)
    local x0, z0 = PropGeometry.column(model, anchor, voxel)
    local y0 = anchor.y + voxel.z * VOXEL_SIZE
    local x1, y1, z1 = x0 + VOXEL_SIZE, y0 + VOXEL_SIZE, z0 + VOXEL_SIZE
    return {
        { x0, y0, z0 }, { x1, y0, z0 }, { x1, y0, z1 }, { x0, y0, z1 },
        { x0, y1, z0 }, { x1, y1, z0 }, { x1, y1, z1 }, { x0, y1, z1 },
    }, x0, z0
end

function PropGeometry.build(props, paint)
    local vertices = {}
    for _, entry in ipairs(props or {}) do
        local model = entry.model
        for _, voxel in ipairs(model.voxels) do
            local points, column_x, column_z = corners(model, entry.position, voxel)
            for _, face in ipairs(FACES) do
                if not model.occupancy[key(voxel.x + face.dx, voxel.y + face.dy, voxel.z + face.dz)] then
                    local color
                    if paint then
                        color = paint(entry, voxel, column_x, column_z, face.top == true)
                    else
                        color = assert(model.palette[voxel.color], "authored voxel palette index is missing")
                    end
                    local c = face.corners
                    MeshGeometry.quad(vertices, points[c[1]], points[c[2]], points[c[3]], points[c[4]], color)
                end
            end
        end
    end
    return { vertices = vertices, face_count = #vertices / 6 }
end

return PropGeometry
