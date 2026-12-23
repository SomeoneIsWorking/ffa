-- What makes a castle a palace of the southern sands (`style=palace`): glazed domes with gold finials on its towers
-- and over its hall, and long banners beside its gate. FFA draws only brick and a gate there; these are designed here.
local StageModels = require("love.render.stage_models")

local StagePalace = {}

local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance

-- Pictures map $00 never shows, for the glaze (`colour glaze $1d`) and the gold (`colour fire $1e`).
local GLAZE, GOLD = 0x1D, 0x1E
StagePalace.GLAZE = GLAZE
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
-- An onion dome from its drum to its tip: { part of its radius, part of its height }.
local ONION = { { 0.86, 0 }, { 1, 0.14 }, { 1.04, 0.28 }, { 0.98, 0.43 }, { 0.8, 0.58 }, { 0.54, 0.71 }, { 0.29, 0.82 }, { 0.12, 0.92 }, { 0.02, 1 } }
-- Ribs round the half that is seen, and how high a dome is for its radius.
local RIBS, STEEP = 12, 1.75
local BALLS = { { 0.05, 0.13 }, { 0.3, 0.09 }, { 0.48, 0.06 } }

-- The dome's height over its foot, its finial's tip included.
function StagePalace.height(radius)
    return radius * STEEP + 0.75
end

local function finial(builder, light, x, y, z)
    painted(builder, GOLD, DARK, light, { { x - 0.03, y - 0.1, z }, { x + 0.03, y - 0.1, z }, { x + 0.008, y + 0.75, z }, { x - 0.008, y + 0.75, z } })
    for _, ball in ipairs(BALLS) do
        for layer, number in ipairs({ BLACK, LIGHT, WHITE }) do
            local radius, points = ball[2] * ({ 1.25, 1, 0.45 })[layer], {}
            local off = layer == 3 and ball[2] * 0.3 or 0
            for step = 0, 7 do
                local angle = (step + 0.5) * math.pi / 4
                points[#points + 1] = { x - off + math.cos(angle) * radius, y + ball[1] + off + math.sin(angle) * radius, z + layer * 0.01 }
            end
            painted(builder, GOLD, number, light, points)
        end
    end
end

-- A ribbed dome standing on (x, y, z), with a gold band at its foot.
function StagePalace.dome(builder, light, x, y, z, radius)
    local high = radius * STEEP
    local function at(angle, ring, out)
        local reach = ring[1] * radius + (out or 0)
        return { x - math.cos(angle) * reach, y + ring[2] * high, z + math.sin(angle) * reach }
    end
    for rib = 0, RIBS - 1 do
        local a, b = rib * math.pi / RIBS, (rib + 1) * math.pi / RIBS
        for ring = 1, #ONION - 1 do
            local low, top = ONION[ring], ONION[ring + 1]
            local lit = scaled(light, 0.94 + 0.12 * chance(rib + x, ring, 81))
            painted(builder, GLAZE, rib % 2 == 0 and LIGHT or DARK, lit, { at(a, low), at(b, low), at(b, top), at(a, top) })
            -- The seam between two ribs.
            painted(builder, GLAZE, BLACK, light, { at(b - 0.02, low, 0.012), at(b + 0.02, low, 0.012), at(b + 0.02, top, 0.012), at(b - 0.02, top, 0.012) })
        end
        local foot, band = { ONION[1][1] + 0.05, -0.04 }, { ONION[1][1] + 0.05, 0.07 }
        painted(builder, GOLD, LIGHT, light, { at(a, foot), at(b, foot), at(b, band), at(a, band) })
        painted(builder, GOLD, DARK, light, { at(a, { foot[1], -0.04 }, 0.01), at(b, { foot[1], -0.04 }, 0.01), at(b, { foot[1], -0.005 }, 0.01),
            at(a, { foot[1], -0.005 }, 0.01) })
    end
    -- The gleam of the glaze, toward the afternoon sun.
    for ring = 2, 4 do
        local low, top = ONION[ring], ONION[ring + 1]
        painted(builder, GLAZE, WHITE, light, { at(0.98, low, 0.02), at(1.1, low, 0.02), at(1.12, top, 0.02), at(1, top, 0.02) })
    end
    finial(builder, light, x, y + high, z)
end

-- A banner hung on a wall: x of its middle, the heights of its rod and its points, and the wall's face.
function StagePalace.banner(builder, x, top, bottom, front)
    local light = builder:light(x, (top + bottom) / 2, front + 0.3)
    local half, z = 0.3, front + 0.05
    local function cloth(number, grow, id, layer)
        painted(builder, id, number, light, { { x - half - grow, top, z + layer }, { x + half + grow, top, z + layer }, { x + half + grow, bottom + 0.3 - grow, z + layer },
            { x, bottom - grow * 1.6, z + layer }, { x - half - grow, bottom + 0.3 - grow, z + layer } })
    end
    cloth(BLACK, 0.035, GLAZE, 0)
    cloth(LIGHT, -0.005, GOLD, 0.01)
    cloth(DARK, -0.06, GLAZE, 0.02)
    -- A sun on it.
    local middle = (top + bottom) / 2 + 0.25
    for ray = 0, 7 do
        local angle = ray * math.pi / 4
        local ax, ay = math.cos(angle), math.sin(angle)
        painted(builder, GOLD, LIGHT, light, { { x + ax * 0.2, middle + ay * 0.3, z + 0.03 }, { x - ay * 0.05, middle + ax * 0.075, z + 0.03 },
            { x + ay * 0.05, middle - ax * 0.075, z + 0.03 } })
    end
    painted(builder, GOLD, WHITE, light, { { x - 0.07, middle, z + 0.04 }, { x, middle - 0.11, z + 0.04 }, { x + 0.07, middle, z + 0.04 }, { x, middle + 0.11, z + 0.04 } })
    painted(builder, GOLD, DARK, light, { { x - 0.4, top - 0.03, z + 0.05 }, { x + 0.4, top - 0.03, z + 0.05 }, { x + 0.4, top + 0.05, z + 0.05 }, { x - 0.4, top + 0.05, z + 0.05 } })
end

return StagePalace
