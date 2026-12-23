-- What draws each kind of `stage.works` (love/world/stage_records_works.lua).
local StageWorks = {}

for _, name in ipairs({ "stage_rampart", "stage_dune", "stage_ship", "stage_rigging", "stage_cloud", "stage_cottage", "stage_peak", "stage_ruin", "stage_plunge" }) do
    for kind, model in pairs(require("love.render." .. name)) do StageWorks[kind] = model end
end

-- What hangs on a climb is drawn with the plants, for a story may take it down.
for _, look in ipairs({ "ladder", "chain", "plunge" }) do
    local model = StageWorks[look]
    StageWorks[look] = function(builder, hung, vertices)
        local solid = builder.solid
        builder.solid = vertices
        model(builder, hung.climb)
        builder.solid = solid
    end
end
-- Those with a roof: `top(house)` and `roof_height(behind, house)`.
StageWorks.ROOFED = { townhouse = require("love.render.stage_town"), deckhouse = require("love.render.stage_rigging"),
    cottage = require("love.render.stage_cottage") }

return StageWorks
