local TerrainGeometry = require("love.render.terrain_geometry")
local PropGeometry = require("love.render.prop_geometry")
local MeshGeometry = require("love.render.mesh_geometry")

local StaticSceneGpu = {}
StaticSceneGpu.__index = StaticSceneGpu

local LEGACY_VERTEX_FORMAT = {
    { "VertexPosition", "float", 3 },
    { "VertexColor", "byte", 4 },
}

local VERTEX_FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexColor", format = "unorm8vec4", location = 2 },
}

local SHADER = [[
extern mat4 authored_projection;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    return authored_projection * vertex_position;
}

vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    return color;
}
]]

function StaticSceneGpu.new(world, props)
    local terrain = TerrainGeometry.build(world)
    local prop_geometry = PropGeometry.build(props)
    local vertices = terrain.vertices
    for _, vertex in ipairs(prop_geometry.vertices) do
        vertices[#vertices + 1] = vertex
    end
    local format = love._version_major == 12 and VERTEX_FORMAT or LEGACY_VERTEX_FORMAT
    local mesh = love.graphics.newMesh(format, vertices, "triangles", "static")
    local shader = love.graphics.newShader(SHADER)
    return setmetatable({ mesh = mesh, shader = shader,
        depth_extent = MeshGeometry.depth_extent(vertices),
        face_count = terrain.face_count + prop_geometry.face_count }, StaticSceneGpu)
end

function StaticSceneGpu:draw(projection)
    self.shader:send("authored_projection", projection.matrix)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode("less", true)
    love.graphics.setShader(self.shader)
    love.graphics.draw(self.mesh)
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function StaticSceneGpu:release()
    self.mesh:release()
    self.shader:release()
end

return StaticSceneGpu
