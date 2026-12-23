-- What is left of a great house: round columns of stacked drums, whole or broken off (record `column`), and the brick
-- facing that still clings to a cliff they once stood before (`facing`).
local StageModels = require("love.render.stage_models")

local StageRuin = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
-- The castle's brick, and a castle picture that holds all four colours.
local BRICK, INK = 0x55, 0x1F
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local SIDES, DRUM, RADIUS = 12, 1.15, 0.4
-- The half toward the camera, from the lit west to the dark east, as FFA shades a column.
local SHADES = { LIGHT, WHITE, WHITE, WHITE, LIGHT, WHITE, LIGHT, LIGHT, DARK, LIGHT, DARK, DARK }

local function ring(builder, light, x, z, r0, y0, r1, y1, number)
    for side = 0, SIDES - 1 do
        local a, b = math.pi * side / SIDES, math.pi * (side + 1) / SIDES
        painted(builder, INK, number or SHADES[side + 1], scaled(light, 1.06 - 0.022 * side), {
            { x - math.cos(a) * r0, y0, z + math.sin(a) * r0 * 0.9 }, { x - math.cos(b) * r0, y0, z + math.sin(b) * r0 * 0.9 },
            { x - math.cos(b) * r1, y1, z + math.sin(b) * r1 * 0.9 }, { x - math.cos(a) * r1, y1, z + math.sin(a) * r1 * 0.9 } })
    end
end

local function disc(builder, number, light, x, y, z, radius)
    local points = {}
    for step = 0, 15 do
        local angle = step * math.pi / 8
        points[#points + 1] = { x + math.cos(angle) * radius, y, z + math.sin(angle) * radius * 0.9 }
    end
    painted(builder, INK, number, light, points)
end

local function box(builder, light, x, z, half, y0, y1)
    painted(builder, INK, LIGHT, light, { { x - half, y0, z + half }, { x + half, y0, z + half }, { x + half, y1, z + half }, { x - half, y1, z + half } })
    painted(builder, INK, BLACK, light, { { x - half, y0 - 0.05, z + half - 0.01 }, { x + half, y0 - 0.05, z + half - 0.01 }, { x + half, y0, z + half - 0.01 }, { x - half, y0, z + half - 0.01 } })
    painted(builder, INK, WHITE, light, { { x - half, y1, z + half }, { x + half, y1, z + half }, { x + half, y1, z - half }, { x - half, y1, z - half } })
end

function StageRuin.column(builder, column)
    local x, z, foot, top = column.x + 0.5, column.z + 0.45, column.y, column.y + column.high
    local low = builder:light(x, foot + 0.3, z + 0.7)
    -- A square plinth, the rounded base on it, then the drums, each a shade of its own with a dark joint.
    box(builder, low, x, z, 0.52, foot, foot + 0.16)
    ring(builder, low, x, z, 0.5, foot + 0.16, 0.52, foot + 0.27)
    ring(builder, low, x, z, 0.52, foot + 0.27, 0.41, foot + 0.4)
    local drums = math.max(1, math.floor((column.high - 0.4) / DRUM + 0.5))
    local shaft = top - (column.broken and 0 or 0.5)
    for drum = 0, drums - 1 do
        local y0 = foot + 0.4 + (shaft - foot - 0.4) * drum / drums
        local y1 = foot + 0.4 + (shaft - foot - 0.4) * (drum + 1) / drums
        local r0, r1 = RADIUS - 0.05 * drum / drums, RADIUS - 0.05 * (drum + 1) / drums
        local slip = column.broken and drum == drums - 1 and 0.06 or 0
        local light = scaled(builder:light(x, (y0 + y1) / 2, z + 0.6), 0.96 + 0.1 * chance(column.x + drum, column.z, 271))
        ring(builder, light, x + slip, z, r0, y0 + 0.05, r1, y1)
        ring(builder, light, x, z, r0 - 0.02, y0, r0 - 0.02, y0 + 0.05, BLACK)
        -- A chip out of one edge.
        if chance(column.x, drum, 272) > 0.45 then
            local side = 0.25 + 1.6 * chance(column.x, drum, 273)
            local cx, cz = x - math.cos(side) * (r0 + 0.01), z + math.sin(side) * (r0 + 0.015) * 0.9
            painted(builder, INK, DARK, light, { { cx - 0.09, y0 + 0.05, cz }, { cx + 0.08, y0 + 0.05, cz }, { cx + 0.03, y0 + 0.2, cz }, { cx - 0.05, y0 + 0.16, cz } })
        end
    end
    local light = builder:light(x, top + 0.2, z + 0.5)
    if column.broken then
        -- The break: a torn rim, higher at the back, round a rough floor.
        local r = RADIUS - 0.05
        for side = 0, 7 do
            local a, b = math.pi + math.pi * side / 8, math.pi + math.pi * (side + 1) / 8
            local rise = 0.12 + 0.3 * chance(column.x + side, column.z, 274)
            painted(builder, INK, side < 5 and LIGHT or DARK, light, { { x + 0.06 + math.cos(a) * r, top, z + math.sin(a) * r * 0.9 }, { x + 0.06 + math.cos(b) * r, top, z + math.sin(b) * r * 0.9 },
                { x + 0.06 + math.cos((a + b) / 2) * r * 0.9, top + rise, z + math.sin((a + b) / 2) * r * 0.8 } })
        end
        disc(builder, LIGHT, light, x + 0.06, top, z, r)
        disc(builder, WHITE, light, x + 0.02, top + 0.01, z + 0.03, r * 0.62)
        return
    end
    ring(builder, light, x, z, RADIUS - 0.05, shaft, RADIUS - 0.02, shaft + 0.06, DARK)
    ring(builder, light, x, z, RADIUS - 0.03, shaft + 0.06, 0.5, shaft + 0.26)
    -- The abacus: a slab with a sunk panel, worn dark along its east side.
    local half, mid = 0.49, shaft + 0.38
    box(builder, scaled(light, 0.9), x, z, half - 0.05, shaft + 0.26, mid)
    box(builder, light, x, z, half, mid, top)
    local function panel(number, west, east, back, front, up)
        painted(builder, INK, number, light, { { x + west, top + up, z + front }, { x + east, top + up, z + front }, { x + east, top + up, z + back }, { x + west, top + up, z + back } })
    end
    panel(LIGHT, 0.32, half, -half, half, 0.004)
    panel(DARK, -0.3, 0.3, -0.3, 0.3, 0.006)
    panel(LIGHT, -0.26, 0.3, -0.26, 0.3, 0.008)
end

-- The bricks left on one cell of cliff: `high` levels of them, their upper edge broken away in steps of a course.
function StageRuin.facing(builder, facing)
    local z, courses = facing.z + 1.15, math.floor(facing.high * 4 + 0.5)
    for course = 0, courses - 1 do
        for half = 0, 3 do
            -- Toward the top bricks are missing here and there, never below one that still holds.
            local lost = math.floor(3.2 * chance(facing.x * 4 + half, facing.z, 281))
            if course < courses - lost or facing.high >= facing.full then
                local x0, y0 = facing.x + half / 4, facing.y + course / 4
                local light = scaled(builder:light(x0 + 0.12, y0 + 0.1, z + 0.12), 0.94 + 0.12 * chance(facing.x * 4 + half, course, 282))
                local u, v = half / 4, 1 - (course % 4) / 4
                polygon(builder, BRICK, light, { { x0, y0, z, u, v }, { x0 + 0.25, y0, z, u + 0.25, v }, { x0 + 0.25, y0 + 0.25, z, u + 0.25, v - 0.25 }, { x0, y0 + 0.25, z, u, v - 0.25 } })
                if course == courses - lost - 1 then
                    painted(builder, INK, WHITE, light, { { x0, y0 + 0.25, z }, { x0 + 0.25, y0 + 0.25, z }, { x0 + 0.25, y0 + 0.25, z - 0.15 }, { x0, y0 + 0.25, z - 0.15 } })
                    painted(builder, INK, BLACK, light, { { x0, y0 + 0.21, z + 0.005 }, { x0 + 0.25, y0 + 0.21, z + 0.005 }, { x0 + 0.25, y0 + 0.25, z + 0.005 }, { x0, y0 + 0.25, z + 0.005 } })
                end
            end
        end
    end
    -- The skirting: a moulding on a row of dentils.
    local light = builder:light(facing.x + 0.5, facing.y + 0.3, z + 0.3)
    local function strip(number, x0, x1, y0, y1, out)
        painted(builder, INK, number, light, { { x0, y0, z + out }, { x1, y0, z + out }, { x1, y1, z + out }, { x0, y1, z + out } })
    end
    strip(BLACK, facing.x, facing.x + 1, facing.y, facing.y + 0.24, 0.05)
    for tooth = 0, 4 do strip(LIGHT, facing.x + tooth / 5 + 0.03, facing.x + tooth / 5 + 0.15, facing.y + 0.02, facing.y + 0.17, 0.07) end
    strip(DARK, facing.x, facing.x + 1, facing.y + 0.22, facing.y + 0.3, 0.09)
    strip(WHITE, facing.x, facing.x + 1, facing.y + 0.3, facing.y + 0.36, 0.09)
    painted(builder, INK, WHITE, light, { { facing.x, facing.y + 0.36, z + 0.09 }, { facing.x + 1, facing.y + 0.36, z + 0.09 }, { facing.x + 1, facing.y + 0.36, z }, { facing.x, facing.y + 0.36, z } })
end

return StageRuin
