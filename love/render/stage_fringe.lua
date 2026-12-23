-- Where turf meets bare sand or a trodden lane on one level, it creeps over the edge in tufts and rounds the
-- corners, so no border of two grounds is a straight line of cells.
local StageModels = require("love.render.stage_models")

local StageFringe = {}

local polygon, chance = StageModels.polygon, StageModels.chance
-- The pictures that are turf, and those it creeps over.
local TURF = { [0x00] = true, [0x24] = true }
local BARE = { [0x05] = true, [0x49] = true }
-- How far the turf lies over the bare ground, tufts to a cell's side, how far they reach, and a corner's rounding.
local LIFT, TUFTS, SHORT, LONG, ROUND = 1 / 160, 6, 0.05, 0.2, 0.42
local SIDES = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }

-- `lit(x, z)` is the ground's light. Points are along the side and into the bare cell.
function StageFringe.edge(builder, x, z, cell)
    local area, stage = cell.area, builder.stage
    if cell.corner or not BARE[area.top] or stage.indoors then return end
    local beside = {}
    for index, side in ipairs(SIDES) do
        local other = stage.cells[(z + side[2]) * 65536 + x + side[1]]
        local turf = other and not other.corner and other.area.level == area.level and TURF[other.area.top] and other.area
        beside[index] = turf or false
    end
    local y = area.level + LIFT
    local function corner(at_x, at_z) return { at_x, y, at_z, math.max(0.01, math.min(0.99, at_x - x)), math.max(0.01, math.min(0.99, at_z - z)) } end
    for index, side in ipairs(SIDES) do
        local turf = beside[index]
        if turf then
            -- The side's start, the way along it and the way in.
            local in_x, in_z = -side[1], -side[2]
            local along_x, along_z = math.abs(side[2]), math.abs(side[1])
            local from_x, from_z = x + (side[1] > 0 and 1 or 0), z + (side[2] > 0 and 1 or 0)
            local light = builder:light(from_x + along_x / 2 + in_x * 0.1, area.level, from_z + along_z / 2 + in_z * 0.1)
            local function reach(step)
                return SHORT + (LONG - SHORT) * chance((from_x + along_x * step / TUFTS) * 3.1, (from_z + along_z * step / TUFTS) * 3.1, 51 + index % 2)
            end
            local function point(part, deep) return corner(from_x + along_x * part + in_x * deep, from_z + along_z * part + in_z * deep) end
            for step = 0, TUFTS - 1 do
                local a, b, middle = step / TUFTS, (step + 1) / TUFTS, (step + 0.5) / TUFTS
                polygon(builder, turf.top, light, { point(a, 0), point(b, 0), point(b, SHORT), point(middle, reach(step) + 0.03), point(a, SHORT) })
            end
        end
        -- Turf on this side and the next fills the corner between them.
        local next_index = index % 4 + 1
        if turf and beside[next_index] then
            local other = SIDES[next_index]
            local at_x, at_z = x + 0.5 + (side[1] + other[1]) / 2, z + 0.5 + (side[2] + other[2]) / 2
            local points = { corner(at_x, at_z) }
            for step = 0, 5 do
                -- A curve that leaves both sides along them.
                local part = step / 5
                local near, far = ROUND * (1 - part) ^ 2, ROUND * part ^ 2
                points[#points + 1] = corner(at_x - side[1] * near - other[1] * far, at_z - side[2] * near - other[2] * far)
            end
            local light = builder:light(at_x - (side[1] + other[1]) * 0.15, area.level, at_z - (side[2] + other[2]) * 0.15)
            for step = 2, #points - 1 do polygon(builder, turf.top, light, { points[1], points[step], points[step + 1] }) end
        end
    end
end

return StageFringe
