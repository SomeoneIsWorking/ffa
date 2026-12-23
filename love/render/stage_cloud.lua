-- Clouds seen from above: a heap of round billows, white on their crowns, blue-grey where they turn under, as FFA draws
-- them (record `cloud`). They lie in the air over whatever is below.
local StageModels = require("love.render.stage_models")

local StageCloud = {}

local chance = StageModels.chance
-- A picture map $00 never shows, whose atlas slot carries the clouds' white and blue.
local PUFF = 0x0F
local SIDES, RINGS = 14, { { 1, 0 }, { 0.97, 0.3 }, { 0.82, 0.6 }, { 0.55, 0.85 }, { 0.2, 1 } }

-- A flat patch of one of the cloud's own shades: it lights itself, or it would look cut from stone.
local function patch(builder, number, points)
    local u, v = StageModels.ink(builder, PUFF, number)
    for index = 2, #points - 1 do
        for _, point in ipairs({ points[1], points[index], points[index + 1] }) do builder:vertex(PUFF, point[1], point[2], point[3], u, v, { 1, 1, 1 }) end
    end
end

local function billow(builder, x, y, z, radius, seed)
    local high = radius * 0.72
    for ring = 1, #RINGS - 1 do
        local low, up = RINGS[ring], RINGS[ring + 1]
        for step = 0, SIDES - 1 do
            local a, b = step * 2 * math.pi / SIDES, (step + 1) * 2 * math.pi / SIDES
            local function at(angle, around, level)
                local lump = 1 + 0.05 * math.sin(angle * 5 + seed)
                return { x + math.cos(angle) * radius * around * lump, y + high * level, z + math.sin(angle) * radius * around * lump * 0.92 }
            end
            -- The sun stands in the west; what turns down and east is the cloud's own shade.
            local toward = -0.75 * math.cos((a + b) / 2) + 0.15 * math.sin((a + b) / 2) + 1.5 * (low[2] + up[2]) / 2
            local number = toward > 0.42 and 0 or toward > -0.12 and 1 or 2
            patch(builder, number, { at(a, low[1], low[2]), at(b, low[1], low[2]), at(b, up[1], up[2]), at(a, up[1], up[2]) })
        end
    end
    local crown = {}
    for step = 0, SIDES - 1 do
        local angle = step * 2 * math.pi / SIDES
        crown[#crown + 1] = { x + math.cos(angle) * radius * 0.23, y + high, z + math.sin(angle) * radius * 0.21 }
    end
    patch(builder, 0, crown)
end

function StageCloud.cloud(builder, cloud)
    local size, seed = cloud.size, cloud.x * 1.7 + cloud.z
    -- A long flat heap: great billows in the middle, small ones at both ends and along the front.
    for _, puff in ipairs({ { 0, 0, 0.62 }, { -0.62, 0.1, 0.46 }, { 0.66, 0.06, 0.5 }, { -1.1, 0.2, 0.3 }, { 1.16, 0.18, 0.32 }, { -0.3, 0.42, 0.4 },
        { 0.36, 0.44, 0.44 }, { 0.86, 0.42, 0.28 }, { -0.8, 0.44, 0.26 } }) do
        local stray = 0.16 * (chance(seed, puff[1] * 10, 241) - 0.5)
        billow(builder, cloud.x + (puff[1] + stray) * size, cloud.y, cloud.z + puff[2] * size * 0.8, puff[3] * size * (0.9 + 0.2 * chance(seed, puff[1] * 7, 242)), seed + puff[1])
    end
end

return StageCloud
