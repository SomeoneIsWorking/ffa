-- Pinnacles: a mountain's teeth, ribbed and leaning a little, lit from the west (record `peak`), and the same with
-- snow lying on their shoulders (`snowpeak`).
local StageModels = require("love.render.stage_models")

local StagePeak = {}

local polygon, painted, scaled, chance = StageModels.polygon, StageModels.painted, StageModels.scaled, StageModels.chance
local ROCK, FOOT, SNOW = 0x11, 0x21, 0x35
local WHITE, LIGHT = 0, 1
local SIDES = 10
-- Rings from the foot up: { part of the radius, part of the height }.
local RINGS = { { 1.06, 0 }, { 0.9, 0.16 }, { 0.7, 0.4 }, { 0.46, 0.64 }, { 0.24, 0.85 }, { 0.05, 1 } }
local SNOWLINE = 3

local function pinnacle(builder, peak, snowed)
    local seed = math.floor(peak.x * 13 + peak.z * 7)
    local lean = (chance(seed, 1, 261) - 0.5) * 0.5 * peak.width
    local function at(ring, side)
        local angle = side * 2 * math.pi / SIDES + 0.3 * chance(seed, 2, 262)
        local spot, turn = RINGS[ring], side % SIDES
        -- Ribs stand out all the way up, every other side, and each ring strays by itself.
        local rib = (turn % 2 == 0 and 1.12 or 0.8) + 0.16 * (chance(seed + turn, ring, 263) - 0.5)
        local reach, high = peak.width * spot[1] * rib, peak.high * spot[2]
        if ring > 1 and ring < #RINGS then high = high + peak.high * 0.09 * (chance(seed + turn, ring, 264) - 0.5) end
        return { peak.x + lean * spot[2] + math.cos(angle) * reach, peak.y + high, peak.z + math.sin(angle) * reach * 0.8 }
    end
    for side = 0, SIDES - 1 do
        local toward = math.cos((side + 0.5) * 2 * math.pi / SIDES)
        for ring = 1, #RINGS - 1 do
            local a, b, c, d = at(ring, side), at(ring, side + 1), at(ring + 1, side + 1), at(ring + 1, side)
            local x, y, z = (a[1] + c[1]) / 2, (a[2] + c[2]) / 2, (a[3] + c[3]) / 2
            local light = scaled(builder:light(x, y + 0.25, z + 0.15), 0.88 - 0.3 * toward)
            local v1 = (ring % 2) * 0.5 + 0.5
            local u = (side % 3) * 0.3
            a[4], a[5], b[4], b[5], c[4], c[5], d[4], d[5] = u, v1, u + 0.38, v1, u + 0.34, v1 - 0.5, u + 0.04, v1 - 0.5
            polygon(builder, ring == 1 and FOOT or ROCK, light, { a, b, c, d })
            if snowed and ring >= SNOWLINE - (side % 2) then
                -- Snow holds to the shoulder between two ribs, thick at its lower hem.
                local hem = 0.25 + 0.5 * chance(seed + side, ring, 265)
                local function lifted(from, to, part)
                    return { from[1] + (to[1] - from[1]) * part, from[2] + (to[2] - from[2]) * part + 0.03, from[3] + (to[3] - from[3]) * part + 0.05 }
                end
                local low = ring == SNOWLINE - (side % 2) and hem or 0
                local lit = scaled(builder:light(x, y + 0.4, z + 0.25), 1.02)
                painted(builder, SNOW, toward > 0.35 and LIGHT or WHITE, lit, { lifted(a, d, low), lifted(b, c, low * 0.6), lifted(c, c, 0), lifted(d, d, 0) })
            end
        end
    end
end

function StagePeak.peak(builder, peak) pinnacle(builder, peak, false) end
function StagePeak.snowpeak(builder, peak) pinnacle(builder, peak, true) end

return StagePeak
