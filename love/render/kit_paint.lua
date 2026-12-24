-- The modelling tools of the room kit (love/render/kit_*.lua): boxes, turned shapes and flat pieces in plain colours. A
-- colour is a ROLE, such as wall or iron, and a shade from 0, lightest, to 3; the dungeon's look gives each role its
-- palette. Only what faces up or south is ever seen, so nothing else is built.
local StageModels = require("love.render.stage_models")

local Paint = {}

local ROLES = { "wall", "trim", "wood", "iron", "gold", "fire", "cloth", "bone", "glass", "leaf", "earth", "glow" }
-- The swatches follow a map's own pictures in the kit's art: 16x16, one quarter for each shade.
Paint.FIRST = 0x80
Paint.ROLES, Paint.SWATCH = ROLES, {}
for index, role in ipairs(ROLES) do Paint.SWATCH[role] = Paint.FIRST + index - 1 end
-- How far a piece lies before the one it is painted over.
Paint.LAYER = 0.012

local scaled, chance = StageModels.scaled, StageModels.chance
Paint.scaled, Paint.chance = scaled, chance

-- The colour numbers of a swatch picture.
function Paint.swatch()
    local pixels = {}
    for pixel = 0, 255 do pixels[pixel + 1] = (pixel % 16 >= 8 and 1 or 0) + (pixel >= 128 and 2 or 0) end
    return pixels
end

function Paint.polygon(builder, role, shade, light, points)
    StageModels.painted(builder, Paint.SWATCH[role], shade, light, points)
end
local polygon = Paint.polygon

-- An upright rectangle facing south.
function Paint.plate(builder, role, shade, light, x0, y0, x1, y1, z)
    polygon(builder, role, shade, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end
local plate = Paint.plate

-- A level rectangle.
function Paint.lie(builder, role, shade, light, x0, x1, z0, z1, y)
    polygon(builder, role, shade, light, { { x0, y, z1 }, { x1, y, z1 }, { x1, y, z0 }, { x0, y, z0 } })
end
local lie = Paint.lie

-- A box with dark arrises: its top and front, each a shade, with light along the top's near edge.
function Paint.box(builder, role, x0, x1, y0, y1, z0, z1, top, front, line)
    local layer, edge = Paint.LAYER, line or 0.035
    local above = builder:light((x0 + x1) / 2, y1, (z0 + z1) / 2)
    local before = builder:light((x0 + x1) / 2, (y0 + y1) / 2, z1 + 0.15)
    lie(builder, role, 3, above, x0, x1, z0, z1, y1)
    lie(builder, role, top, above, x0 + edge, x1 - edge, z0 + edge, z1 - edge * 0.6, y1 + layer)
    plate(builder, role, 3, before, x0, y0, x1, y1, z1)
    if y1 - y0 > edge * 2 then
        plate(builder, role, front, before, x0 + edge, y0 + edge * 0.6, x1 - edge, y1 - edge, z1 + layer)
        if top < front then plate(builder, role, top, before, x0 + edge, y1 - edge * 1.7, x1 - edge, y1 - edge, z1 + layer * 2) end
    end
end

-- A level disc, or an ellipse `deep` from north to south.
function Paint.disc(builder, role, shade, light, x, y, z, radius, sides, deep)
    local points = {}
    sides = sides or 16
    for step = 0, sides - 1 do
        local angle = -step * 2 * math.pi / sides
        points[#points + 1] = { x + math.cos(angle) * radius, y, z + math.sin(angle) * (deep or radius) }
    end
    polygon(builder, role, shade, light, points)
end

-- A disc facing south.
function Paint.round(builder, role, shade, light, x, y, z, radius, sides, tall)
    local points = {}
    sides = sides or 12
    for step = 0, sides - 1 do
        local angle = step * 2 * math.pi / sides
        points[#points + 1] = { x + math.cos(angle) * radius, y + math.sin(angle) * (tall or radius), z }
    end
    polygon(builder, role, shade, light, points)
end

-- A turned shape: rings { radius, height, shade of the band above it } from the bottom up, lit from the west. The last
-- ring's shade, if it has one, is its lid's. `sides` runs all round; `turn` is where the first arris stands.
function Paint.turned(builder, role, x, y, z, rings, sides, turn)
    sides, turn = sides or 16, turn or 0
    local widest = 0
    for _, ring in ipairs(rings) do widest = math.max(widest, ring[1]) end
    local light = builder:light(x, y + rings[#rings][2] * 0.6, z + widest + 0.1)
    local function at(angle, ring) return { x + math.cos(angle) * ring[1], y + ring[2], z + math.sin(angle) * ring[1] } end
    for index = 1, #rings - 1 do
        local low, high = rings[index], rings[index + 1]
        for step = 0, sides - 1 do
            local a, b = turn - step * 2 * math.pi / sides, turn - (step + 1) * 2 * math.pi / sides
            local middle = (a + b) / 2
            -- A side turned north shows only where the shape narrows upward.
            if math.sin(middle) > -0.2 or low[1] > high[1] + 0.01 then
                local lit = scaled(light, 0.96 - 0.22 * math.cos(middle))
                local ring = { at(a, low), at(b, low) }
                if high[1] > 0.005 then ring[3], ring[4] = at(b, high), at(a, high) else ring[3] = at(a, high) end
                polygon(builder, role, low[3], lit, ring)
            end
        end
    end
    local last = rings[#rings]
    if last[3] then Paint.disc(builder, role, last[3], builder:light(x, y + last[2], z), x, y + last[2] + 0.002, z, last[1], sides) end
end

function Paint.ball(builder, role, x, y, z, radius, shades, sides)
    local rings = {}
    for step = 0, 8 do
        local angle = -math.pi / 2 + step * math.pi / 8
        rings[#rings + 1] = { math.max(0.001, math.cos(angle) * radius), radius + math.sin(angle) * radius, shades[math.min(#shades, math.floor(step / 8 * #shades) + 1)] }
    end
    rings[#rings][3] = nil
    Paint.turned(builder, role, x, y, z, rings, sides or 16)
end

-- A round mark on a ball's skin, as an eye on a skull: `across` and `up` are angles from its southern point.
function Paint.spot(builder, role, shade, light, x, y, z, radius, across, up, size, tall)
    local east, high = math.sin(across), math.sin(up)
    local out = { east * math.cos(up), high, math.cos(across) * math.cos(up) }
    local right = { math.cos(across), 0, -math.sin(across) }
    local top = { -east * high, math.cos(up), -math.cos(across) * high }
    local points = {}
    for step = 0, 7 do
        local a, b = math.cos(step * math.pi / 4) * size, math.sin(step * math.pi / 4) * (tall or size)
        points[#points + 1] = { x + out[1] * radius + right[1] * a + top[1] * b, y + out[2] * radius + right[2] * a + top[2] * b, z + out[3] * radius + right[3] * a + top[3] * b }
    end
    polygon(builder, role, shade, light, points)
end

-- A skull looking south and a little up.
function Paint.skull(builder, x, y, z, radius, light)
    Paint.ball(builder, "bone", x, y, z, radius, { 2, 1, 0, 0 }, 14)
    local middle, reach = y + radius, radius * 1.06
    Paint.spot(builder, "bone", 1, light, x, middle, z, radius * 1.02, 0, -0.15, radius * 0.5, radius * 0.42)
    for _, side in ipairs({ -1, 1 }) do Paint.spot(builder, "bone", 3, light, x, middle, z, reach, side * 0.42, 0.42, radius * 0.27, radius * 0.3) end
    Paint.spot(builder, "bone", 3, light, x, middle, z, reach, 0, 0.12, radius * 0.1, radius * 0.13)
    for tooth = -1, 1 do Paint.spot(builder, "bone", 3, light, x, middle, z, reach, tooth * 0.22, -0.2, radius * 0.035, radius * 0.14) end
end

-- A stone or a lump of rock: an uneven dome of flat faces.
function Paint.boulder(builder, role, x, y, z, radius, height, seed, shades)
    local sides, ledges = 9, { { 1, 0.05 }, { 1.05, 0.38 }, { 0.78, 0.76 }, { 0.36, 1 } }
    shades = shades or { 2, 1, 0 }
    local light = builder:light(x, y + height * 0.7, z + radius)
    local function at(step, ledge)
        step = step % sides
        local angle = -step * 2 * math.pi / sides
        local out = ledges[ledge][1] * radius * (0.86 + 0.26 * chance(step, ledge, seed))
        return { x + math.cos(angle) * out, y + ledges[ledge][2] * height * (0.93 + 0.12 * chance(step, ledge, seed + 7)), z + math.sin(angle) * out * 0.82 }
    end
    for ledge = 1, #ledges - 1 do
        for step = 0, sides - 1 do
            local lit = scaled(light, 0.92 + 0.16 * chance(step, ledge, seed + 3))
            polygon(builder, role, shades[ledge], lit, { at(step, ledge), at(step + 1, ledge), at(step + 1, ledge + 1) })
            polygon(builder, role, shades[ledge], scaled(lit, 0.95), { at(step, ledge), at(step + 1, ledge + 1), at(step, ledge + 1) })
        end
    end
    local lid = {}
    for step = 0, sides - 1 do lid[#lid + 1] = at(step, #ledges) end
    polygon(builder, role, shades[#shades], light, lid)
end

-- A spike or a crystal: a leaning pyramid of `sides` faces with a paler western one.
function Paint.spike(builder, role, x, y, z, radius, height, lean_x, lean_z, shades, sides)
    sides = sides or 6
    local light = builder:light(x, y + height / 2, z + radius + 0.1)
    local tip = { x + (lean_x or 0), y + height, z + (lean_z or 0) }
    for step = 0, sides - 1 do
        local a, b = -step * 2 * math.pi / sides + 0.3, -(step + 1) * 2 * math.pi / sides + 0.3
        local across = math.cos((a + b) / 2)
        polygon(builder, role, across < -0.35 and shades[1] or across < 0.45 and shades[2] or shades[3], light,
            { { x + math.cos(a) * radius, y, z + math.sin(a) * radius }, { x + math.cos(b) * radius, y, z + math.sin(b) * radius }, tip })
    end
end

-- A bar between two points of a level or upright plane, `thick` across; `flat` lays it on the ground.
function Paint.bar(builder, role, shade, light, ax, ay, az, bx, by, bz, thick, flat)
    local dx, dy = bx - ax, flat and az - bz or by - ay
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.001 then return end
    local nx, ny = -dy / length * thick / 2, dx / length * thick / 2
    if flat then
        polygon(builder, role, shade, light, { { ax - nx, ay, az + ny }, { bx - nx, by, bz + ny }, { bx + nx, by, bz - ny }, { ax + nx, ay, az - ny } })
    else
        polygon(builder, role, shade, light, { { ax - nx, ay - ny, az }, { bx - nx, by - ny, bz }, { bx + nx, by + ny, bz }, { ax + nx, ay + ny, az } })
    end
end

-- Lights a real fire, `high` and `half` as wide to either side; false where drawn ones are asked for.
function Paint.burns(builder, x, y, z, high, half)
    if builder.drawn_fire then return false end
    builder.flames[#builder.flames + 1] = { x, y, z, high, half }
    return true
end

-- A fire with its foot at a point: a burning one (love/render/stage_fire.lua), or, where the field asks for `drawn_fire`, a
-- tongue three colours deep, its tip in the draught.
function Paint.flame(builder, x, y, z, size)
    if Paint.burns(builder, x, y + 0.08 * size, z + 0.06 * size, 0.78 * size, 0.2 * size) then return end
    local bright = { 1, 1, 1 }
    for tongue = -1, 1 do
        local at_x, at_z = x + tongue * 0.13 * size, z + (tongue == 0 and 0.05 or 0)
        local height = (tongue == 0 and 0.72 or 0.44) * size
        for ring, shade in ipairs({ 2, 1, 0 }) do
            local wide, front = (1.25 - ring * 0.29) * 0.15 * size, at_z + ring * 0.03
            local tall = height * (1.25 - ring * 0.27)
            polygon(builder, "fire", shade, bright, { { at_x, y, front }, { at_x + wide, y + tall * 0.3, front }, { at_x + tongue * 0.05, y + tall, front, 0.8 },
                { at_x - wide, y + tall * 0.3, front } })
        end
    end
end

return Paint
