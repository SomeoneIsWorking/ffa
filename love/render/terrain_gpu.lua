local TerrainGeometry = require("love.render.terrain_geometry")

local TerrainGpu = {}
TerrainGpu.__index = TerrainGpu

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

function TerrainGpu.new(world)
    local geometry = TerrainGeometry.build(world)
    local format = love._version_major == 12 and VERTEX_FORMAT or LEGACY_VERTEX_FORMAT
    local mesh = love.graphics.newMesh(format, geometry.vertices, "triangles", "static")
    local shader = love.graphics.newShader(SHADER)
    return setmetatable({ mesh = mesh, shader = shader,
        depth_extent = geometry.depth_extent, face_count = geometry.face_count }, TerrainGpu)
end

function TerrainGpu:draw(projection)
    self.shader:send("authored_projection", projection.matrix)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode("less", true)
    love.graphics.setShader(self.shader)
    love.graphics.draw(self.mesh)
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function TerrainGpu:release()
    self.mesh:release()
    self.shader:release()
end

return TerrainGpu
