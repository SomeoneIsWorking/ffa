-- The spells as light: a charge gathering in the hand, the flying spell with what it leaves in the air, its impact, and the glow it
-- casts on the ground. Everything is a sheet that faces the camera, painted by one program and drawn in one go; love/app/spell_sparks.lua
-- says what flies and how old it is. In the Game Boy's shades each keeps to its four, without a glow. FFA's own pictures stand here
-- when the player asks for them (setting `drawn_spells`); Mute's and Sleep's always do, for they are figures, in their own colours.
local Projection = require("love.render.projection")
local Shaders = require("love.render.shaders")

local SpellLight = {}
SpellLight.__index = SpellLight

SpellLight.NAMES = { "cure", "heal", "mute", "sleep", "fire", "ice", "lightning", "nuke" }
local CURE, HEAL, MUTE, SLEEP, FIRE, ICE, LIGHTNING, NUKE = 1, 2, 3, 4, 5, 6, 7, 8
local BLOW, DUST = 9, 10
-- The sheets' kinds, as the program knows them.
local GROUND, MOTE, CHARGE, STAR, AURA, BALL, SHARD, BOLT, PLASMA, BLAZE, FROST, STRIKE, BLAST, HIT, PUFF = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14
local MOST = 200
-- The middle of an object's picture over its feet, and how far before it the light hangs.
local MIDDLE, BEFORE = 0.5, 0.45
-- An impact is before the whole of what it strikes, a boss too.
local STRUCK = 1.6

local FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexTexCoord", format = "floatvec2", location = 1 },
    { name = "VertexColor", format = "floatvec4", location = 2 },
}

-- VertexTexCoord is the sheet's own plane in cells; VertexColor is kind + 16 * spell, age in seconds, a number of its own, heading.
local VERTEX = [[
#ifdef VERTEX
extern mat4 authored_projection;
varying vec2 plane;
varying vec4 spell;
vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    plane = VertexTexCoord.xy;
    spell = VertexColor;
    return authored_projection * vec4(vertex_position.xyz, 1.0);
}
#endif
]]

local PIXEL = [[
#ifdef PIXEL
extern vec4 ramps[40];
extern float stepped;
varying vec2 plane;
varying vec4 spell;

float hash(vec2 p)
{
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float noise(vec2 p)
{
    vec2 cell = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x),
        mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), f.x), f.y);
}

float billows(vec2 p) { return noise(p) * 0.55 + noise(p * 2.1 + 17.0) * 0.3 + noise(p * 4.3 + 41.0) * 0.15; }

vec2 turned(vec2 p, float by) { float c = cos(by), s = sin(by); return vec2(c * p.x + s * p.y, c * p.y - s * p.x); }

// A star of four long rays and a round heart.
float star(vec2 p, float size)
{
    p /= size;
    float ray = max(1.0 - abs(p.x) - 4.6 * abs(p.y), 1.0 - abs(p.y) - 4.6 * abs(p.x));
    return max(max(ray, 0.0) * 1.5, 1.25 - length(p) * 2.9);
}

// Broken lines, never curves: how far aside a bolt lies at a place along it, crooked at every scale.
float jag(float at, float own)
{
    float cell = floor(at), f = at - cell;
    return mix(hash(vec2(cell, own)), hash(vec2(cell + 1.0, own)), f) - 0.5;
}

float crook(float at, float own)
{
    return jag(at * 1.7, own) * 0.62 + jag(at * 4.3, own + 3.0) * 0.3 + jag(at * 10.0, own + 5.0) * 0.17 + jag(at * 23.0, own + 9.0) * 0.08;
}

// One stroke along x from 0 to `long_`: 1 on its line, falling to 0 at `wide` beside it. It thins out to nothing at its end.
float stroke(vec2 p, float long_, float wild, float wide, float own)
{
    if (p.x < 0.0 || p.x > long_) return 0.0;
    float held = min(p.x * 5.0, 1.0);
    float step_ = 0.02, here = crook(p.x, own) * wild * held, next = crook(p.x + step_, own) * wild * held;
    float steep = (next - here) / step_;
    float away = abs(p.y - here) / sqrt(1.0 + steep * steep);
    return clamp(1.0 - away / wide, 0.0, 1.0);
}

// A bolt along x from 0 to `long_`: x how bright its thin core is, y the light about it. Branches fork off forward, each finer than
// what it leaves, with a fork of its own.
vec2 bolt(vec2 p, float long_, float wild, float flash)
{
    float swell = 0.55 + 0.75 * hash(vec2(floor(p.x * 6.0), flash));
    float core = stroke(p, long_, wild, 0.034 * swell + 0.012, flash);
    float air = stroke(p, long_, wild, 0.42, flash);
    for (int index = 0; index < 5; index++) {
        float own = flash + 11.0 * float(index + 1);
        float from = long_ * (0.08 + 0.17 * float(index) + 0.1 * hash(vec2(own, 1.0)));
        float side = hash(vec2(own, 2.0)) > 0.5 ? 1.0 : -1.0, lean = side * (0.45 + 0.45 * hash(vec2(own, 3.0)));
        float reach = long_ * (0.16 + 0.24 * hash(vec2(own, 4.0)));
        vec2 off = turned(p - vec2(from, crook(from, flash) * wild), lean);
        float left = 1.0 - clamp(off.x / reach, 0.0, 1.0);
        core = max(core, stroke(off, reach, wild * 0.5, 0.004 + 0.02 * left, own) * (0.35 + 0.55 * left));
        air = max(air, stroke(off, reach, wild * 0.5, 0.2, own) * 0.5 * left);
        vec2 twig = turned(off - vec2(reach * 0.4, crook(reach * 0.4, own) * wild * 0.5), -lean * 1.1);
        core = max(core, stroke(twig, reach * 0.5, wild * 0.35, 0.013 * left + 0.003, own + 2.0) * 0.45);
    }
    return vec2(core, air);
}

// A crystal lying along x, `long` to its point and `thick` through: how much light each of its faces gives, or -1 outside.
float crystal(vec2 p, float long_, float thick)
{
    float wide = p.x > 0.0 ? thick * (1.0 - p.x / long_) : thick * (1.0 + p.x / (long_ * 0.55));
    if (abs(p.y) > wide) return -1.0;
    float across = p.y / max(wide, 0.001);
    float face = across > 0.35 ? 0.72 : across > -0.3 ? 1.0 : 0.36;
    if (p.x < 0.0) face -= 0.16;
    // Edges between the faces catch the light.
    if (abs(across - 0.35) < 0.09) face = 1.25;
    return max(face - 0.8 * smoothstep(0.72, 1.0, abs(across)), 0.04);
}

vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    float which = floor(spell.r + 0.5);
    int owner = int(floor(which / 16.0)), kind = int(mod(which, 16.0) + 0.5);
    float age = spell.g, seed = spell.b * 37.0, heading = spell.a;
    vec2 p = plane, ahead = turned(p, heading);
    vec3 light = ramps[owner * 4].rgb, bright = ramps[owner * 4 + 1].rgb, main = ramps[owner * 4 + 2].rgb, deep = ramps[owner * 4 + 3].rgb;
    float away = length(p);
    // `hot`: 0 at the edge of the body, 1 in its heart. `glow`: light in the air round it.
    float hot = 0.0, glow = 0.0;
    if (kind == 0) {
        if (stepped > 0.5) discard;
        float fall = clamp(1.0 - away, 0.0, 1.0);
        return vec4(mix(main, bright, fall) * fall * fall * 0.5 * seed / 37.0, fall * fall * 0.14 * seed / 37.0);
    }
    if (kind == 1) {
        float life = clamp(1.0 - age, 0.0, 1.0);
        hot = owner <= 1 || owner == 5 ? star(p * 1.2, 0.1 + 0.9 * life) * 0.9 : (1.0 - away * 1.7) * (0.35 + 0.65 * life);
        hot *= smoothstep(0.0, 0.25, life);
        glow = clamp(1.0 - away, 0.0, 1.0) * 0.22 * life;
    } else if (kind == 2) {
        // Light runs in from all round and gathers.
        float full = smoothstep(0.0, 0.42, age), beat = 0.92 + 0.08 * sin(age * 40.0);
        float size = (0.1 + 0.24 * full) * beat;
        hot = 1.0 - away / size;
        for (int index = 0; index < 7; index++) {
            float own = float(index) * 2.399 + seed, turn = fract(age * 2.6 + hash(vec2(own, 3.0)));
            vec2 place = vec2(cos(own + turn), sin(own + turn)) * (1.0 - turn) * 0.95;
            hot = max(hot, (1.0 - length(p - place) / (0.035 + 0.05 * turn)) * 0.8);
        }
        glow = pow(clamp(1.0 - away / (size * 3.0), 0.0, 1.0), 2.0) * 0.7;
    } else if (kind == 3) {
        float twinkle = 0.75 + 0.25 * sin(age * 19.0 + seed * 5.0);
        hot = star(turned(p, 0.35 * sin(age * 3.0 + seed)), 0.66 * twinkle);
        hot = max(hot, star(turned(p, 0.785), 0.36 * twinkle));
        glow = pow(clamp(1.0 - away / 0.9, 0.0, 1.0), 1.5) * 0.7;
    } else if (kind == 4) {
        // Rings of breath about a figure.
        float mist = billows(vec2(atan(p.y, p.x) * 1.6 + seed, away * 3.0 - age * 1.8));
        glow = clamp(1.0 - away, 0.0, 1.0) * (0.25 + 0.75 * mist) * 0.85;
    } else if (kind == 5) {
        // A ball of fire, its flames drawn out behind it.
        float behind = max(-ahead.x, 0.0);
        float lick = billows(vec2(ahead.x * 2.2 + age * 9.0, ahead.y * 3.4 + seed)) - 0.5;
        float half_wide = 0.36 * (1.0 - behind / 1.5) + 0.0001;
        float round_front = length(vec2(max(ahead.x, 0.0), ahead.y)) / 0.36;
        float body = ahead.x > 0.0 ? 1.0 - round_front : 1.0 - abs(ahead.y + lick * behind * 0.55) / max(half_wide, 0.01);
        float torn = billows(vec2(ahead.x * 3.2 + age * 13.0, ahead.y * 5.0 + 9.0));
        hot = body * (1.0 - 0.45 * behind) + (torn - 0.55) * (0.35 + 0.9 * behind);
        if (behind > 1.35) hot = 0.0;
        glow = pow(clamp(1.0 - length(vec2(ahead.x + 0.25, ahead.y)) / 1.15, 0.0, 1.0), 2.0) * 0.6;
    } else if (kind == 6) {
        // Three splinters fly round a great one.
        float face = crystal(ahead - vec2(0.0, 0.0), 0.78, 0.23);
        for (int index = 0; index < 3; index++) {
            float own = float(index) * 2.094 + age * 11.0;
            float other = crystal(ahead + vec2(0.34 + 0.1 * float(index), -0.27 * sin(own)), 0.32, 0.1);
            if (cos(own) > 0.0 || face < 0.0) face = max(face, other);
        }
        hot = face < 0.0 ? 0.0 : 0.06 + face * 0.66;
        float mist = billows(vec2(ahead.x * 2.0 + age * 5.0, ahead.y * 3.0 + seed));
        glow = pow(clamp(1.0 - length(vec2(ahead.x * 0.75 + 0.2, ahead.y * 1.4)), 0.0, 1.0), 1.5) * (0.35 + 0.6 * mist);
    } else if (kind == 7) {
        float flash = floor(age * 24.0) + floor(seed);
        vec2 lit = bolt(ahead + vec2(1.2, 0.0), 2.1, 0.8, flash);
        hot = lit.x > 0.0 ? 0.3 + lit.x * 0.8 : 0.0;
        glow = lit.y * lit.y * 0.6;
    } else if (kind == 8) {
        // A small sun: its skin boils and its flares lash.
        float grown = 0.42 + 0.1 * smoothstep(0.0, 0.6, age), angle = atan(p.y, p.x);
        float flare = billows(vec2(angle * 2.0 + seed, age * 5.0 - away * 3.0)) * 0.3;
        vec2 ball = p / grown;
        float bulge = sqrt(max(1.0 - dot(ball, ball), 0.0));
        float boil = billows(ball * (2.4 - bulge) + vec2(age * 2.2, -age * 1.4));
        hot = away < grown ? 0.1 + 1.15 * smoothstep(0.25, 0.75, boil) * (0.3 + 0.7 * bulge) : (grown + flare - away) * 2.4;
        glow = pow(clamp(1.0 - away / 1.35, 0.0, 1.0), 1.6) * 0.8;
    } else if (kind == 9) {
        // Fire springs up round what it struck and dies down.
        float life = clamp(age / 0.36, 0.0, 1.0), up = p.y + 0.55;
        float tall = 1.5 * smoothstep(0.0, 0.3, life) * (1.0 - 0.35 * smoothstep(0.6, 1.0, life));
        float curl = (billows(vec2(p.x * 2.0 + seed, up * 2.0 - age * 7.0)) - 0.5) * up;
        float wide = 0.62 * sqrt(clamp(up / 0.3, 0.0, 1.0)) * pow(clamp(1.0 - up / tall, 0.0, 1.0), 0.6);
        float torn = billows(vec2(p.x * 3.5, up * 3.0 - age * 11.0));
        hot = wide - abs(p.x + curl * 0.8) + (torn - 0.5) * 0.55 * up;
        hot = up < 0.0 ? 0.0 : hot * 2.0 - 0.9 * smoothstep(0.7, 1.0, life);
        glow = pow(clamp(1.0 - away / 1.3, 0.0, 1.0), 1.6) * 0.8 * (1.0 - life);
    } else if (kind == 10) {
        float life = clamp(age / 0.66, 0.0, 1.0);
        float face = crystal(turned(p, heading + age * 5.0), 0.46 * (1.0 - 0.6 * life), 0.18 * (1.0 - 0.6 * life));
        hot = face < 0.0 ? 0.0 : 0.12 + face * 0.7;
        glow = pow(clamp(1.0 - away / 0.7, 0.0, 1.0), 2.0) * 0.5 * (1.0 - life);
    } else if (kind == 11) {
        // Out of the sky onto what it struck, three strokes one after the other.
        float life = clamp(age / 0.4, 0.0, 1.0), flash = floor(age * 20.0);
        float open = step(0.25, fract(age * 7.5)) * (1.0 - life * 0.6);
        // It comes down x's way: the same stroke turned upright, home at its foot.
        vec2 fall = vec2(3.7 - p.y, p.x - 0.5 * (hash(vec2(flash, 2.0)) - 0.5) * (p.y + 0.35));
        fall.y += crook(4.05, flash + 7.0) * 1.15 * smoothstep(1.0, 4.05, fall.x);
        vec2 lit = bolt(fall, 4.05, 1.15, flash + 7.0);
        hot = lit.x > 0.0 ? (0.3 + lit.x * 0.8) * step(0.01, open) : 0.0;
        float foot = length(p - vec2(0.0, -0.3));
        hot = max(hot, star(p - vec2(0.0, -0.3), 0.9 * open));
        glow = lit.y * lit.y * 0.7 * open + pow(clamp(1.0 - foot / 1.4, 0.0, 1.0), 2.0) * 0.8 * open;
    } else if (kind == 13) {
        // A blow lands: a spiked flash that is gone at once, and splinters of light, most of them the way it drove.
        float life = clamp(age / 0.22, 0.0, 1.0), angle = atan(p.y, p.x);
        float spikes = 0.55 + 0.45 * pow(abs(cos(angle * 3.0 + seed)), 5.0) + 0.25 * noise(vec2(angle * 4.0, seed));
        float reach = 0.55 * spikes * (1.0 - life);
        hot = (1.0 - away / max(reach, 0.01)) * 1.5 * (1.0 - smoothstep(0.35, 0.6, life));
        for (int index = 0; index < 9; index++) {
            float own = float(index) * 1.7 + seed, turn = (hash(vec2(own, 1.0)) - 0.5) * (index < 6 ? 1.9 : 6.28);
            vec2 q = turned(ahead, turn);
            float out_ = 0.25 + (1.0 + 0.5 * hash(vec2(own, 2.0))) * sqrt(life), long_ = 0.34 * (1.0 - life) + 0.03;
            float inside = 1.0 - max(abs(q.x - out_) / long_ + abs(q.y) / (0.055 * (1.0 - 0.6 * life)), 0.0);
            hot = max(hot, inside * 1.3);
        }
        glow = pow(clamp(1.0 - away / 1.0, 0.0, 1.0), 2.0) * 0.7 * (1.0 - life);
    } else if (kind == 14) {
        // A thin breath of light bursts outward, torn to wisps as it rises: the figure's own pieces fly in front of it.
        float life = clamp(age / 0.5, 0.0, 1.0), out_ = 1.0 - (1.0 - life) * (1.0 - life);
        vec2 q = p - vec2(0.0, 0.35 * life);
        float wisps = billows(vec2(atan(q.y, q.x) * 2.2 + seed * 9.0, length(q) * 3.0 - life * 3.0));
        float ring = 1.0 - abs(length(q) - 0.85 * out_) / (0.34 * (1.0 - 0.5 * life));
        hot = ring * 0.9 + (wisps - 0.42) * 2.4 - life * 1.5;
        float rays = 0.45 + 0.55 * pow(abs(cos(atan(p.y, p.x) * 4.0 + seed * 6.0)), 3.0) + 0.3 * wisps;
        float flash = 1.0 - away / (0.8 * rays * (1.0 - smoothstep(0.0, 0.25, life)) + 0.001);
        hot = max(hot, flash * 1.6);
        glow = pow(clamp(1.0 - away / 1.2, 0.0, 1.0), 2.0) * 0.8 * (1.0 - life);
    } else {
        // A flash, a ball of fire that tears open, and a ring of air running out.
        float life = clamp(age / 0.4, 0.0, 1.0), spread = sqrt(life), angle = atan(p.y, p.x);
        float reach = 0.35 + 1.45 * spread;
        float boil = billows(p * 2.3 + vec2(seed, -age * 3.0)), rag = billows(vec2(angle * 2.5 + 11.0, life * 2.0));
        hot = (1.0 - away / (reach * (0.75 + 0.4 * rag))) * 1.7 * (1.0 - 0.35 * life) - (1.0 - boil) * (0.2 + 1.7 * life * life) + 0.35 * (1.0 - life);
        // The ring lies on the ground, as the camera sees it.
        float ring = abs(length(vec2(p.x, (p.y + 0.35) / 0.85)) - 0.4 - 1.9 * spread);
        glow = pow(clamp(1.0 - away / 2.2, 0.0, 1.0), 1.4) * 0.95 * (1.0 - life);
        glow = max(glow, clamp(1.0 - ring / 0.3, 0.0, 1.0) * 0.9 * (1.0 - life));
    }
    if (stepped > 0.5) {
        if (hot <= 0.0) discard;
        int shade = hot > 0.62 ? 0 : hot > 0.34 ? 1 : hot > 0.14 ? 2 : 3;
        return vec4(ramps[owner * 4 + shade].rgb, 1.0);
    }
    float cover = smoothstep(0.0, 0.1, hot);
    vec3 body = mix(deep, main, smoothstep(0.02, 0.2, hot));
    body = mix(body, bright, smoothstep(0.2, 0.5, hot));
    body = mix(body, light, smoothstep(0.5, 0.85, hot));
    glow = clamp(glow, 0.0, 1.0) * (1.0 - cover);
    // Premultiplied: the body covers, and its glow both tints and lights what lies behind, or it would drown on pale ground.
    vec3 shine = mix(main, bright, glow);
    return vec4(body * cover + shine * glow, cover + glow * 0.55);
}
#endif
]]

local SOURCE = Shaders.later(VERTEX .. PIXEL)
function SpellLight.new()
    return setmetatable({ vertices = {}, count = 0 }, SpellLight)
end

-- Whether a spell's picture is a figure of FFA's own, drawn whatever the setting says.
function SpellLight.figure(view)
    return view.spell == MUTE or view.spell == SLEEP
end

function SpellLight:begin(projection)
    self.count, self.projection = 0, projection
    self.toward = projection.toward
end

local CORNERS = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, -1 }, { 1, 1 }, { -1, 1 } }
-- A sheet about a point, reaching `half` cells from it; `flat` lies on the ground and has its plane from -1 to 1.
function SpellLight:_sheet(kind, spell, x, y, z, half, age, seed, heading, flat, low, high)
    if self.count >= MOST then return end
    local up = Projection.UP
    for corner, side in ipairs(CORNERS) do
        local index = self.count * 6 + corner
        local vertex = self.vertices[index] or {}
        self.vertices[index] = vertex
        local across, rise = side[1] * half, side[2] < 0 and (low or -half) or (high or half)
        if flat then
            vertex[1], vertex[2], vertex[3], vertex[4], vertex[5] = x + across, y, z + side[2] * half, side[1], side[2]
        else
            vertex[1], vertex[2], vertex[3], vertex[4], vertex[5] = x + across, y + up[2] * rise, z + up[3] * rise, across, rise
        end
        vertex[6], vertex[7], vertex[8], vertex[9] = kind + 16 * (spell - 1), age, seed, heading
    end
    self.count = self.count + 1
end

-- Each kind of sheet: how far it reaches, and how much light it throws on the ground and how wide.
local REACH = { [CHARGE] = 1, [STAR] = 0.9, [AURA] = 1, [BALL] = 1.6, [SHARD] = 1.3, [BOLT] = 1.5, [PLASMA] = 1.4, [BLAZE] = 1.6,
    [FROST] = 0.75, [STRIKE] = 1.5, [BLAST] = 2.5 }
local SHINE = { [CHARGE] = { 0.6, 1.3 }, [STAR] = { 0.4, 0.9 }, [AURA] = { 0.4, 1 }, [BALL] = { 1, 1.8 }, [SHARD] = { 0.7, 1.5 },
    [BOLT] = { 1, 1.9 }, [PLASMA] = { 1, 2.4 }, [BLAZE] = { 1, 2.2 }, [FROST] = { 0.4, 1 }, [STRIKE] = { 1.2, 2.6 }, [BLAST] = { 1.3, 3.6 } }

-- A spell's charge is its first frame, its flight the second, and its impact what follows; Lightning turns about once on its way.
function SpellLight.kind(view)
    local spell, stage = view.spell, view.stage
    if spell <= HEAL then return STAR end
    if spell <= SLEEP then return AURA end
    if stage == 0 then return CHARGE end
    if spell == FIRE then return stage == 1 and BALL or BLAZE end
    if spell == ICE then return stage == 1 and SHARD or FROST end
    if spell == LIGHTNING then return stage <= 2 and BOLT or STRIKE end
    return stage == 1 and PLASMA or BLAST
end

-- `anchor` is where the object's feet are, `ground` the floor under it, or nil.
function SpellLight:add(view, anchor, ground)
    local kind, toward = SpellLight.kind(view), self.toward
    local shine = SHINE[kind]
    if ground then self:_sheet(GROUND, view.spell, ground.x, ground.y + 0.04, ground.z, shine[2], view.age, shine[1], 0, true) end
    local before = SpellLight.figure(view) and -0.05 or kind >= BLAZE and STRUCK or BEFORE
    local rise = MIDDLE * Projection.UPRIGHT
    self:_sheet(kind, view.spell, anchor.x + toward[1] * before, anchor.y + rise + toward[2] * before, anchor.z + toward[3] * before,
        REACH[kind], view.age, view.seed, view.heading, false, nil, kind == STRIKE and 3.8 or nil)
end

-- A blow, a death's puff or a dying boss's burst, `age` in seconds, about the middle of what stands at `anchor`.
function SpellLight:blow(event, anchor, age)
    local kind = event.kind == "hit" and HIT or event.kind == "death" and PUFF or BLAZE
    local toward, half = self.toward, kind == HIT and 1.75 or REACH[kind] or 1.4
    local heading = math.atan2(-event.way[2], event.way[1])
    self:_sheet(kind, kind == HIT and BLOW or kind == PUFF and DUST or FIRE, anchor.x + toward[1] * STRUCK,
        anchor.y + MIDDLE * Projection.UPRIGHT + toward[2] * STRUCK, anchor.z + toward[3] * STRUCK, half, age, event.born * 0.618 % 1, heading)
end

-- How the motes of a spell drift: up, aside, how large they are. Fire's climb, ice's fall, the nuke's scatter.
local DRIFT = { [CURE] = { 0.7, 0.25, 0.24 }, [HEAL] = { 0.9, 0.2, 0.22 }, [MUTE] = { 0.15, 0.5, 0.14 }, [SLEEP] = { 0.4, 0.4, 0.13 },
    [FIRE] = { 0.9, 0.35, 0.13 }, [ICE] = { -0.35, 0.45, 0.2 }, [LIGHTNING] = { 0.1, 0.9, 0.1 }, [NUKE] = { 0.5, 1.1, 0.14 } }

local function scatter(number)
    local value = math.sin(number * 12.9898) * 43758.5453
    return value - math.floor(value)
end

-- One spark left at `anchor`, `life` from 0 to 1 gone.
function SpellLight:mote(spark, anchor, life)
    local drift, own = DRIFT[spark.spell], spark.born * 0.731 + spark.spell
    local toward, spread = self.toward, spark.stage == 0 and spark.spell > SLEEP and 0.25 or 0.5
    local x = anchor.x + (scatter(own) - 0.5) * spread + (scatter(own + 5) - 0.5) * 2 * drift[2] * life
    local y = anchor.y + (0.3 + 0.5 * scatter(own + 9)) * Projection.UPRIGHT + drift[1] * life * (0.5 + scatter(own + 3)) * Projection.UPRIGHT
    self:_sheet(MOTE, spark.spell, x + toward[1] * BEFORE, y + toward[2] * BEFORE, anchor.z + toward[3] * BEFORE,
        drift[3] * (0.6 + 0.8 * scatter(own + 7)), life, scatter(own + 1), 0)
    -- Its plane goes from -1 to 1 whatever its size.
    for index = self.count * 6 - 5, self.count * 6 do
        local vertex, size = self.vertices[index], drift[3] * (0.6 + 0.8 * scatter(own + 7))
        if vertex then vertex[4], vertex[5] = vertex[4] / size, vertex[5] / size end
    end
end

-- `ramps` are four colours each in a row: the eight spells', a blow's, the dust's.
function SpellLight:draw(ramps, stepped)
    if self.count == 0 then return end
    self.shader = self.shader or Shaders.of(SOURCE)
    self.mesh = self.mesh or love.graphics.newMesh(FORMAT, MOST * 6, "triangles", "stream")
    local shader = self.shader
    self.mesh:setVertices(self.vertices, 1, self.count * 6)
    self.mesh:setDrawRange(1, self.count * 6)
    shader:send("authored_projection", self.projection.matrix)
    shader:send("ramps", unpack(ramps))
    shader:send("stepped", stepped and 1 or 0)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setShader(shader)
    love.graphics.setBlendMode("alpha", "premultiplied")
    love.graphics.setDepthMode("less", false)
    love.graphics.draw(self.mesh)
    love.graphics.setBlendMode("alpha")
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function SpellLight:release()
    if self.mesh then self.mesh:release() end
end

return SpellLight
