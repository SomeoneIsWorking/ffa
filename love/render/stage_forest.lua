-- The floor of a fir wood: bracken, fallen needles and here and there a toadstool, so that the ground under the trees
-- parts from the mown green of the paths between them. An area's `growth=bracken` calls for it.
local StageModels = require("love.render.stage_models")

local StageForest = {}

local PICTURES = StageModels.PICTURES
local painted, chance = StageModels.painted, StageModels.chance
local SWAY = 0.2

-- A fern: fronds arching out from one root, broad at the middle.
local function fern(builder, light, x, y, z, size, salt)
    local fronds, turn = 6, chance(x, z, salt) * math.pi
    for frond = 0, fronds - 1 do
        local angle = turn + frond * 2 * math.pi / fronds
        local out_x, out_z = math.cos(angle), math.sin(angle)
        local reach, high = 0.3 * size, 0.3 * size * (0.8 + 0.4 * chance(x + frond, z, salt + 1))
        local function at(along, up, across, sway)
            return { x + out_x * along * reach - out_z * across, y + up * high, z + (out_z * along * reach + out_x * across) * 0.9, sway }
        end
        painted(builder, PICTURES.tree, out_x < 0.2 and 1 or 2, light, { at(0, 0, 0, 0), at(0.45, 0.85, -0.055 * size, SWAY * 0.4), at(1, 0.7, 0, SWAY),
            at(0.45, 0.85, 0.055 * size, SWAY * 0.4) })
    end
end

local function toadstool(builder, light, x, y, z)
    painted(builder, PICTURES.grass, 0, light, { { x - 0.02, y, z }, { x + 0.02, y, z }, { x + 0.02, y + 0.1, z }, { x - 0.02, y + 0.1, z } })
    painted(builder, PICTURES.roof, 1, light, { { x - 0.08, y + 0.09, z + 0.01 }, { x + 0.08, y + 0.09, z + 0.01 }, { x + 0.04, y + 0.16, z - 0.01 },
        { x - 0.04, y + 0.16, z - 0.01 } })
end

local function bracken(builder, x, z, level)
    local shade = builder:light(x + 0.5, level + 0.1, z + 0.6)
    -- Needles have covered the grass in patches.
    for patch = 0, 2 do
        local at_x, at_z = x + 0.2 + 0.6 * chance(x, z, 201 + patch), z + 0.2 + 0.6 * chance(x, z, 205 + patch)
        local points = {}
        for step = 0, 6 do
            local angle = step * 2 * math.pi / 7
            local reach = 0.2 + 0.12 * chance(x + step, z + patch, 209)
            points[#points + 1] = { math.max(x, math.min(x + 1, at_x + math.cos(angle) * reach)), level + 0.006 + patch / 2000,
                math.max(z, math.min(z + 1, at_z - math.sin(angle) * reach * 0.8)) }
        end
        painted(builder, PICTURES.tree, patch == 1 and 2 or 1, shade, points)
    end
    for clump = 0, 2 do
        if chance(x, z, 213 + clump) > 0.35 then
            local at_x, at_z = x + 0.12 + 0.76 * chance(x, z, 217 + clump), z + (clump + 0.2 + 0.6 * chance(x, z, 221 + clump)) / 3
            fern(builder, builder:light(at_x, level + 0.2, at_z), at_x, level, at_z, 0.8 + 0.5 * chance(x, z, 225 + clump), 229)
        end
    end
    if chance(x, z, 233) > 0.86 then
        for cap = 0, 1 do toadstool(builder, shade, x + 0.25 + 0.2 * cap, level, z + 0.86 + 0.06 * cap) end
    end
end

StageForest.GROWTHS = { bracken = bracken }

return StageForest
