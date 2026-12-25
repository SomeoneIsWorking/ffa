-- The sun's shadows. Everything that stands in a frame is drawn once more as the sun sees it, into a map of what the sun
-- reaches first, and whatever is lit asks that map. The map lies on the ground plan (a point goes where its shadow would fall
-- at height 0), so its texels line up with FFA's pixels, and a shadow's edge is cut in those pixels too.
local SunShadow = {}
SunShadow.__index = SunShadow

-- The way to the sun per unit it climbs, and how dark its shade is. Outdoors it stands in the west and a little to the camera's
-- side, as FFA shades its cliffs; a room has a higher, weaker light, so that its own walls do not darken it.
SunShadow.OUTDOORS = { x = -0.84, z = 0.27, shade = { 0.62, 0.65, 0.70 } }
SunShadow.INDOORS = { x = -0.45, z = 0.30, shade = { 0.72, 0.72, 0.76 } }

-- Texels of the map in a world unit, the finest that fits first, and the largest map.
local DETAILS, LARGEST = { 48, 32, 16, 8, 4 }, 4096
-- The map's size and place move in steps of this many units, so its texels keep to the same spots as the camera moves.
local STEP, MARGIN = 2, 0.5
-- How tall a figure of 16 pixels stands for its shadow.
local FIGURE_HEIGHT = 1.15
-- What stands on the highest ground reaches less than this above it.
local HEADROOM = 8

-- For the pixel stage: `sunlight` is the colour of the light at a point. A point is taken at the middle of its art pixel and
-- tried in four places round it, which leaves one half-dark pixel along an edge.
SunShadow.GLSL = [[
uniform DepthImage sun_map;
uniform mat4 sun_matrix;
uniform vec3 sun_toward;
uniform vec3 sun_shade;
uniform float sun_casts;

float sun_reaches(vec3 at)
{
    vec4 clip = sun_matrix * vec4(at, 1.0);
    vec3 place = clip.xyz * 0.5 + 0.5;
    place.y = 1.0 - place.y;
    if (sun_casts < 0.5 || any(lessThan(place, vec3(0.0))) || any(greaterThan(place, vec3(1.0)))) return 1.0;
    return Texel(sun_map, place);
}

vec3 sunlight(vec3 at, vec3 normal)
{
    vec3 middle = (floor(at * 16.0 + 0.001) + 0.5) / 16.0 + normal * 0.09;
    middle.y += 0.03;
    float lit = 0.0;
    if (dot(normal, sun_toward) > 0.02) {
        lit = sun_reaches(middle + vec3(0.03, 0.0, 0.03)) + sun_reaches(middle + vec3(-0.03, 0.0, 0.03))
            + sun_reaches(middle + vec3(0.03, 0.0, -0.03)) + sun_reaches(middle + vec3(-0.03, 0.0, -0.03));
        lit = floor(lit * 0.5 + 0.5) * 0.5;
    }
    return mix(sun_shade, vec3(1.0), lit);
}

// The way a surface faces, from its own slope on the screen; every surface that shows faces the camera.
vec3 faces(vec3 at)
{
    vec3 across = cross(dFdx(at), dFdy(at));
    if (dot(across, across) < 1e-20) return vec3(0.0, 1.0, 0.0);
    return normalize(across) * (dot(across, vec3(0.0, 0.85, 0.53)) < 0.0 ? -1.0 : 1.0);
}
]]

-- The ground plan's place of a point: where the sun's ray through it meets height 0.
local function plan(light, x, y, z)
    return x - light.x * y, z - light.z * y
end

-- The part of the ground plan that the frame shows of a box { x0, x1, z0, z1, low, high }: { left, right, back, front }.
function SunShadow.footprint(light, projection, box)
    local across, up = projection.matrix[1], projection.matrix[2]
    local size = across[1] * up[3] - across[3] * up[1]
    local left, right, back, front = math.huge, -math.huge, math.huge, -math.huge
    for level = 0, 1 do
        local y = level == 0 and box.low or box.high
        for corner = 0, 3 do
            local a, b = corner % 2 * 2 - 1 - across[4] - across[2] * y, (corner > 1 and 1 or -1) - up[4] - up[2] * y
            local u, v = plan(light, (a * up[3] - b * across[3]) / size, y, (b * across[1] - a * up[1]) / size)
            left, right, back, front = math.min(left, u), math.max(right, u), math.min(back, v), math.max(front, v)
        end
    end
    local shade = SunShadow.shade(light, box)
    return { math.max(left, shade[1]) - MARGIN, math.min(right, shade[2]) + MARGIN, math.max(back, shade[3]) - MARGIN,
        math.min(front, shade[4]) + MARGIN, low = box.low }
end

-- The part of the ground plan a box covers, seen from the sun.
function SunShadow.shade(light, box)
    local left, right = -light.x * box.low, -light.x * box.high
    local back, front = -light.z * box.low, -light.z * box.high
    if left > right then left, right = right, left end
    if back > front then back, front = front, back end
    return { box.x0 + left, box.x1 + right, box.z0 + back, box.z1 + front }
end

-- Whether what stands in a chunk's box, moved by `shift` and `above` higher, can shade any footprint of the sun's view.
function SunShadow.reaches(view, chunk, shift, above)
    local light = view.light
    local low, high = chunk.low + shift.y, chunk.high + shift.y + above
    local left = chunk.x0 + shift.x + math.min(-light.x * low, -light.x * high)
    local right = chunk.x1 + shift.x + math.max(-light.x * low, -light.x * high)
    local back = chunk.z0 + shift.z + math.min(-light.z * low, -light.z * high)
    local front = chunk.z1 + shift.z + math.max(-light.z * low, -light.z * high)
    for _, foot in ipairs(view.footprints) do
        if left < foot[2] and right > foot[1] and back < foot[4] and front > foot[3] and high > foot.low then return true end
    end
    return false
end

-- The sun's own view of a frame's footprints: a matrix as the camera's, with the map's size in texels. `floor` to `ceiling` is all
-- that may cast.
function SunShadow.view(light, footprints, floor, ceiling)
    local left, right, back, front = math.huge, -math.huge, math.huge, -math.huge
    for _, foot in ipairs(footprints) do
        left, right = math.min(left, foot[1]), math.max(right, foot[2])
        back, front = math.min(back, foot[3]), math.max(front, foot[4])
    end
    if left >= right or back >= front then left, right, back, front = 0, STEP, 0, STEP end
    left, back = math.floor(left / STEP) * STEP, math.floor(back / STEP) * STEP
    local wide, deep = math.ceil((right - left) / STEP) * STEP, math.ceil((front - back) / STEP) * STEP
    local detail = DETAILS[#DETAILS]
    for _, finer in ipairs(DETAILS) do
        if math.max(wide, deep) * finer <= LARGEST then
            detail = finer
            break
        end
    end
    local a, b, c = 2 / wide, 2 / deep, 2 / (ceiling - floor)
    return { width = math.min(LARGEST, wide * detail), height = math.min(LARGEST, deep * detail),
        footprints = footprints, light = light, matrix = {
        { a, -a * light.x, 0, -1 - a * left },
        { 0, -b * light.z, b, -1 - b * back },
        { 0, -c, 0, 1 + c * floor },
        { 0, 0, 0, 1 },
    } }
end

-- `matrix` for a figure's own upright sheet turned to face the sun: its picture stands on `foot`, moved from there as `anchor` is,
-- with its true height in place of the one the camera needs (`upright`).
function SunShadow.figure(light, matrix, anchor, foot, upright)
    local long = math.sqrt(light.x * light.x + light.z * light.z)
    local side_x, side_z = light.z / long, -light.x / long
    local tall = FIGURE_HEIGHT / upright
    local aside, lift = anchor.x - foot.x, (anchor.y - foot.y) * tall
    local x, y, z = foot.x + side_x * aside, foot.y + lift, foot.z + side_z * aside
    local turned = {}
    for index, row in ipairs(matrix) do
        turned[index] = { row[1] * side_x + row[3] * side_z, row[2] * tall, 0, row[1] * x + row[2] * y + row[3] * z + row[4] }
    end
    return turned
end

function SunShadow.new()
    return setmetatable({ width = 0, height = 0 }, SunShadow)
end

function SunShadow:_resize(width, height)
    if self.map and self.width == width and self.height == height then return end
    if self.map then self.map:release() end
    self.map = love.graphics.newCanvas(width, height, { format = "depth32f", readable = true })
    -- LÖVE asks whether the texel compares so with the point, not the point with the texel.
    self.map:setDepthSampleMode("gequal")
    self.map:setFilter("nearest", "nearest")
    self.width, self.height = width, height
end

-- Sets the light for one frame and fills the map: `cast(view)` draws all that casts. Without `cast` nothing does.
function SunShadow:shine(light, view, cast)
    self.light, self.matrix, self.casts = light, view.matrix, cast ~= nil
    if not cast then
        if not self.map then self:_resize(1, 1) end
        return
    end
    self:_resize(view.width, view.height)
    love.graphics.push("all")
    love.graphics.reset()
    love.graphics.setCanvas({ depthstencil = self.map })
    love.graphics.clear(false, false, 1)
    cast(view)
    love.graphics.pop()
end

-- The light of one frame of hand-designed places (love/render/stage_gpu.lua), the first of them the hero's. `figures(light, matrix)`
-- casts what stands in them; without it nothing casts a shadow.
function SunShadow:over(scenes, projection, copies, scheme, shades, figures)
    local field = scenes[1].field
    local light = (field.stage.indoors or field.stage.gloom) and SunShadow.INDOORS or SunShadow.OUTDOORS
    local footprints = {}
    for index, scene in ipairs(scenes) do scene:look(projection, index == 1 and copies or nil, light, footprints) end
    self:shine(light, SunShadow.view(light, footprints, field.block_bottom - 1, field.highest + HEADROOM), figures and function(view)
        for _, scene in ipairs(scenes) do scene:cast(view, scheme, shades) end
        figures(light, view.matrix)
    end or nil)
end

-- `matrix` is the sun's for the land as it lies in this view.
function SunShadow:send(shader, matrix)
    shader:send("sun_map", self.map)
    shader:send("sun_matrix", matrix or self.matrix)
    if shader:hasUniform("sun_toward") then shader:send("sun_toward", { self.light.x, 1, self.light.z }) end
    shader:send("sun_shade", self.light.shade)
    shader:send("sun_casts", self.casts and 1 or 0)
end

function SunShadow:release()
    if self.map then self.map:release() end
    self.map = nil
end

return SunShadow
