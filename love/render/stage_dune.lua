-- A dune: a long heap of blown sand, gentle toward the wind in the west and steep behind its crest, with the wind's
-- ripples across it. Nobody walks on it.
local StageModels = require("love.render.stage_models")

local StageDune = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local SAND = 0x05
local COLUMNS, ROWS = 14, 10
-- Where the crest lies between the dune's west end (-1) and its east (1), and how far it bends south at its horns.
local CREST, BEND = 0.32, 0.35

-- The heap's height at a place inside it, both from -1 to 1.
local function heap(across, down)
    local rim = 1 - down * down
    if rim <= 0 then return 0 end
    local width = math.sqrt(rim)
    local crest = CREST - BEND * down * down
    local side = across < crest and (across + width) / (crest + width) or (width - across) / (width - crest)
    side = math.max(0, math.min(1, side))
    return rim * (across < crest and side * side * (3 - 2 * side) or side)
end

function StageDune.dune(builder, dune)
    local function at(column, row)
        local across, down = column / COLUMNS * 2 - 1, row / ROWS * 2 - 1
        across = across * math.sqrt(math.max(0, 1 - down * down)) * 0.999
        local x, z = dune.x + across * dune.width, dune.z + down * dune.length
        return { x, dune.y + 0.01 + dune.high * heap(across, down), z, x % 1, z % 1, across = across }
    end
    for row = 0, ROWS - 1 do
        for column = 0, COLUMNS - 1 do
            local a, b, c, d = at(column, row + 1), at(column + 1, row + 1), at(column + 1, row), at(column, row)
            local light = builder:light((a[1] + b[1]) / 2, dune.y + dune.high, (a[3] + d[3]) / 2)
            -- The lee side lies in its own shade.
            if (a.across + b.across) / 2 > CREST - BEND * ((row + 0.5) / ROWS * 2 - 1) ^ 2 then light = scaled(light, 0.78) end
            local u, v = math.floor(a[1]), math.floor(d[3])
            local corners = {}
            for index, point in ipairs({ a, b, c, d }) do
                corners[index] = { point[1], point[2], point[3], math.max(0, math.min(1, point[1] - u)), math.max(0, math.min(1, point[3] - v)) }
            end
            polygon(builder, SAND, light, corners)
        end
    end
    for ripple = 0, math.floor(dune.width * dune.length * 5) do
        local across, down = chance(dune.x + ripple, dune.z, 211) * 1.5 - 0.95, chance(dune.x, dune.z + ripple, 212) * 1.6 - 0.8
        if math.abs(across) < 0.9 * math.sqrt(1 - down * down) and across < CREST - 0.08 then
            local x, z = dune.x + across * dune.width, dune.z + down * dune.length
            local long = 0.16 + 0.2 * chance(ripple, dune.x, 213)
            local function lay(ox, oz) return { x + ox, dune.y + 0.03 + dune.high * heap((x + ox - dune.x) / dune.width, (z + oz - dune.z) / dune.length), z + oz } end
            painted(builder, SAND, ripple % 3 == 0 and 2 or 1, builder:light(x, dune.y + dune.high, z), { lay(0, 0.05), lay(long, 0.03), lay(long, 0), lay(0, 0.02) })
        end
    end
end

return StageDune
