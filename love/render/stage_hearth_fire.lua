-- The fire of a hearth: logs burning in a body of flame. The picture looks through one upright sheet, before the logs, into a room
-- of its own behind it: each point follows the camera's line of sight through a cloud of heat that climbs and tears, round the logs
-- and over them, until it meets a log. The logs are round, and lit by the flames about them. Other fires are love/render/stage_fire.lua's.
local StageHearthFire = {}
StageHearthFire.__index = StageHearthFire

-- The sheet, about the middle of the logs on the hearth's floor: to either side, up, and before them.
local ASIDE, UP, BEFORE = 0.54, 1.2, 0.26

local FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexColor", format = "floatvec4", location = 2 },
}

-- VertexColor is the place seen from the logs' middle, and a number of the hearth's own.
local VERTEX = [[
#ifdef VERTEX
extern mat4 authored_projection;
varying vec4 inside;
vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    inside = VertexColor;
    return authored_projection * vec4(vertex_position.xyz, 1.0);
}
#endif
]]

local PIXEL = [[
#ifdef PIXEL
extern vec4 ramp[4];
extern vec3 sight;
extern float time;
extern float stepped;
varying vec4 inside;

const int STEPS = 44;
// The hearth's back, and how far its floor comes forward to the stone before it.
const float BACK = -0.34, SILL = 0.104;
const float NOTHING = 1000.0;

float hash(vec3 p)
{
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

float noise(vec3 p)
{
    vec3 cell = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    vec2 e = vec2(0.0, 1.0);
    return mix(mix(mix(hash(cell), hash(cell + e.yxx), f.x), mix(hash(cell + e.xyx), hash(cell + e.yyx), f.x), f.y),
        mix(mix(hash(cell + e.xxy), hash(cell + e.yxy), f.x), mix(hash(cell + e.xyy), hash(cell + e.yyy), f.x), f.y), f.z);
}

// How hot it is at a place: 0 where the flame ends.
float heat(vec3 p)
{
    float seed = inside.w * 40.0;
    float up = p.y / 0.92;
    float climb = time * 2.3;
    // The draught bends the tongues more the higher they are.
    vec2 bend = vec2(noise(vec3(p.x * 3.5 + seed, p.y * 3.0 - climb * 0.8, p.z * 3.5)), noise(vec3(p.x * 3.5, p.y * 3.0 - climb * 0.8, p.z * 3.5 + seed + 9.0))) - 0.5;
    p.xz += bend * 0.42 * max(up, 0.0);
    float away = length(vec2(p.x / 0.5, (p.z - 0.03) / 0.29)) / (1.0 - 0.4 * clamp(up, 0.0, 1.0));
    float round_edge = 1.0 - smoothstep(0.4, 1.0, away);
    float stand = noise(vec3(p.x * 7.0 + seed, time * 1.3, p.z * 7.0));
    float curls = noise(vec3(p.x * 12.0, p.y * 3.6 - climb * 1.7, p.z * 12.0 + seed)) * 0.65 + noise(vec3(p.x * 17.0 + seed, p.y * 9.0 - climb * 3.0, p.z * 17.0)) * 0.35;
    // It tears more the higher it climbs, and no scrap burns outside the body.
    return round_edge * (0.38 + 0.75 * stand) - up - max(0.6 - curls, -0.1) * (0.55 + 1.95 * smoothstep(0.0, 0.55, up))
        - 0.5 * (1.0 - smoothstep(0.0, 0.3, round_edge));
}

// The three logs, two on the hearth and one across them: their ends and thickness.
void log_ends(int index, out vec3 a, out vec3 b, out float thick)
{
    if (index == 0) { a = vec3(-0.34, 0.07, 0.09); b = vec3(0.31, 0.075, 0.12); thick = 0.072; }
    else if (index == 1) { a = vec3(-0.3, 0.075, -0.09); b = vec3(0.34, 0.08, -0.06); thick = 0.078; }
    else { a = vec3(-0.27, 0.19, 0.09); b = vec3(0.27, 0.23, -0.09); thick = 0.066; }
}

// Distance to the nearest log; `bark` tells how far along it, how far round it, and which.
float logs(vec3 p, out vec3 bark)
{
    float nearest = NOTHING;
    for (int index = 0; index < 3; index++) {
        vec3 a, b; float thick;
        log_ends(index, a, b, thick);
        vec3 axis = b - a;
        float along = dot(p - a, axis) / dot(axis, axis), held = clamp(along, 0.0, 1.0);
        vec3 off = p - a - axis * held;
        float round_it = atan(off.y, off.z);
        float side = length(p - a - axis * along) - thick * (0.94 + 0.1 * noise(vec3(along * 9.0, round_it * 1.6, float(index) * 7.0)));
        // Sawn flat at the ends.
        float far = max(side, (abs(along - 0.5) - 0.5) * length(axis));
        if (far < nearest) { nearest = far; bark = vec3(along, round_it, float(index)); }
    }
    return nearest;
}

vec3 colour_of(float hot)
{
    vec3 fire = mix(mix(ramp[3].rgb, ramp[2].rgb, 0.8), ramp[2].rgb * 1.15, smoothstep(0.0, 0.12, hot));
    fire = mix(fire, ramp[1].rgb, smoothstep(0.13, 0.46, hot));
    return mix(fire, ramp[0].rgb, smoothstep(0.38, 0.75, hot));
}

vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    vec3 from = inside.xyz;
    // As far as the hearth's floor, or its back.
    float reach = min(from.y / max(-sight.y, 0.01), (from.z - BACK) / max(-sight.z, 0.01));
    // Where the line of sight meets a log.
    vec3 bark = vec3(0.0);
    float to_log = NOTHING, walked = 0.0;
    for (int index = 0; index < 28; index++) {
        float far = logs(from + sight * walked, bark);
        if (far < 0.003) { to_log = walked; break; }
        walked += far * 0.9;
        if (walked > reach) break;
    }
    float ahead = min(reach, to_log);
    // Through the flames: each step's fire lies over what is behind it.
    vec3 seen = vec3(0.0);
    float open = 1.0, hottest = 0.0, stride = reach / float(STEPS);
    float start = hash(vec3(floor(screen_coords), 1.0));
    for (int index = 0; index < STEPS; index++) {
        float at = (float(index) + start) * stride;
        if (at > ahead || open < 0.03) break;
        vec3 place = from + sight * at;
        float hot = heat(place);
        if (hot > 0.0) {
            float cover = 1.0 - exp(-smoothstep(0.0, 0.16, hot) * stride * 21.0);
            seen += open * cover * colour_of(hot * 1.15 + 0.15 * (0.4 - place.y) * smoothstep(0.03, 0.2, hot));
            hottest += open * cover * hot;
            open *= 1.0 - cover;
        }
    }
    float breath = 0.75 + 0.5 * noise(vec3(time * 3.7, inside.w * 9.0, 4.0));
    bool wood = to_log < reach;
    float veil = 1.0 - open;
    float lit = 0.0, ember = 0.0;
    if (wood) {
        vec3 at = from + sight * to_log, unused;
        float here = logs(at, unused);
        vec2 e = vec2(0.014, 0.0);
        vec3 facing = normalize(vec3(logs(at + e.xyy, unused), logs(at + e.yxy, unused), logs(at + e.yyx, unused)) - here);
        // The light of the flames round the log, near and a little farther, on the side that faces them.
        lit = 0.3 + 0.25 * max(facing.z, 0.0);
        for (int index = 1; index <= 3; index++) lit += 0.6 * smoothstep(-0.05, 0.4, heat(at + facing * 0.055 * float(index))) / float(index);
        // The fire's heart stands above the middle of the logs.
        vec3 to_heart = vec3(0.0, 0.42, 0.02) - at;
        lit += 0.55 * max(dot(facing, normalize(to_heart)), 0.0) / (1.0 + 5.0 * dot(to_heart, to_heart));
        lit *= breath;
        float grain = noise(vec3(bark.x * 7.0, bark.y * 6.0, bark.z * 5.0)) * 0.6 + noise(vec3(bark.x * 34.0, bark.y * 3.0, bark.z)) * 0.4;
        // Cracks glow from inside, most where the fire sits on them.
        float crack = 1.0 - smoothstep(0.0, 0.06, abs(noise(vec3(bark.x * 7.0, bark.y * 1.7, bark.z * 3.0 + 2.0)) - 0.5));
        crack *= smoothstep(0.35, 0.65, noise(vec3(bark.x * 6.0 + 20.0, bark.y * 1.5, bark.z * 4.0)));
        ember = crack * (0.45 + 0.55 * noise(vec3(bark.x * 5.0, time * 0.9, bark.z)));
        vec3 skin = mix(vec3(0.10, 0.06, 0.045), vec3(0.42, 0.25, 0.15), grain);
        vec3 shone = skin * mix(ramp[2].rgb, ramp[1].rgb, 0.45) * lit * 2.3 + mix(ramp[2].rgb, ramp[1].rgb, ember * 0.6) * ember * 0.9;
        seen += open * shone;
        open = 0.0;
    }
    vec3 end = from + sight * reach;
    bool floored = end.y < 0.01;
    if (!wood && (!floored || end.z < SILL) && stepped < 0.5) {
        // The hearth's own bricks, sooty and lit by the fire.
        vec2 wall = floored ? vec2(end.x / 0.24, end.z / 0.13) : vec2(end.x / 0.24, end.y / 0.13);
        wall.x += 0.5 * mod(floor(wall.y), 2.0);
        vec2 joint = min(fract(wall), 1.0 - fract(wall)) * vec2(0.24, 0.13);
        float brick = smoothstep(0.004, 0.012, min(joint.x, joint.y)) * (0.75 + 0.35 * hash(vec3(floor(wall), 5.0)));
        vec3 to_fire = end - vec3(0.0, 0.3, 0.0);
        float near = breath / (1.0 + 9.0 * dot(to_fire, to_fire));
        seen += open * vec3(0.30, 0.19, 0.14) * (0.25 + 0.75 * brick) * (0.12 + 2.2 * near * ramp[2].rgb);
        open = 0.0;
    }
    float cover = 1.0 - open;
    if (stepped > 0.5) {
        if (cover < 0.35) discard;
        // Four shades: the wood dark behind thin flame, the flame lighter the hotter it is.
        float shine = hottest * (wood ? smoothstep(0.25, 0.8, veil) : 1.0) + (wood ? ember * 0.16 : 0.0);
        int shade = shine > 0.27 ? 0 : shine > 0.13 ? 1 : shine > 0.05 ? 2 : 3;
        return vec4(ramp[shade].rgb, 1.0);
    }
    // Its light on the stone before it.
    float glow = 0.4 * breath * clamp(1.0 - length(vec2(end.x / 0.6, (end.z - 0.05) / 0.4)), 0.0, 1.0);
    return vec4(seen + open * ramp[2].rgb * glow, cover);
}
#endif
]]

-- One mesh for `hearths`, each { x, y, z }: the middle of its logs on the floor.
function StageHearthFire.mesh(hearths)
    if not hearths[1] then return nil end
    local vertices = {}
    for _, hearth in ipairs(hearths) do
        local own = (hearth[1] * 0.377 + hearth[3] * 0.619) % 1
        for _, corner in ipairs({ { -1, 0 }, { 1, 0 }, { 1, 1 }, { -1, 0 }, { 1, 1 }, { -1, 1 } }) do
            local x, y = corner[1] * ASIDE, corner[2] * UP
            vertices[#vertices + 1] = { hearth[1] + x, hearth[2] + y, hearth[3] + BEFORE, x, y, BEFORE, own }
        end
    end
    return love.graphics.newMesh(FORMAT, vertices, "triangles", "static")
end

function StageHearthFire.new()
    return setmetatable({ shader = love.graphics.newShader(VERTEX .. PIXEL) }, StageHearthFire)
end

-- As love/render/stage_fire.lua's.
function StageHearthFire:draw(meshes, projection, colors, time, stepped)
    local shader, toward = self.shader, projection.toward
    shader:send("authored_projection", projection.matrix)
    shader:send("ramp", colors[1], colors[2], colors[3], colors[4])
    shader:send("sight", { -toward[1], -toward[2], -toward[3] })
    shader:send("time", time % 3600)
    shader:send("stepped", stepped and 1 or 0)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(shader)
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.setDepthMode("less", false)
    for _, mesh in ipairs(meshes) do love.graphics.draw(mesh) end
    love.graphics.setBlendMode("alpha")
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function StageHearthFire:release() self.shader:release() end

return StageHearthFire
