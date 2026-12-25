-- A fallen figure going to pieces: every pixel of its last picture lets go, white hot at first, flies off the way the blow drove it,
-- drops, lies on the ground a moment and is gone. The pieces are FFA's own pixels.
local Projection = require("love.render.projection")
local Shaders = require("love.render.shaders")
local SpriteGeometry = require("love.render.sprite_geometry")
local StatusPalette = require("love.render.status_palette")

local Shatter = {}
Shatter.__index = Shatter

local FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexTexCoord", format = "floatvec2", location = 1 },
    { name = "VertexColor", format = "unorm8vec4", location = 2 },
}

-- VertexPosition is a piece's middle from the figure's feet, VertexTexCoord its corner from there.
local VERTEX = [[
#ifdef VERTEX
extern mat4 authored_projection;
extern vec3 authored_origin;
extern vec3 blown;
extern float age;
varying float hot;

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    vec3 at = vertex_position.xyz;
    float one = hash(at.xy * 7.1), two = hash(at.xy * 3.7 + 5.0), three = hash(at.xy * 5.3 + 9.0);
    float flown = max(age - 0.05 - 0.1 * one, 0.0);
    vec3 speed = vec3((at.x * 2.6) + (one - 0.5) * 2.4, 2.2 + 3.4 * two, (three - 0.5) * 2.6) + blown * (1.2 + 1.6 * three);
    at += speed * flown * (1.0 - 0.25 * flown);
    at.y -= 7.5 * flown * flown;
    // It lands and lies.
    at.y = max(at.y, 0.03 + 0.05 * two);
    float left = 1.0 - smoothstep(0.35 + 0.25 * two, 0.6 + 0.3 * two, age);
    float swell = 1.0 + 0.35 * smoothstep(0.0, 0.1, flown);
    hot = 1.0 - smoothstep(0.04, 0.24 + 0.1 * two, age);
    at.xy += VertexTexCoord.xy * left * swell;
    return authored_projection * vec4(at + authored_origin, 1.0);
}
#endif
]]
local PIXEL = [[
#ifdef PIXEL
extern vec3 glare;
varying float hot;
vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    return vec4(mix(color.rgb, glare, hot), 1.0);
}
#endif
]]

local SOURCE = Shaders.later(VERTEX .. PIXEL)
function Shatter.new()
    return setmetatable({ shader = Shaders.of(SOURCE), meshes = setmetatable({}, { __mode = "k" }) }, Shatter)
end

local CORNERS = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, -1 }, { 1, 1 }, { -1, 1 } }
local HALF = 1 / 32
local function mesh_of(self, event, colors)
    local kept = self.meshes[event]
    if kept and kept.colors == colors then return kept.mesh end
    if kept then kept.mesh:release() end
    local vertices = {}
    SpriteGeometry.each_pixel(event.pose, function(x, y, number)
        local color = assert(StatusPalette.resolve(colors, number))
        for _, corner in ipairs(CORNERS) do
            vertices[#vertices + 1] = { (x - 7.5) / 16, (15.5 - y) / 16 * Projection.UPRIGHT, 0, corner[1] * HALF, corner[2] * HALF * Projection.UPRIGHT,
                color[1], color[2], color[3], 1 }
        end
    end)
    local mesh = #vertices > 0 and love.graphics.newMesh(FORMAT, vertices, "triangles", "static") or nil
    if mesh then self.meshes[event] = { mesh = mesh, colors = colors } end
    return mesh
end

-- `age` in seconds; `glare` is the lightest colour there is.
function Shatter:draw(event, colors, anchor, age, projection, glare)
    local mesh = event.pose and mesh_of(self, event, colors)
    if not mesh then return end
    local shader = self.shader
    shader:send("authored_projection", projection.matrix)
    shader:send("authored_origin", { anchor.x, anchor.y, anchor.z })
    shader:send("blown", { event.way[1], 0, event.way[2] })
    shader:send("age", age)
    shader:send("glare", { glare[1], glare[2], glare[3] })
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(shader)
    love.graphics.setDepthMode("lequal", true)
    love.graphics.draw(mesh)
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function Shatter:release()
    for event, kept in pairs(self.meshes) do kept.mesh:release() self.meshes[event] = nil end
end

return Shatter
