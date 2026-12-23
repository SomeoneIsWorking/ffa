-- The way over a castle's moat: a drawbridge let down on its chains from the gate to a stone landing on the far bank,
-- and the coping along the quay before the walls. Shapes are designed here; FFA's bridge picture ($56) gives the boards.
local StageModels = require("love.render.stage_models")

local StageMoat = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

-- FFA's boards with the rail at their left, and a castle picture that holds all four colours.
local BOARDS, STONE = 0x56, 0x1F
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local BOARD, THICK, BEAM = 4, 0.14, 0.16
local CHAIN = { high = 3.5, link = 0.2, wide = 0.05, foot = 0.35 }
local COPING = { long = 0.5, high = 0.16, deep = 0.3 }

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

-- A flat piece that slopes from north to south.
local function slope(builder, id, number, light, x0, x1, y0, z0, y1, z1)
    painted(builder, id, number, light, { { x0, y1, z1 }, { x1, y1, z1 }, { x1, y0, z0 }, { x0, y0, z0 } })
end

local function boards(builder, bridge)
    local x0, x1 = bridge.x0, bridge.x1 + 1
    for board = 0, (bridge.z1 - bridge.z0) * BOARD - 1 do
        local z0, z1 = bridge.z0 + board / BOARD, bridge.z0 + (board + 1) / BOARD
        local y0, y1 = bridge:height(z0), bridge:height(z1)
        local light = scaled(builder:light((x0 + x1) / 2, y0 + 0.2, (z0 + z1) / 2), 0.92 + 0.16 * chance(board, x0, 191))
        local v = (board % BOARD) / BOARD
        for x = x0, x1 - 1 do
            polygon(builder, BOARDS, light, { { x, y1, z1, 0.32, v + 0.24 }, { x + 1, y1, z1, 0.98, v + 0.24 }, { x + 1, y0, z0, 0.98, v + 0.01 }, { x, y0, z0, 0.32, v + 0.01 } })
        end
        slope(builder, STONE, BLACK, light, x0, x1, y1 + 0.006, z1 - 0.03, y1 + 0.004, z1)
        for _, nail in ipairs({ x0 + 0.24, (x0 + x1) / 2, x1 - 0.24 }) do
            slope(builder, STONE, WHITE, light, nail - 0.03, nail + 0.03, y0 + 0.005, z0 + 0.08, y0 + 0.005, z0 + 0.13)
        end
    end
    for _, x in ipairs({ x0, x1 - BEAM }) do
        local light = builder:light(x + BEAM / 2, bridge:height(bridge.z0) + 0.3, bridge.z1 - 0.5)
        local y0, y1 = bridge:height(bridge.z0) + 0.1, bridge:height(bridge.z1) + 0.1
        slope(builder, PICTURES.wall, 1, light, x, x + BEAM, y0, bridge.z0, y1, bridge.z1)
        slope(builder, PICTURES.wall, 3, light, x == x0 and x + BEAM or x - 0.035, x == x0 and x + BEAM + 0.035 or x, y0 - 0.06, bridge.z0, y1 - 0.06, bridge.z1)
        -- Iron straps hold the beam to the boards.
        for strap = bridge.z0 + 0.4, bridge.z1 - 0.2, 0.8 do
            slope(builder, STONE, DARK, light, x - 0.02, x + BEAM + 0.02, bridge:height(strap) + 0.108, strap, bridge:height(strap + 0.12) + 0.108, strap + 0.12)
        end
    end
end

local function chain(builder, bridge, x)
    local top = { bridge.north.level + CHAIN.high, bridge.z0 - 0.92 }
    local foot = { bridge:height(bridge.z1 - CHAIN.foot) + 0.12, bridge.z1 - CHAIN.foot }
    local length = math.sqrt((top[1] - foot[1]) ^ 2 + (top[2] - foot[2]) ^ 2)
    local links = math.floor(length / CHAIN.link)
    local light = builder:light(x, foot[1] + 1, foot[2])
    for link = 0, links - 1 do
        local function at(part)
            local along = (link + part) / links
            -- It hangs a little.
            local sag = 0.35 * math.sin(along * math.pi)
            return top[1] + (foot[1] - top[1]) * along - sag, top[2] + (foot[2] - top[2]) * along
        end
        local y0, z0 = at(0)
        local y1, z1 = at(1.05)
        local wide = link % 2 == 0 and CHAIN.wide or CHAIN.wide * 0.5
        slope(builder, STONE, BLACK, light, x - wide - 0.02, x + wide + 0.02, y0, z0, y1, z1)
        slope(builder, STONE, link % 2 == 0 and WHITE or LIGHT, light, x - wide, x + wide, y0 + 0.01, z0 + 0.02, y1 + 0.02, z1 - 0.01)
    end
    -- The iron plate in the wall and the ring on the deck.
    plate(builder, STONE, BLACK, light, x - 0.15, top[1] - 0.16, x + 0.15, top[1] + 0.16, top[2] + 0.02)
    plate(builder, STONE, LIGHT, light, x - 0.1, top[1] - 0.1, x + 0.1, top[1] + 0.1, top[2] + 0.03)
end

-- What the far end rests on: a landing of dressed stone rising out of the water, and a post at either side.
local function landing(builder, bridge)
    local ground, z = bridge.south.level, bridge.z1
    for _, x in ipairs({ bridge.x0 - 0.2, bridge.x1 + 1.2 }) do
        local light = builder:light(x, ground + 0.6, z + 0.35)
        plate(builder, STONE, BLACK, light, x - 0.21, ground, x + 0.21, ground + 0.76, z + 0.2)
        plate(builder, STONE, LIGHT, light, x - 0.18, ground + 0.03, x + 0.18, ground + 0.72, z + 0.21)
        plate(builder, STONE, DARK, light, x - 0.18, ground + 0.34, x + 0.18, ground + 0.4, z + 0.22)
        plate(builder, STONE, WHITE, light, x - 0.23, ground + 0.72, x + 0.23, ground + 0.86, z + 0.24)
        slope(builder, STONE, WHITE, light, x - 0.23, x + 0.23, ground + 0.86, z - 0.18, ground + 0.86, z + 0.24)
    end
    local light = builder:light(bridge.x0 + 1, ground + 0.1, z + 0.1)
    slope(builder, STONE, BLACK, light, bridge.x0, bridge.x1 + 1, ground + 0.012, z - 0.02, ground + 0.012, z + 0.36)
    for stone = 0, (bridge.x1 + 1 - bridge.x0) * 2 - 1 do
        local x = bridge.x0 + stone / 2
        slope(builder, STONE, stone % 2 == 0 and WHITE or LIGHT, light, x + 0.02, x + 0.48, ground + 0.02, z, ground + 0.02, z + 0.33)
    end
end

function StageMoat.drawbridge(builder, bridge)
    landing(builder, bridge)
    boards(builder, bridge)
    -- The end of the deck, seen from the bank.
    local light = builder:light(bridge.x0 + 1, bridge.south.level + 0.2, bridge.z1 + 0.1)
    plate(builder, PICTURES.wall, 2, light, bridge.x0, bridge:height(bridge.z1) - THICK, bridge.x1 + 1, bridge:height(bridge.z1), bridge.z1 + 0.01)
    chain(builder, bridge, bridge.x0 + BEAM / 2)
    chain(builder, bridge, bridge.x1 + 1 - BEAM / 2)
end

-- Coping stones along a quay's southern edge, from x0 to x1.
function StageMoat.coping(builder, coping)
    local y, front = coping.y, coping.z + 1.04
    for stone = 0, math.floor((coping.x1 + 1 - coping.x) / COPING.long + 0.5) - 1 do
        local x0 = coping.x + stone * COPING.long
        local x1, high = x0 + COPING.long - 0.03, COPING.high + 0.03 * chance(x0, coping.z, 193)
        local light = scaled(builder:light((x0 + x1) / 2, y + 0.3, front + 0.1), 0.94 + 0.12 * chance(x0, coping.z, 194))
        plate(builder, STONE, BLACK, light, x0 - 0.03, y - 0.14, x1 + 0.03, y + high, front)
        plate(builder, STONE, LIGHT, light, x0, y - 0.1, x1, y + high, front + 0.01)
        slope(builder, STONE, WHITE, light, x0, x1, y + high, front - COPING.deep, y + high, front + 0.01)
        slope(builder, STONE, DARK, light, x0, x1, y + 0.012, front - COPING.deep - 0.07, y + 0.012, front - COPING.deep)
    end
end

return StageMoat
