-- The works of a stage (love/world/stage_works.lua) and who models them; the hooks love/render/stage_geometry.lua calls.
local StageAlps = require("love.render.stage_alps")
local StageBastion = require("love.render.stage_bastion")
local StageTemple = require("love.render.stage_temple")

local StageWorks = { MODELS = {}, GROWTHS = {}, SEALS = {} }

local HEIGHTS, CHANGED = {}, {}
for _, owner in ipairs({ StageTemple, StageBastion, StageAlps }) do
    for name, into in pairs({ MODELS = StageWorks.MODELS, GROWTHS = StageWorks.GROWTHS, SEALS = StageWorks.SEALS, HEIGHTS = HEIGHTS, CHANGED = CHANGED }) do
        for key, model in pairs(owner[name] or {}) do into[key] = model end
    end
end

-- The works that cast a shadow, by the cells they stand on.
function StageWorks.masses(stage)
    local masses = {}
    for _, work in ipairs(stage.works) do
        if HEIGHTS[work.kind] then
            local deep = (work.kind == "rail" or work.kind == "entablature") and 1 or work.depth or work.x1 - work.x + 1
            for z = math.floor(work.z) - deep + 1, work.z do
                for x = work.x, work.x1 do masses[z * 65536 + x] = work end
            end
        end
    end
    return masses
end

-- The absolute height of a work at a world point, nil beside it.
function StageWorks.height(work, x, z)
    local high = work and HEIGHTS[work.kind](work, x, z)
    return high and work.y + high
end

-- What stands up where a story puts picture `tile` on walked ground, on the maps drawn with the overworld's pictures.
function StageWorks.changed(builder, tile)
    return builder.own == 0 and not builder.stage.indoors and builder.stage.map ~= 0 and CHANGED[tile] or nil
end

function StageWorks.sealed(stage, x, z)
    local plant = stage.plant_cells[z * 65536 + x]
    return plant ~= nil and plant.tile ~= nil
end

return StageWorks
