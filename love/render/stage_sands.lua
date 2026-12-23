-- What lies on the southern sands and beaches: the wind's ripples, shells, old bones, driftwood, obelisks beside a
-- palace's steps, and FFA's round black hole ($4b), a shaft with a kerb of stones. Shapes are designed here as in
-- love/render/stage_models.lua.
local StageModels = require("love.render.stage_models")

local StageSands = {}

local chance, painted, scaled = StageModels.chance, StageModels.painted, StageModels.scaled
local SAND, STONE, WOOD, BRICK, GOLD, GLOOM = 0x05, 0x41, 0x5E, 0x1F, 0x1E, 0x0C
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local LIFT = 0.012

local function flat(builder, id, number, light, points, y)
    local corners = {}
    for index, point in ipairs(points) do corners[index] = { point[1], y, point[2] } end
    painted(builder, id, number, light, corners)
end

-- Three low crests across the cell, bending as the wind does; neighbours meet, for they are one wave of x and z.
function StageSands.ripples(builder, thing)
    local light = builder:light(thing.x + 0.5, thing.y, thing.z + 0.5)
    for crest = 0, 2 do
        local middle = thing.z + (crest + 0.5) / 3
        local from, to = 0.4 * chance(thing.x, crest + thing.z, 91), 1 - 0.4 * chance(thing.x, crest + thing.z, 92)
        local steps = 6
        for step = 0, steps - 1 do
            local a, b = from + (to - from) * step / steps, from + (to - from) * (step + 1) / steps
            local function bend(part) return middle + 0.09 * math.sin((thing.x + part) * 2.6 + crest) end
            local function wide(part) return 0.05 * math.sin((part - from) / (to - from) * math.pi) + 0.004 end
            flat(builder, SAND, LIGHT, light, { { thing.x + a, bend(a) + wide(a) }, { thing.x + b, bend(b) + wide(b) }, { thing.x + b, bend(b) }, { thing.x + a, bend(a) } },
                thing.y + LIFT)
        end
    end
end

function StageSands.shells(builder, thing)
    for index = 0, 3 do
        local function random(salt) return chance(thing.x + index * 2.3, thing.z, salt) end
        local x, z, size = thing.x + 0.15 + 0.7 * random(93), thing.z + 0.15 + 0.7 * random(94), 0.09 + 0.05 * random(95)
        local light, turn = builder:light(x, thing.y, z), random(96) * 1.4 - 0.7
        local function fan(grow, y, number)
            local points = { { x - math.sin(turn) * size * 0.8, z + math.cos(turn) * size * 0.8 } }
            for step = 0, 4 do
                local angle = turn - math.pi / 2 + (step - 2) * 0.42
                points[#points + 1] = { x + math.cos(angle) * size * grow, z + math.sin(angle) * size * grow }
            end
            flat(builder, STONE, number, light, points, y)
        end
        fan(1.35, thing.y + LIFT, DARK)
        fan(1.1, thing.y + LIFT * 2, WHITE)
    end
end

-- A beast's ribs standing out of the sand, and its skull before them.
function StageSands.bones(builder, thing)
    local z = thing.z + 0.5
    for rib = 0, 3 do
        local x, size = thing.x + 0.4 + rib * 0.16, 0.42 - math.abs(rib - 1) * 0.07
        local light = builder:light(x, thing.y + 0.3, z)
        for side = -1, 1, 2 do
            local points = { { 0, 0 }, { 0.6, 0.45 }, { 0.75, 0.85 }, { 0.3, 1.15 } }
            for part = 1, #points - 1 do
                local a, b = points[part], points[part + 1]
                local function at(point, out) return { x + point[2] * 0.12 + out, thing.y + point[2] * size, z + side * (0.34 - point[1] * 0.12 * point[2]) } end
                painted(builder, GLOOM, BLACK, light, { at(a, -0.045), at(a, 0.045), at(b, 0.035), at(b, -0.035) })
                local c, d, e, f = at(a, -0.028), at(a, 0.028), at(b, 0.02), at(b, -0.02)
                for _, point in ipairs({ c, d, e, f }) do point[3] = point[3] + 0.02 end
                painted(builder, STONE, WHITE, light, { c, d, e, f })
            end
        end
    end
    local x, y = thing.x + 0.17, thing.y
    local light = builder:light(x, y + 0.2, z + 0.2)
    for layer, number in ipairs({ BLACK, WHITE }) do
        local grow, front = layer == 1 and 0.025 or 0, z + 0.2 + layer * 0.01
        painted(builder, number == BLACK and GLOOM or STONE, number, light, { { x - 0.08 - grow, y, front }, { x + 0.08 + grow, y, front }, { x + 0.15 + grow, y + 0.18, front }, { x + 0.08, y + 0.32 + grow, front },
            { x - 0.08, y + 0.32 + grow, front }, { x - 0.15 - grow, y + 0.18, front } })
    end
    for side = -1, 1, 2 do
        painted(builder, GLOOM, BLACK, light, { { x + side * 0.07 - 0.03, y + 0.13, z + 0.24 }, { x + side * 0.07 + 0.03, y + 0.13, z + 0.24 },
            { x + side * 0.07 + 0.03, y + 0.21, z + 0.24 }, { x + side * 0.07 - 0.03, y + 0.21, z + 0.24 } })
    end
end

-- A bleached log the sea left, with the stub of a branch.
function StageSands.driftwood(builder, thing)
    local x0, x1, z = thing.x + 0.06, thing.x + 0.94, thing.z + 0.55
    local tilt = (chance(thing.x, thing.z, 97) - 0.5) * 0.5
    local light = scaled(builder:light(thing.x + 0.5, thing.y + 0.2, z + 0.2), 1.05)
    local function log(ax, ay, az, bx, by, bz, wide)
        painted(builder, WOOD, BLACK, light, { { ax, ay - 0.02, az + 0.03 }, { bx, by - 0.02, bz + 0.03 }, { bx, by + wide + 0.03, bz }, { ax, ay + wide + 0.03, az } })
        painted(builder, WOOD, DARK, light, { { ax + 0.02, ay, az + 0.05 }, { bx - 0.02, by, bz + 0.05 }, { bx - 0.02, by + wide * 0.5, bz + 0.04 }, { ax + 0.02, ay + wide * 0.5, az + 0.04 } })
        painted(builder, STONE, WHITE, light, { { ax + 0.02, ay + wide * 0.45, az + 0.06 }, { bx - 0.02, by + wide * 0.45, bz + 0.06 }, { bx - 0.02, by + wide, bz + 0.02 },
            { ax + 0.02, ay + wide, az + 0.02 } })
    end
    log(x0, thing.y, z - tilt / 2, x1, thing.y + 0.05, z + tilt / 2, 0.17)
    log(x0 + 0.5, thing.y + 0.1, z, x0 + 0.72, thing.y + 0.42, z - 0.1, 0.09)
end

-- A square needle of brick on a plinth, with a gold tip.
local NEEDLE = { half = 0.27, top = 0.15, high = 2.3, tip = 0.36, plinth = 0.24 }

function StageSands.obelisk(builder, thing)
    local x, z, y = thing.x + 0.5, thing.z + 0.55, thing.y
    local light = builder:light(x, y + 1.2, z + 0.5)
    -- `grow` widens a dark outline behind the face it frames.
    local function side(id, number, low, high, half0, half1, grow)
        grow = grow or 0
        local back = grow > 0 and 0.03 or 0
        painted(builder, id, number, light, { { x - half0 - grow, y + low, z + half0 - back }, { x + half0 + grow, y + low, z + half0 - back },
            { x + half1 + grow, y + high, z + half1 - back }, { x - half1 - grow, y + high, z + half1 - back } })
    end
    local base = NEEDLE.half + 0.13
    side(BRICK, BLACK, 0, NEEDLE.plinth, base, base, 0.03)
    side(BRICK, LIGHT, 0.04, NEEDLE.plinth - 0.03, base, base)
    painted(builder, BRICK, WHITE, light, { { x - base, y + NEEDLE.plinth, z + base }, { x + base, y + NEEDLE.plinth, z + base }, { x + base, y + NEEDLE.plinth, z - base },
        { x - base, y + NEEDLE.plinth, z - base } })
    local courses = 6
    for course = 0, courses - 1 do
        local function half(part) return NEEDLE.half + (NEEDLE.top - NEEDLE.half) * part end
        local low, high = course / courses, (course + 1) / courses
        local y0, y1 = NEEDLE.plinth + low * NEEDLE.high, NEEDLE.plinth + high * NEEDLE.high
        side(BRICK, BLACK, y0, y1, half(low), half(high), 0.03)
        local function face(from, to, number, layer)
            local a, b = half(low), half(high)
            painted(builder, BRICK, number, light, { { x + a * from, y + y0 + 0.03, z + a + layer }, { x + a * to, y + y0 + 0.03, z + a + layer },
                { x + b * to, y + y1, z + b + layer }, { x + b * from, y + y1, z + b + layer } })
        end
        face(-1, 1, LIGHT, 0.01)
        face(-1, -0.35, WHITE, 0.02)
        -- A sign cut into each course.
        if course % 2 == 1 then face(-0.1, 0.5, DARK, 0.02) else face(0.05, 0.25, DARK, 0.02) end
    end
    local crown = NEEDLE.plinth + NEEDLE.high
    side(GOLD, BLACK, crown, crown + NEEDLE.tip + 0.05, NEEDLE.top, 0, 0.04)
    painted(builder, GOLD, LIGHT, light, { { x - NEEDLE.top, y + crown + 0.02, z + NEEDLE.top + 0.02 }, { x + NEEDLE.top, y + crown + 0.02, z + NEEDLE.top + 0.02 },
        { x, y + crown + NEEDLE.tip, z + 0.05 } })
    painted(builder, GOLD, WHITE, light, { { x - NEEDLE.top, y + crown + 0.02, z + NEEDLE.top + 0.03 }, { x - NEEDLE.top * 0.2, y + crown + 0.02, z + NEEDLE.top + 0.03 },
        { x, y + crown + NEEDLE.tip, z + 0.06 } })
end

-- A shaft going straight down: its far wall is seen below the kerb, courses of stone that end in the dark.
-- It lies in the south of its cell and is a little flattened, so that whoever is held at its northern edge stands on the kerb.
local SHAFT = { radius = 0.44, sides = 14, middle = 0.68, flat = 0.78 }

function StageSands.pit(builder, thing)
    local x, z, y = thing.x + 0.5, thing.z + SHAFT.middle, thing.y + LIFT
    local light = builder:light(x, y + 0.1, z)
    local function around(angle, radius, up) return { x + math.cos(angle) * radius, y + (up or 0), z + math.sin(angle) * radius * SHAFT.flat } end
    local disc = {}
    for side = 0, SHAFT.sides - 1 do disc[#disc + 1] = around(side * 2 * math.pi / SHAFT.sides, SHAFT.radius) end
    painted(builder, GLOOM, BLACK, light, disc)
    -- The lit upper courses of the far wall, drawn on the opening as the eye sees them: crescents along its northern edge.
    for course, number in ipairs({ LIGHT, DARK }) do
        local from, to = (course - 1) * 0.12, course * 0.12 - 0.02
        for side = 0, 9 do
            local a, b = math.pi + side * math.pi / 10, math.pi + (side + 0.9) * math.pi / 10
            local function low(angle, down) return { x + math.cos(angle) * SHAFT.radius * 0.97, y + course * 0.002, z + math.sin(angle) * SHAFT.radius * 0.97 * SHAFT.flat - math.sin(angle) * down } end
            painted(builder, STONE, number, scaled(light, 1.05 - course * 0.3), { low(a, from), low(b, from), low(b, to), low(a, to) })
        end
    end
    -- The kerb: rough stones round the edge.
    for side = 0, SHAFT.sides - 1 do
        local a, b = (side + 0.06) * 2 * math.pi / SHAFT.sides, (side + 0.94) * 2 * math.pi / SHAFT.sides
        local high, out = 0.12 + 0.09 * chance(side, thing.x, 98), SHAFT.radius + 0.13 + 0.05 * chance(side, thing.z, 99)
        painted(builder, GLOOM, BLACK, light, { around(a, out + 0.03), around(b, out + 0.03), around(b, out, high), around(a, out, high) })
        painted(builder, STONE, DARK, light, { around(a, out + 0.04, 0.03), around(b, out + 0.04, 0.03), around(b, out + 0.01, high - 0.02), around(a, out + 0.01, high - 0.02) })
        painted(builder, STONE, chance(side, 3, 90) < 0.5 and WHITE or LIGHT, light, { around(a, out, high), around(b, out, high), around(b, SHAFT.radius - 0.02, high),
            around(a, SHAFT.radius - 0.02, high) })
    end
end

return StageSands
