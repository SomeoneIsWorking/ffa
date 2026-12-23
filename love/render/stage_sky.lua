-- The sky seen from above: its open blue with streaks of haze, and the rope bridge hung over it. Its clouds are
-- love/render/stage_cloud.lua's.
local StageModels = require("love.render.stage_models")

local StageSky = {}

local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance
-- The map's own pictures: the open sky, and one that holds all four colours and carries the haze's.
local SKY, HAZE = 0xE4, 0xA2
local PICTURES = StageModels.PICTURES
-- Plain colour with no shading of its own, for what is all light.
local function lit(builder, id, number, corners)
    local u, v = StageModels.ink(builder, id, number)
    for index = 2, #corners - 1 do
        for _, corner in ipairs({ corners[1], corners[index], corners[index + 1] }) do
            builder:vertex(id, corner[1], corner[2], corner[3], u, v, { 1, 1, 1 })
        end
    end
end
local ROPE = { post = 1.05, sag = 0.3, thick = 0.045 }

-- The open sky takes no shadow and has no edges: it is plainly lit, whatever stands over it.
function StageSky.sky(builder, x, z, level)
    lit(builder, SKY, 1, { { x, level + 0.01, z + 1 }, { x + 1, level + 0.01, z + 1 }, { x + 1, level + 0.01, z }, { x, level + 0.01, z } })
    -- Far down, thin streaks of haze.
    if chance(x, z, 321) > 0.82 then
        local wide, at = 0.3 + 0.5 * chance(x, z, 322), z + 0.2 + 0.6 * chance(x, z, 323)
        for row = 0, 1 do
            lit(builder, HAZE, 1, { { x + 0.1 * row, level + 0.02, at + row / 16 + 1 / 16 }, { x + wide - 0.12 * row, level + 0.02, at + row / 16 + 1 / 16 },
                { x + wide - 0.12 * row, level + 0.02, at + row / 16 }, { x + 0.1 * row, level + 0.02, at + row / 16 } })
        end
    end
end

-- A bridge of planks hung on ropes from posts at either cliff: two hand ropes that sag, hangers down to the deck, the deck
-- itself level, as FFA walks it.
function StageSky.rope_bridge(builder, span)
    local x0, x1, y = span.x, span.x1 + 1, span.y
    local north, south = span.z + 0.1, span.z + 0.92
    local length = x1 - x0
    local wood = PICTURES.wall
    for plank = 0, length * 4 - 1 do
        local a, b = x0 + plank / 4 + 0.015, x0 + (plank + 1) / 4 - 0.02
        local tilt = 0.035 * (chance(plank, span.z, 341) - 0.5)
        local light = scaled(builder:light((a + b) / 2, y + 0.1, span.z + 0.6), 0.86 + 0.2 * chance(plank, span.z, 342))
        local near = south + 0.06 * chance(plank, span.z, 343)
        painted(builder, wood, chance(plank, span.z, 344) > 0.6 and 0 or 1, light, { { a, y + tilt, near }, { b, y - tilt, near }, { b, y - tilt, north }, { a, y + tilt, north } })
        painted(builder, wood, 2, light, { { a, y + 0.004 + tilt, span.z + 0.55 }, { b, y + 0.004 - tilt, span.z + 0.55 }, { b, y + 0.004 - tilt, span.z + 0.5 }, { a, y + 0.004 + tilt, span.z + 0.5 } })
        painted(builder, wood, 3, light, { { a, y - 0.13, near }, { b, y - 0.13, near }, { b, y - tilt, near }, { a, y + tilt, near } })
    end
    for _, z in ipairs({ north - 0.02, south + 0.05 }) do
        local function height(x) return y + ROPE.post - ROPE.sag * math.sin(math.pi * (x - x0) / length) end
        for part = 0, length * 2 - 1 do
            local a, b = x0 + part / 2, x0 + (part + 1) / 2
            local light = builder:light((a + b) / 2, y + 1, z + 0.1)
            for _, rope in ipairs({ { height(a), height(b) }, { y - 0.04, y - 0.04 } }) do
                painted(builder, wood, 3, light, { { a, rope[1] - ROPE.thick, z }, { b, rope[2] - ROPE.thick, z }, { b, rope[2] + ROPE.thick, z }, { a, rope[1] + ROPE.thick, z } })
                painted(builder, wood, 1, light, { { a, rope[1], z + 0.01 }, { b, rope[2], z + 0.01 }, { b, rope[2] + ROPE.thick * 0.7, z + 0.01 }, { a, rope[1] + ROPE.thick * 0.7, z + 0.01 } })
            end
            painted(builder, wood, 3, light, { { a - 0.02, y - 0.05, z }, { a + 0.02, y - 0.05, z }, { a + 0.02, height(a), z }, { a - 0.02, height(a), z } })
            painted(builder, wood, 1, light, { { a - 0.045, height(a) - 0.09, z + 0.015 }, { a + 0.045, height(a) - 0.09, z + 0.015 }, { a + 0.045, height(a) + 0.06, z + 0.015 }, { a - 0.045, height(a) + 0.06, z + 0.015 } })
        end
        for _, x in ipairs({ x0 - 0.12, x1 + 0.12 }) do
            local light = builder:light(x, y + 0.8, z + 0.2)
            StageModels.turned(builder, PICTURES.post, light, x, z, y - 0.1, { { 0.13, 0, 15 / 16 }, { 0.12, ROPE.post + 0.1, 6 / 16 }, { 0.15, ROPE.post + 0.14, 5 / 16 },
                { 0.13, ROPE.post + 0.34, 2 / 16 } }, 4 / 16, 12 / 16, 5, 0, nil, { 0.5, 2 / 16, 0.1, 0.05 })
        end
    end
end

return StageSky
