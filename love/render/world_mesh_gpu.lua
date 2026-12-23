local WorldMeshGpu = {}
WorldMeshGpu.__index = WorldMeshGpu

local LEGACY_VERTEX_FORMAT = {
    { "VertexPosition", "float", 3 },
    { "VertexColor", "byte", 4 },
}

local LEGACY_TEXTURED_FORMAT = {
    { "VertexPosition", "float", 3 },
    { "VertexTexCoord", "float", 2 },
    { "VertexColor", "byte", 4 },
}

local VERTEX_FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexColor", format = "unorm8vec4", location = 2 },
}

local TEXTURED_FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexTexCoord", format = "floatvec2", location = 1 },
    { name = "VertexColor", format = "unorm8vec4", location = 2 },
}

local SHADER_POSITION = [[
extern mat4 authored_projection;
extern vec3 authored_origin;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    return authored_projection * vec4(vertex_position.xyz + authored_origin, 1.0);
}
]]

-- The hand-designed places' vertices: alpha is 1 less how far the wind moves the vertex.
local SWAYING_POSITION = [[
#ifdef VERTEX
extern mat4 authored_projection;
extern vec3 authored_origin;
extern float wind_time;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    vec3 at = vertex_position.xyz + authored_origin;
    float sway = 1.0 - VertexColor.a;
    float gust = 0.6 + 0.4 * sin(wind_time * 0.37 + at.x * 0.21);
    at.x += sway * gust * 0.22 * sin(wind_time * 1.9 + at.x * 0.9 + at.z * 0.6);
    at.y -= sway * gust * 0.05 * sin(wind_time * 2.3 + at.x * 1.7);
    return authored_projection * vec4(at, 1.0);
}
#endif
]]

local COLOR_EFFECT = [[
vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    return color;
}
]]

local TEXTURED_EFFECT = [[
#ifdef PIXEL
extern float opaque;
vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    vec4 texel = Texel(texture, texture_coords);
    if (texel.a < 0.5) discard;
    return vec4(texel.rgb * color.rgb, texel.a * max(color.a, opaque));
}
#endif
]]

function WorldMeshGpu.vertex_format(textured)
    if love._version_major == 12 then return textured and TEXTURED_FORMAT or VERTEX_FORMAT end
    return textured and LEGACY_TEXTURED_FORMAT or LEGACY_VERTEX_FORMAT
end

-- `swaying` moves the vertices of plants in the wind.
function WorldMeshGpu.new(textured, swaying)
    return setmetatable({ textured = textured, swaying = swaying,
        shader = love.graphics.newShader((swaying and SWAYING_POSITION or SHADER_POSITION)
        .. (textured and TEXTURED_EFFECT or COLOR_EFFECT)) }, WorldMeshGpu)
end

-- `write_depth` false draws a translucent overlay that must not hide what is drawn after it; `opacity` thins the whole mesh.
function WorldMeshGpu:draw(mesh, projection, origin, compare, write_depth, opacity)
    self.shader:send("authored_projection", projection.matrix)
    self.shader:send("authored_origin", { origin.x, origin.y, origin.z })
    if self.textured then self.shader:send("opaque", self.swaying and 1 or 0) end
    if self.swaying then self.shader:send("wind_time", love.timer.getTime()) end
    love.graphics.setColor(1, 1, 1, opacity or 1)
    love.graphics.setDepthMode(compare, write_depth ~= false)
    love.graphics.setShader(self.shader)
    love.graphics.draw(mesh)
    love.graphics.setShader()
    love.graphics.setDepthMode()
    love.graphics.setColor(1, 1, 1, 1)
end

function WorldMeshGpu:release()
    self.shader:release()
end

return WorldMeshGpu
