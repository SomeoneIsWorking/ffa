-- The way down from the snowfield: a steep timber stair bolted to the cliff, a landing on piles in the river, and planks
-- hung on ropes from there to the far bank. Where it runs is `Stage.bridge_point` (love/world/stage.lua).
local StageModels = require("love.render.stage_models")

local StageGangway = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

local TREAD, TREAD_DEEP, THICK = 0.3, 0.2, 0.09
-- The landing's reach from the stair's foot, and how deep its piles stand.
local LANDING, PILES = 0.7, 5.6
local ROPE = { high = 0.72, slack = 0.3, thick = 0.035, hangers = 9 }
local PLANKS = 5

-- A board from west to east: its top, wearing a plank of FFA's bridge, and its front edge.
local function board(builder, light, x0, x1, y, back, front, salt)
    local row = (salt % 3) * 4
    polygon(builder, PICTURES.bridge, light, { { x0, y, front, 1 / 16, (row + 4) / 16 }, { x1, y, front, 15 / 16, (row + 4) / 16 },
        { x1, y, back, 15 / 16, (row + 1) / 16 }, { x0, y, back, 1 / 16, (row + 1) / 16 } })
    painted(builder, PICTURES.wall, 2, scaled(light, 0.85), { { x0, y - THICK, front }, { x1, y - THICK, front }, { x1, y, front }, { x0, y, front } })
end

-- A squared timber standing up, its west side lit and its head pale.
local function post(builder, x, z, foot, top, wide)
    local light = builder:light(x, math.max(foot + 0.2, top - 0.3), z + 0.2)
    painted(builder, PICTURES.wall, 3, light, { { x - wide, foot, z }, { x + wide, foot, z }, { x + wide, top, z }, { x - wide, top, z } })
    painted(builder, PICTURES.wall, 1, light, { { x - wide * 0.7, foot, z + 0.01 }, { x + wide * 0.2, foot, z + 0.01 }, { x + wide * 0.2, top, z + 0.01 },
        { x - wide * 0.7, top, z + 0.01 } })
    painted(builder, PICTURES.wall, 0, light, { { x - wide, top, z + 0.01 }, { x + wide, top, z + 0.01 }, { x + wide, top, z - wide * 2 }, { x - wide, top, z - wide * 2 } })
end

-- A straight beam or rope between two points, seen from the front and from above.
local function beam(builder, light, from, to, thick, number)
    painted(builder, PICTURES.wall, 3, light, { { from[1], from[2] - thick, from[3] }, { to[1], to[2] - thick, to[3] }, { to[1], to[2], to[3] }, { from[1], from[2], from[3] } })
    painted(builder, PICTURES.wall, number, light, { { from[1] - thick, from[2], from[3] + 0.01 }, { from[1] + thick, from[2], from[3] + 0.01 },
        { to[1] + thick, to[2], to[3] + 0.01 }, { to[1] - thick, to[2], to[3] + 0.01 } })
end

local function stair(builder, bridge, west, east)
    local top, bottom = bridge.north.level, bridge.south.level
    local steps = math.floor((top - bottom) / TREAD + 0.5)
    local function at(part) return bridge.z0 + 0.06 + (bridge.landing - bridge.z0 - 0.06) * part, top + (bottom - top) * part end
    for step = 0, steps - 1 do
        local z, y = at((step + 0.5) / steps)
        local light = scaled(builder:light((west + east) / 2, y + 0.2, z + 0.4), 0.92 + 0.16 * chance(step, bridge.x, 81))
        board(builder, light, west + 0.05, east - 0.05, y, z - 0.04, z + TREAD_DEEP, step)
    end
    for _, x in ipairs({ west, east }) do
        for part = 0, 5 do
            local za, ya = at(part / 6)
            local zb, yb = at((part + 1) / 6)
            local light = builder:light(x, yb + 0.4, zb + 0.3)
            -- The string the treads are let into, and the handrail over it.
            painted(builder, PICTURES.wall, 1, light, { { x - 0.06, yb - 0.1, zb + 0.16 }, { x + 0.06, yb - 0.1, zb + 0.16 }, { x + 0.06, ya - 0.1, za + 0.16 },
                { x - 0.06, ya - 0.1, za + 0.16 } })
            beam(builder, light, { x, ya + 0.62, za + 0.24 }, { x, yb + 0.62, zb + 0.24 }, 0.045, 0)
            if part % 2 == 0 then post(builder, x, zb + 0.2, yb - 0.15, yb + 0.66, 0.045) end
        end
        post(builder, x, bridge.z0 - 0.1, top - 0.1, top + 0.85, 0.075)
    end
end

local function landing(builder, bridge, west, east)
    local level, from, to = bridge.south.level, bridge.landing - 0.15, bridge.landing + LANDING
    local boards = 5
    for index = 0, boards - 1 do
        local back, front = from + (to - from) * index / boards, from + (to - from) * (index + 1) / boards - 0.025
        board(builder, scaled(builder:light(bridge.x + 0.5, level + 0.1, front), 0.95 + 0.1 * chance(index, bridge.z0, 82)), west - 0.18, east + 0.18, level, back, front, index)
    end
    for side, x in ipairs({ west - 0.1, east + 0.1 }) do
        post(builder, x, to - 0.04, level - PILES, level - THICK, 0.09)
        post(builder, x, to + 0.02, level - 0.1, level + ROPE.high + 0.16, 0.075)
        local other = side == 1 and east + 0.1 or west - 0.1
        beam(builder, builder:light(bridge.x + 0.5, level - 1.5, to + 0.2), { x, level - 0.4, to - 0.03 }, { other, level - 2.4, to - 0.03 }, 0.06, 1)
    end
end

function StageGangway.gangway(builder, bridge)
    local west, east = bridge.x + 0.06, bridge.x + 0.94
    local level = bridge.south.level
    stair(builder, bridge, west, east)
    landing(builder, bridge, west, east)
    -- The hung deck, plank by plank with a gap between.
    local first = bridge.landing + LANDING
    local length = bridge.z1 + 0.1 - first
    local planks = math.floor(length * PLANKS + 0.5)
    local function hung(z, slack) return -slack * math.sin(math.pi * math.max(0, math.min(1, (z - first) / length))) end
    for plank = 0, planks - 1 do
        local back, front = first + plank * length / planks, first + (plank + 1) * length / planks - 0.05
        local light = scaled(builder:light(bridge.x + 0.5, level + 0.1, front), 0.9 + 0.2 * chance(plank, bridge.x, 83))
        local skew = 0.05 * (chance(plank, bridge.x, 84) - 0.5)
        board(builder, light, west + skew, east + skew, level + 0.02 + hung((back + front) / 2, 0.2), back, front, plank)
    end
    for _, x in ipairs({ west - 0.03, east + 0.03 }) do
        for part = 0, ROPE.hangers - 1 do
            local za, zb = first + length * part / ROPE.hangers, first + length * (part + 1) / ROPE.hangers
            local ya, yb = level + ROPE.high + hung(za, ROPE.slack), level + ROPE.high + hung(zb, ROPE.slack)
            local light = builder:light(x, yb, zb)
            beam(builder, light, { x, ya, za }, { x, yb, zb }, ROPE.thick, 0)
            painted(builder, PICTURES.wall, 1, light, { { x - 0.015, level + hung(zb, 0.2), zb }, { x + 0.015, level + hung(zb, 0.2), zb }, { x + 0.015, yb, zb },
                { x - 0.015, yb, zb } })
        end
        post(builder, x, bridge.z1 + 0.12, level - 0.1, level + ROPE.high + 0.16, 0.075)
    end
end

return StageGangway
