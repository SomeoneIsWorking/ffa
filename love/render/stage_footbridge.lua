-- A log bridge from the west bank of a stream to its east bank, as FFA draws it: short round logs side by side on two
-- beams, a stake at each corner. A jetty ends over the water.
local StageModels = require("love.render.stage_models")

local StageFootbridge = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

local LOGS = 4
-- Round a log from west to east: part of its width, how far it stands up, the picture's column.
local LOG = { { 0.02, 0, 0.4 }, { 0.2, 0.7, 1.2 }, { 0.5, 1, 2 }, { 0.8, 0.7, 2.8 }, { 0.98, 0, 3.6 } }
local BULGE, OVER = 0.07, 0.14

local function stake(builder, x, z, foot, top)
    local light = builder:light(x, top, z + 0.15)
    StageModels.turned(builder, PICTURES.post, light, x, z, foot, { { 0.09, 0, 14 / 16 }, { 0.09, top - foot, 4 / 16 } }, 5 / 16, 11 / 16, 4, 0, nil,
        { 0.5, 2 / 16, 0.1, 0.05 })
end

function StageFootbridge.footbridge(builder, bridge)
    if bridge.unseen then return end
    local west, east = bridge.x0 - (bridge.jetty == "west" and 0 or OVER), bridge.x1 + 1 + (bridge.jetty == "east" and 0 or OVER)
    local ground, north, south = bridge.area.level, bridge.z + 0.08, bridge.z + 0.92
    local deck = ground + bridge.deck - BULGE
    local logs = math.floor((east - west) * LOGS + 0.5)
    local wide = (east - west) / logs
    for log = 0, logs - 1 do
        local x = west + log * wide
        local z0, z1 = north - 0.05 * chance(log, bridge.x0, 71), south + 0.07 * chance(log, bridge.x0, 72)
        local light = scaled(builder:light(x + wide / 2, deck + 0.2, bridge.z + 0.5), 0.92 + 0.16 * chance(log, bridge.z, 73))
        local column = (log % 4) * 4
        for flat = 1, #LOG - 1 do
            local a, b = LOG[flat], LOG[flat + 1]
            local ax, bx, ay, by = x + a[1] * wide, x + b[1] * wide, deck + a[2] * BULGE, deck + b[2] * BULGE
            polygon(builder, PICTURES.footbridge, light, { { ax, ay, z1, (column + a[3]) / 16, 11 / 16 }, { bx, by, z1, (column + b[3]) / 16, 11 / 16 },
                { bx, by, z0, (column + b[3]) / 16, 2 / 16 }, { ax, ay, z0, (column + a[3]) / 16, 2 / 16 } })
        end
        -- The sawn end and its shadow side.
        painted(builder, PICTURES.footbridge, 1, light, { { x + 0.02, deck - 0.1, z1 }, { x + wide - 0.02, deck - 0.1, z1 }, { x + wide * 0.8, deck + BULGE * 0.7, z1 },
            { x + wide * 0.2, deck + BULGE * 0.7, z1 } })
        painted(builder, PICTURES.footbridge, 3, light, { { x + 0.02, deck - 0.2, z1 - 0.02 }, { x + wide - 0.02, deck - 0.2, z1 - 0.02 },
            { x + wide - 0.02, deck - 0.1, z1 }, { x + 0.02, deck - 0.1, z1 } })
    end
    for _, z in ipairs({ north, south }) do
        stake(builder, west + 0.08, z, ground - (bridge.jetty == "west" and 0.5 or 0.1), ground + 0.62)
        stake(builder, east - 0.08, z, ground - (bridge.jetty == "east" and 0.5 or 0.1), ground + 0.62)
    end
end

return StageFootbridge
