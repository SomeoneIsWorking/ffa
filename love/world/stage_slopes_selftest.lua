-- Half steps are slopes (love/world/stage_slopes.lua): wherever the hero walks over a small difference in height, the ground under
-- the feet goes on without a jump, over the edges of the round overworld too, and level ground stays level.
local RoundWorld = require("love.world.round_world")
local Stage = require("love.world.stage")
local StageSlopes = require("love.world.stage_slopes")

local Selftest = {}
local EDGE = 1e-6

function Selftest.run(filesystem)
    local sloped, joins = 0, 0
    for map = 0, 15 do
        for _, stage in ipairs(Stage.from_filesystem(filesystem, "data/diorama/stages", map)) do
            local function cell_of(at) return at.z and not (at.climb or at.bridge or at.trail or at.drawbridge or at.creeper or at.perch or at.height) end
            for at, walked in pairs(stage.walk) do
                local z = walked.z
                local x = z and cell_of(walked) and at - Stage.key(0, z - walked.area.row)
                local cell = x and stage.cells[Stage.key(x, z)]
                if cell and cell.area == walked.area and not cell.corner then
                    if cell.rises then sloped = sloped + 1 end
                    for _, way in ipairs({ { 1, 0 }, { 0, 1 } }) do
                        local other = stage:cell_beyond(x + way[1], z + way[2])
                        if other and not other.corner and StageSlopes.joined(cell.area, other.area) and other.area.level ~= cell.area.level then
                            joins = joins + 1
                            for _, along in ipairs({ 0, 0.5, 1 }) do
                                local own = cell.area.level + StageSlopes.rise(cell, cell.area, way[1] == 1 and 1 or along, way[2] == 1 and 1 or along)
                                local next_one = other.area.level + StageSlopes.rise(other, other.area, way[1] == 1 and 0 or along, way[2] == 1 and 0 or along)
                                assert(math.abs(own - next_one) < EDGE, string.format("%s: a step is left at %d,%d", stage.name, x, z))
                            end
                        end
                    end
                end
            end
        end
    end
    assert(sloped > 0 and joins > 0, "no slope is found")
    local x, z = RoundWorld.beyond(160, 11)
    assert(x == 0 and z == 10, "the island goes on to the shore")
    print(string.format("slopes: %d cells lie on one, and none of their %d joins is a step", sloped, joins))
    return true
end

return Selftest
