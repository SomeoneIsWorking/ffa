-- A stage's fire: each flame of a brazier, a torch, a hearth or a candle, burning. A flame is one upright sheet whose shape is
-- made anew every moment from noise that climbs through it, with sparks over it and a wavering glow about it. In full colour it
-- goes smoothly through the fire's own palette; in the Game Boy's shades it keeps to its four. The drawn flames that stand here
-- when the player asks for them (setting `drawn_fire`) are love/render/kit_paint.lua's.
local StageFire = {}
StageFire.__index = StageFire

-- The sheet's reach about a flame `size` high: to either side, below its foot and above its mean tip.
local ASIDE, BELOW, ABOVE = 1.1, 0.5, 1.9

local FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexTexCoord", format = "floatvec2", location = 1 },
    { name = "VertexColor", format = "floatvec4", location = 2 },
}

-- VertexTexCoord is the flame's own plane: across in half widths of its foot, up in heights. VertexColor is: a number of its own,
-- its height in cells, its half width in cells.
local VERTEX = [[
#ifdef VERTEX
extern mat4 authored_projection;
varying vec2 plane;
varying vec4 flame;
vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    plane = VertexTexCoord.xy;
    flame = VertexColor;
    return authored_projection * vec4(vertex_position.xyz, 1.0);
}
#endif
]]

local PIXEL = [[
#ifdef PIXEL
extern vec4 ramp[4];
extern float time;
extern float stepped;
extern float solid;
varying vec2 plane;
varying vec4 flame;

float hash(vec2 p)
{
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float noise(vec2 p)
{
    vec2 cell = floor(p), in_cell = fract(p);
    in_cell = in_cell * in_cell * (3.0 - 2.0 * in_cell);
    return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), in_cell.x),
        mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), in_cell.x), in_cell.y);
}

float billows(vec2 p)
{
    return noise(p) * 0.55 + noise(p * 2.1 + 17.0) * 0.3 + noise(p * 4.3 + 41.0) * 0.15;
}

// How hot the flame is at a point: 0 at its edge, about 1 in its heart.
float heat(vec2 at, float seed, float rough)
{
    float up = max(at.y, 0.0);
    // A slow sway of the whole tongue and quicker curls that grow toward the tip.
    float sway = (noise(vec2(time * 1.3, seed * 7.0)) - 0.5) * 0.9 * up;
    float curl = (billows(vec2(at.x * 0.9 + seed, up * 2.4 - time * 2.6)) - 0.5) * 2.2 * rough * smoothstep(0.05, 0.9, up);
    float across = at.x - sway - curl;
    float tall = 0.86 + 0.3 * noise(vec2(time * 3.1, seed * 13.0));
    float h = at.y / tall;
    // The outline: round at the foot, fullest low down, drawn out to the tip.
    float wide = sqrt(clamp((h + 0.12) / 0.3, 0.0, 1.0)) * pow(clamp(1.0 - h, 0.0, 1.0), 0.75) * 1.05;
    float body = wide - abs(across);
    // Tongues tear loose where the climbing noise is thin.
    float torn = billows(vec2(at.x * 1.5 + seed * 3.0, up * 2.9 - time * 3.7));
    body -= rough * (1.0 - smoothstep(0.25, 0.6, torn)) * smoothstep(0.25, 1.0, h) * 0.75;
    return body * (1.25 - 0.45 * clamp(h, 0.0, 1.0));
}

// Sparks let go of the fire one after the other, climb, drift and go out.
float sparks(vec2 at, float seed, vec2 cells)
{
    float shine = 0.0;
    for (int index = 0; index < 4; index++) {
        float own = seed * 5.0 + float(index) * 3.7;
        float turn = time * (0.45 + 0.2 * hash(vec2(own, 1.0))) + hash(vec2(own, 2.0));
        float age = fract(turn), life = floor(turn);
        float start = (hash(vec2(own, life)) - 0.5) * 0.9;
        vec2 place = vec2(start + sin(age * 7.0 + own) * 0.3 * age, 0.35 + age * 1.45);
        // As tall on screen as it is wide: the camera looks down on the sheet.
        vec2 off = (at - place) * cells * vec2(1.0, 0.53);
        shine = max(shine, (1.0 - smoothstep(0.008, 0.02, length(off))) * (1.0 - age * age));
    }
    return shine;
}

vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    float seed = flame.r * 37.0;
    // A candle burns quietly, a brazier roars.
    float rough = clamp((flame.g - 0.15) / 0.6, 0.12, 1.0);
    float hot = heat(plane, seed, rough);
    float spark = rough > 0.45 ? sparks(plane, seed, vec2(flame.b, flame.g)) : 0.0;
    if (stepped > 0.5) {
        float shade = hot > 0.42 ? 0.0 : hot > 0.2 ? 1.0 : hot > 0.06 ? 2.0 : 3.0;
        if (hot <= 0.0) { if (spark < 0.5) discard; shade = 0.0; }
        return vec4(ramp[int(shade)].rgb, 1.0);
    }
    if (solid > 0.5) {
        if (hot < 0.12) discard;
        return vec4(1.0);
    }
    vec3 deep = mix(ramp[3].rgb, ramp[2].rgb, 0.75);
    vec3 fire = mix(deep, ramp[2].rgb * 1.12, smoothstep(0.02, 0.14, hot));
    fire = mix(fire, ramp[1].rgb, smoothstep(0.14, 0.42, hot));
    fire = mix(fire, ramp[0].rgb, smoothstep(0.46, 0.85, hot));
    float cover = smoothstep(0.0, 0.13, hot);
    // The light it throws into the air, wavering with it.
    float breath = 0.8 + 0.35 * noise(vec2(time * 4.3, seed));
    vec2 from_heart = vec2(plane.x * flame.b, (plane.y - 0.38) * flame.g * 0.53) / (flame.g * 0.58);
    float glow = pow(clamp(1.0 - length(from_heart), 0.0, 1.0), 2.0) * 0.38 * breath;
    vec3 light = ramp[2].rgb * glow * (1.0 - cover) + ramp[1].rgb * spark * (1.0 - cover);
    // Premultiplied: the flame covers what is behind it, its glow is added.
    return vec4(fire * cover + light, cover);
}
#endif
]]

-- The meshes' vertices for `flames`, each { x, y, z, height, half width } with its foot at x, y, z.
function StageFire.vertices(flames)
    local vertices = {}
    for _, flame in ipairs(flames) do
        local x, y, z, high, half = flame[1], flame[2], flame[3], flame[4], flame[5]
        local own = (x * 0.377 + z * 0.619 + y * 0.211) % 1
        local side, low, top = math.max(half * 2, high * ASIDE * 0.6), -high * BELOW, high * ABOVE
        local function corner(across, up)
            vertices[#vertices + 1] = { x + across, y + up, z, across / half, up / high, own, high, half, 1 }
        end
        corner(-side, low); corner(side, low); corner(side, top)
        corner(-side, low); corner(side, top); corner(-side, top)
    end
    return vertices
end

function StageFire.mesh(flames)
    return flames[1] and love.graphics.newMesh(FORMAT, StageFire.vertices(flames), "triangles", "static") or nil
end

function StageFire.new()
    return setmetatable({ shader = love.graphics.newShader(VERTEX .. PIXEL) }, StageFire)
end

-- `colors` is the fire's ramp resolved through the scene's shade table; `stepped` keeps to its four colours. Drawn after all that
-- is solid: the flames first, then their depth, so that whoever stands behind one is hidden by it.
function StageFire:draw(meshes, projection, colors, time, stepped)
    local shader = self.shader
    shader:send("authored_projection", projection.matrix)
    shader:send("ramp", colors[1], colors[2], colors[3], colors[4])
    shader:send("time", time % 3600)
    shader:send("stepped", stepped and 1 or 0)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(shader)
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.setDepthMode("less", false)
    shader:send("solid", 0)
    for _, mesh in ipairs(meshes) do love.graphics.draw(mesh) end
    love.graphics.setColorMask(false, false, false, false)
    love.graphics.setDepthMode("less", true)
    shader:send("solid", 1)
    for _, mesh in ipairs(meshes) do love.graphics.draw(mesh) end
    love.graphics.setColorMask()
    love.graphics.setBlendMode("alpha")
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function StageFire:release() self.shader:release() end

return StageFire
