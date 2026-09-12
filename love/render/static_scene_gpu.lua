local TerrainGeometry = require("love.render.terrain_geometry")
local PropGeometry = require("love.render.prop_geometry")
local MeshGeometry = require("love.render.mesh_geometry")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local StaticSceneGpu = {}
StaticSceneGpu.__index = StaticSceneGpu

function StaticSceneGpu.new(world, props)
    local terrain = TerrainGeometry.build(world)
    local prop_geometry = PropGeometry.build(props)
    local vertices = terrain.vertices
    for _, vertex in ipairs(prop_geometry.vertices) do
        vertices[#vertices + 1] = vertex
    end
    local mesh = love.graphics.newMesh(WorldMeshGpu.vertex_format(), vertices, "triangles", "static")
    local program = WorldMeshGpu.new()
    return setmetatable({ mesh = mesh, program = program,
        depth_extent = MeshGeometry.depth_extent(vertices),
        face_count = terrain.face_count + prop_geometry.face_count }, StaticSceneGpu)
end

function StaticSceneGpu:draw(projection)
    self.program:draw(self.mesh, projection, { x = 0, y = 0, z = 0 }, "less")
end

function StaticSceneGpu:release()
    self.mesh:release()
    self.program:release()
end

return StaticSceneGpu
