-- Pinnacles: a mountain's teeth, ridged and leaning a little, lit from the west (record `peak`), and the same with
-- snow lying on their shoulders (`snowpeak`); and pillars left standing in a chasm (`stack`, `snowstack`).
local StageModels = require("love.render.stage_models")

local StagePeak = {}

local polygon, painted, scaled, chance = StageModels.polygon, StageModels.painted, StageModels.scaled, StageModels.chance
local ROCK, FOOT, SNOW = 0x42, 0x42, 0x35
local WHITE, LIGHT = 0, 1
local SIDES, RINGS = 18, 9
-- The flank is steep at the top and spreads at the foot: the part of the radius left at a part of the height.
local function peaked(up) return 0.04 + 0.96 * (1 - up) ^ 1.6 end

-- A stack keeps its girth to a blunt crown.
local function stack(up) return up < 0.94 and 1 - 0.42 * up or 0.3 * (1 - up) / 0.06 end

local function pinnacle(builder, peak, snowed, flank)
    local seed = math.floor(peak.x * 13 + peak.z * 7)
    local lean = (chance(seed, 1, 261) - 0.5) * 0.5 * peak.width
    -- Three or four ridges run down from the top and wander on their way.
    local ridges, turn = 3 + math.floor(2 * chance(seed, 3, 266)), 6.28 * chance(seed, 2, 262)
    local function at(ring, side)
        local up, angle, spoke = flank == stack and 1 - (1 - ring / RINGS) ^ 1.5 or ring / RINGS, side * 2 * math.pi / SIDES, side % SIDES
        local ridge = math.cos(angle * ridges + turn + 1.1 * math.sin(up * 5 + seed))
        local rough = 0.24 * (chance(seed + spoke * 3, ring, 263) - 0.5)
        local reach = peak.width * (flank(up) * (1 + 0.24 * ridge * (1 - up * 0.5) + rough))
        local high = peak.high * up
        if ring > 0 and ring < RINGS then high = high + peak.high * 0.07 * (chance(seed + spoke, ring, 264) - 0.5) end
        return { peak.x + lean * up * up + math.cos(angle) * reach, peak.y + high, peak.z + math.sin(angle) * reach * 0.85 }
    end
    for side = 0, SIDES - 1 do
        local toward = math.cos((side + 0.5) * 2 * math.pi / SIDES)
        -- Where the snow begins on this side: lower on a shoulder, higher in a gully.
        local line = 0.22 + 0.32 * chance(seed + side, 5, 265)
        for ring = 0, RINGS - 1 do
            local a, b, c, d = at(ring, side), at(ring, side + 1), at(ring + 1, side + 1), at(ring + 1, side)
            local x, y, z = (a[1] + c[1]) / 2, (a[2] + c[2]) / 2, (a[3] + c[3]) / 2
            -- The sun stands in the west: faces turned east lie in the peak's own shade, and each stone has a tone.
            local tone = 0.95 - 0.27 * toward + 0.12 * (chance(seed + side, ring, 267) - 0.5)
            local light = scaled(builder:light(x, y + 0.25, z + 0.15), tone)
            if snowed and (flank == stack and ring >= RINGS - 2 or flank ~= stack and (ring + 0.5) / RINGS > line) then
                painted(builder, SNOW, toward > 0.45 and LIGHT or WHITE, scaled(light, 1.08), { a, b, c, d })
            else
                -- The rock keeps its own size of stone, whatever the peak's.
                local across = math.min(0.98, math.sqrt((a[1] - b[1]) ^ 2 + (a[3] - b[3]) ^ 2))
                local tall = math.min(0.98, peak.high / RINGS * 1.15)
                local u, v = (side * 0.37) % (1 - across), (ring * 0.41) % (1 - tall)
                a[4], a[5], b[4], b[5], c[4], c[5], d[4], d[5] = u, v + tall, u + across, v + tall, u + across, v, u, v
                polygon(builder, ring == 0 and FOOT or ROCK, light, { a, b, c, d })
            end
        end
    end
end

function StagePeak.peak(builder, peak) pinnacle(builder, peak, false, peaked) end
function StagePeak.snowpeak(builder, peak) pinnacle(builder, peak, true, peaked) end
function StagePeak.snowstack(builder, peak) pinnacle(builder, peak, true, stack) end
function StagePeak.stack(builder, peak) pinnacle(builder, peak, false, stack) end

return StagePeak
