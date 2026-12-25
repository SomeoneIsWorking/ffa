local Shaders = require("love.render.shaders")
local SunShadow = require("love.render.sun_shadow")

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
varying vec3 stands_at;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    vec3 at = vertex_position.xyz + authored_origin;
    float sway = 1.0 - VertexColor.a;
    // The first and second of two pictures that take turns, by sways of 1 and 251/255.
    if (sway > 0.98) {
        float turn = sway > 0.995 ? 0.0 : 1.0;
        if (mod(floor(wind_time * 3.0), 2.0) != turn) at.y -= 1000.0;
        sway = 0.0;
    }
    float gust = 0.6 + 0.4 * sin(wind_time * 0.37 + at.x * 0.21);
    at.x += sway * gust * 0.22 * sin(wind_time * 1.9 + at.x * 0.9 + at.z * 0.6);
    at.y -= sway * gust * 0.05 * sin(wind_time * 2.3 + at.x * 1.7);
    stands_at = at;
    return authored_projection * vec4(at, 1.0);
}
#endif
]]

-- A figure's sheet stands up to the camera, taller than the figure is, so a point's light is asked for
-- at its true height, and a little toward the sun, so that its own shadow does not fall on it.
local FIGURE_POSITION = [[
#ifdef VERTEX
extern mat4 authored_projection;
extern vec3 authored_origin;
varying vec3 stands_at;

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    stands_at = authored_origin + vec3(vertex_position.x * 0.3, vertex_position.y * 0.6, 0.0);
    return authored_projection * vec4(vertex_position.xyz + authored_origin, 1.0);
}
#endif
]]

local COLOR_EFFECT = [[
vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    return color;
}
]]

local FIGURE_EFFECT = "#ifdef PIXEL\n" .. SunShadow.GLSL .. [[
varying vec3 stands_at;
vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    return vec4(color.rgb * mix(sun_shade, vec3(1.0), sun_reaches(stands_at + sun_toward * 0.5)), color.a);
}
#endif
]]

local SUNLIT_EFFECT = "#ifdef PIXEL\n" .. SunShadow.GLSL .. [[
varying vec3 stands_at;
extern float opaque;
vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    vec3 normal = faces(stands_at);
    vec4 texel = Texel(texture, texture_coords);
    if (texel.a < 0.5) discard;
    return vec4(texel.rgb * color.rgb * sunlight(stands_at, normal), texel.a * max(color.a, opaque));
}
#endif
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

-- `swaying` moves the vertices of plants in the wind; `sunlit` lights what is drawn by love/render/sun_shadow.lua.
local function source(textured, swaying, sunlit)
    local place = swaying and SWAYING_POSITION or sunlit and FIGURE_POSITION or SHADER_POSITION
    return place .. (sunlit and (textured and SUNLIT_EFFECT or FIGURE_EFFECT) or textured and TEXTURED_EFFECT or COLOR_EFFECT)
end
Shaders.later(source(true, true, true))
Shaders.later(source(true, true))
Shaders.later(source(false, false, true))
Shaders.later(source())

function WorldMeshGpu.new(textured, swaying, sunlit)
    return setmetatable({ textured = textured, swaying = swaying, sunlit = sunlit, shader = Shaders.of(source(textured, swaying, sunlit)) }, WorldMeshGpu)
end

-- The sun a sunlit program draws under from here on; `matrix` is the sun's for this view's land.
function WorldMeshGpu:light(sun, matrix)
    sun:send(self.shader, matrix)
end

-- What is drawn between `begin` and `finish` stands at one origin in one view. `write_depth` false draws a translucent overlay that
-- must not hide what is drawn after it.
function WorldMeshGpu:begin(projection, origin, compare, write_depth)
    self.shader:send("authored_projection", projection.matrix)
    self.shader:send("authored_origin", { origin.x, origin.y, origin.z })
    if self.textured then self.shader:send("opaque", self.swaying and 1 or 0) end
    if self.swaying then self.shader:send("wind_time", love.timer.getTime()) end
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode(compare, write_depth ~= false)
    love.graphics.setShader(self.shader)
end

function WorldMeshGpu:finish()
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function WorldMeshGpu:draw(mesh, projection, origin, compare, write_depth)
    self:begin(projection, origin, compare, write_depth)
    love.graphics.draw(mesh)
    self:finish()
end

return WorldMeshGpu
