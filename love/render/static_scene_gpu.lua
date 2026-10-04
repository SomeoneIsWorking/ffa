local TerrainGeometry = require("love.render.terrain_geometry")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local TerrainArtGpu = require("love.render.terrain_art_gpu")
local PropGeometry = require("love.render.prop_geometry")
local MeshGeometry = require("love.render.mesh_geometry")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local StaticSceneGpu = {}
StaticSceneGpu.__index = StaticSceneGpu

function StaticSceneGpu.new(world, props, art)
    local terrain = TerrainGeometry.build(world, art == nil)
    local prop_geometry = PropGeometry.build(props)
    local vertices = terrain.vertices
    for _, vertex in ipairs(prop_geometry.vertices) do
        vertices[#vertices + 1] = vertex
    end
    local mesh = #vertices > 0 and love.graphics.newMesh(WorldMeshGpu.vertex_format(),
        vertices, "triangles", "static") or nil
    local program = mesh and WorldMeshGpu.new() or nil
    local art_geometry = art and TerrainArtGeometry.build(world, art)
    local art_gpu = art_geometry and TerrainArtGpu.new(art_geometry)
    return setmetatable({ mesh = mesh, program = program, art_gpu = art_gpu,
        depth_extent = MeshGeometry.depth_extent(vertices, art_geometry and art_geometry.vertices),
        face_count = terrain.face_count
            + prop_geometry.face_count + (art_geometry and art_geometry.face_count or 0) }, StaticSceneGpu)
end

-- `background_colors` is the BG surface's shade-resolved colour table for this frame; the authored
-- 3D mesh below has no source colour number, so the register has no claim on it.
function StaticSceneGpu:draw(projection, background_colors)
    if self.art_gpu then self.art_gpu:draw(projection, background_colors) end
    if self.mesh then self.program:draw(self.mesh, projection, { x = 0, y = 0, z = 0 }, "less") end
end

function StaticSceneGpu:release()
    if self.art_gpu then self.art_gpu:release() end
    if self.mesh then self.mesh:release() end
    if self.program then self.program:release() end
end

return StaticSceneGpu
