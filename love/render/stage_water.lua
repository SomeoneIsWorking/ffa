-- A stage's water: lakes, rivers and falls drawn with FFA's own water pictures, set moving, with foam
-- along the banks and where a fall lands. It works on a 1/16 grid in the four colours of the water's
-- ramp, so it stays pixel art in both colour modes.
local Shaders = require("love.render.shaders")
local StageBends = require("love.render.stage_bends")
local SunShadow = require("love.render.sun_shadow")

local StageWater = {}
StageWater.__index = StageWater

local PIXELS = 16
-- $17 is FFA's river, $5b its waterfall.
local RIVER, FALL = 0x17, 0x5B
-- Vertices per cell edge, for the distance to the bank between them.
local SQUARES = 8
local FAR = 2
-- Water is bright of itself: a corner darkens it only this far, and a shadow by this part of its own dark (`SHADED` below).
local LEAST_LIGHT = 0.75
-- Under the ground (`gloom=1`) it is as dark as the stone, and only its foam shines a little.
local GLOOM_LEAST, GLOOM_FALL = 0.2, 0.7

local FORMAT = {
    { name = "VertexPosition", format = "floatvec3", location = 0 },
    { name = "VertexTexCoord", format = "floatvec2", location = 1 },
    { name = "VertexColor", format = "floatvec4", location = 2 },
}

-- VertexTexCoord is the water's own plane in world units. VertexColor is: distance to the bank, distance
-- to the foot of a fall (or, on a fall, height above it), light, and 1 on a fall.
local VERTEX = [[
#ifdef VERTEX
extern mat4 authored_projection;
varying vec2 plane;
varying vec4 water;
varying vec3 stands_at;
vec4 position(mat4 transform_projection, vec4 vertex_position)
{
    plane = VertexTexCoord.xy;
    water = VertexColor;
    stands_at = vertex_position.xyz;
    return authored_projection * vec4(vertex_position.xyz, 1.0);
}
#endif
]]

local PIXEL = "#ifdef PIXEL\n" .. SunShadow.GLSL .. [[
const float SHADED = 0.7;
varying vec3 stands_at;
extern Image pictures;
extern vec4 ramp[4];
extern float time;
varying vec2 plane;
varying vec4 water;

float hash(vec2 p)
{
    p = fract(p * vec2(0.1031, 0.1030));
    p += dot(p, p.yx + 33.33);
    return fract((p.x + p.y) * p.x);
}

// The colour number of picture `index` (0 river, 1 fall) at a pixel.
float colour_number(float index, vec2 pixel)
{
    vec2 inside = mod(pixel, 16.0) + 0.5;
    return floor(Texel(pictures, vec2((inside.x + 16.0 * index) / 32.0, inside.y / 16.0)).r * 3.0 + 0.5);
}

vec4 effect(vec4 color, Image texture, vec2 texture_coords, vec2 screen_coords)
{
    vec2 pixel = floor(plane * 16.0);
    float shade;
    if (water.a > 0.5) {
        // Falling: FFA's picture slides down, bright strands run through it, foam climbs from the foot.
        float down = floor(time * 26.0);
        shade = colour_number(1.0, pixel - vec2(0.0, down));
        float strand = hash(vec2(pixel.x, floor((pixel.y - floor(time * 44.0) * 1.0) / 11.0)));
        if (strand > 0.86) shade = 0.0;
        else if (strand < 0.16 && shade > 0.5) shade = 2.0;
        float froth = hash(pixel + vec2(0.0, -floor(time * 14.0) * 3.0));
        if (water.g < 1.1 * froth) shade = 0.0;
        if (water.r < 1.5 / 16.0) shade = 0.0;
    } else {
        // Lying: two drifting layers of FFA's river, lighter in the shallows.
        vec2 drift = vec2(floor(time * 3.0), floor(sin(time * 0.7) * 2.0));
        shade = colour_number(0.0, pixel - drift);
        float other = colour_number(0.0, pixel.yx * vec2(1.0, 1.0) + vec2(5.0, 9.0) + vec2(floor(time * 2.0)));
        if (other < 1.5 && hash(floor(pixel / 5.0) + 7.0) > 0.45) shade = min(shade, 1.0);
        float wobble = sin(time * 1.6 + (pixel.x + pixel.y * 1.7) * 0.35) * 0.035;
        float bank = water.r + wobble;
        float checker = mod(pixel.x + pixel.y, 2.0);
        if (bank < 0.34 && checker < 0.5) shade = min(shade, 1.0);
        if (bank < 0.20) shade = min(shade, 1.0);
        if (bank < 0.085) shade = 0.0;
        // Foam spreads from a fall in broken rings.
        float foam = hash(pixel + floor(time * 7.0) * 1.7);
        float ring = sin(water.g * 14.0 - time * 6.0) * 0.5 + 0.5;
        if (water.g < 0.45 + 0.35 * foam) shade = 0.0;
        else if (water.g < 1.9 && ring * (1.0 - water.g / 2.0) + 0.35 * foam > 0.72) shade = min(shade, foam > 0.5 ? 0.0 : 1.0);
        // A glint now and then.
        if (hash(pixel + floor(time * 1.5) * 3.1) > 0.9965) shade = 0.0;
    }
    vec4 result = shade < 0.5 ? ramp[0] : shade < 1.5 ? ramp[1] : shade < 2.5 ? ramp[2] : ramp[3];
    // Foam at the foot of a fall keeps its brightness.
    vec3 sun = mix(vec3(1.0), sunlight(stands_at, faces(stands_at)), SHADED * clamp(water.g, 0.0, 1.0));
    return vec4(result.rgb * water.b * sun, 1.0);
}
#endif
]]

-- How far a point of the water is from the nearest bank, up to one cell away.
local RADII, WAYS = { 1 / 16, 1 / 8, 3 / 16, 1 / 4, 3 / 8, 1 / 2 }, {}
for step = 0, 15 do WAYS[step + 1] = { math.cos(step * math.pi / 8), math.sin(step * math.pi / 8) } end
local function bank_distance(builder, area, x, z)
    local least, floor = area.level + 0.01, math.floor
    if builder:summit(floor(x), floor(z), true) <= least then return FAR end
    for _, radius in ipairs(RADII) do
        for _, way in ipairs(WAYS) do
            local at_x, at_z = x + way[1] * radius, z + way[2] * radius
            if builder:peak(floor(at_x), floor(at_z), true) > least and builder:bank(at_x, at_z) > least then return radius - 1 / 32 end
        end
    end
    return FAR
end

local function fall_distance(builder, area, x, z)
    local nearest = FAR
    for _, fall in ipairs(builder.falls) do
        if fall.bottom == area.level then
            local dx = math.max(fall.x - x, 0, x - fall.x - 1)
            nearest = math.min(nearest, math.sqrt(dx * dx + (z - fall.z) ^ 2))
        end
    end
    return nearest
end

-- Whether a cell is open water, which no bank, wall or fall is near.
local function open_water(builder, x, z, level)
    if not builder:plain(x, z) then return false end
    local area = builder.stage:area_at(x, z)
    if area.kind ~= "water" and area.growth ~= "flood" or area.level ~= level then return false end
    for _, fall in ipairs(builder.falls) do
        if fall.bottom == level and math.abs(fall.x - x) <= FAR + 1 and math.abs(fall.z - z - 0.5) <= FAR + 0.5 then return false end
    end
    return true
end

-- The water's vertices from a love/render/stage_geometry.lua build.
function StageWater.vertices(builder)
    local vertices = {}
    local gloom = builder.stage.gloom
    local least = gloom and GLOOM_LEAST or LEAST_LIGHT
    local function add(x, y, z, u, v, bank, foot, light, falling)
        vertices[#vertices + 1] = { x, y, z, u, v, bank, foot, light, falling }
    end
    for _, top in ipairs(builder.water_tops) do
        local area, bend, banks = top.area, builder:bend(top.x, top.z), {}
        local open = open_water(builder, top.x, top.z, area.level)
        if open then
            local light = builder:light(top.x + 0.5, area.level, top.z + 0.5)
            local shade = 1 - (1 - least) * (1 - light[2])
            for _, polygon in ipairs(builder:plain_polygons(top.x, top.z, SQUARES, function(x, z) return open_water(builder, x, z, area.level) end)) do
                for _, point in ipairs(polygon) do
                    add(top.x + point[1], area.level, top.z + point[2], top.x + point[1], top.z + point[2], FAR, FAR, shade, 0)
                end
            end
        end
        for _, polygon in ipairs(open and {} or StageBends.polygons(top.cell, area, SQUARES, bend)) do
            for _, point in ipairs(polygon) do
                local x, z = top.x + point[1], top.z + point[2]
                local inner_x, inner_z = top.x + 0.5 + (point[1] - 0.5) * 0.99, top.z + 0.5 + (point[2] - 0.5) * 0.99
                if bend then
                    inner_x, inner_z = StageBends.inside(polygon, point)
                    inner_x, inner_z = top.x + inner_x, top.z + inner_z
                end
                local light = builder:light(inner_x, area.level, inner_z)
                local foot = fall_distance(builder, area, x, z)
                -- Foam keeps its own brightness against the wall it falls from.
                local shaded = math.min(1, foot) * (1 - least) * (1 - light[2])
                -- Up to six triangles meet in a point.
                local place = not bend and point[1] * 64 + point[2]
                local bank = place and banks[place] or bank_distance(builder, area, inner_x, inner_z)
                if place then banks[place] = bank end
                add(x, area.level, z, x, z, bank, foot, 1 - shaded, 0)
            end
        end
    end
    for _, point in ipairs(builder.pools_wet) do
        add(point[1], point[2], point[3], point[1], point[3], point[4], FAR, 1 - (1 - least) * (1 - point[5]), 0)
    end
    for _, fall in ipairs(builder.water_falls) do
        local function corner(along, y)
            add(fall.x + along, y, fall.z0 + (fall.z1 - fall.z0) * along, fall.x + along, fall.top - y, fall.top - y, y - fall.bottom, gloom and GLOOM_FALL or 1, 1)
        end
        for course = 0, math.ceil(fall.top - fall.bottom) - 1 do
            local y1 = fall.top - course
            local y0 = math.max(fall.bottom, y1 - 1)
            corner(0, y0); corner(1, y0); corner(1, y1); corner(0, y0); corner(1, y1); corner(0, y1)
        end
    end
    return vertices
end

local function pictures_image(art)
    local data = love.image.newImageData(PIXELS * 2, PIXELS)
    for index, id in ipairs({ RIVER, FALL }) do
        local pixels = art.metatiles[id + 1]
        for pixel = 0, PIXELS * PIXELS - 1 do
            local value = pixels[pixel + 1] / 3
            data:setPixel((index - 1) * PIXELS + pixel % PIXELS, math.floor(pixel / PIXELS), value, value, value, 1)
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    return image
end

local SOURCE = Shaders.later(VERTEX .. PIXEL)
-- One program for a stage's water; each chunk with water has a mesh of its own.
function StageWater.new(art)
    return setmetatable({ pictures = pictures_image(art), shader = Shaders.of(SOURCE) }, StageWater)
end

StageWater.FORMAT = FORMAT

-- Lava (`lava=1`) is this water in other colours, one shade darker each: a dark crust, as black as FFA draws it, cracked by what
-- glows under it, brightest where it laps at the rock. It creeps.
StageWater.LAVA_PACE = 0.3
function StageWater.molten(ramp) return { ramp[2], ramp[3], ramp[4], ramp[4] } end

-- `colors` is the water ramp resolved through the scene's shade table; `time` is in seconds, `sun` the frame's
-- love/render/sun_shadow.lua with its matrix for this view.
function StageWater:draw(meshes, projection, colors, time, sun, sun_matrix)
    sun:send(self.shader, sun_matrix)
    self.shader:send("authored_projection", projection.matrix)
    self.shader:send("pictures", self.pictures)
    self.shader:send("ramp", colors[1], colors[2], colors[3], colors[4])
    self.shader:send("time", time)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.setDepthMode("less", true)
    love.graphics.setShader(self.shader)
    for _, mesh in ipairs(meshes) do love.graphics.draw(mesh) end
    love.graphics.setShader()
    love.graphics.setDepthMode()
end

function StageWater:release()
    self.pictures:release()
end

return StageWater
