-- What draws each kind of `stage.works` (love/world/stage_records_works.lua).
local StageWorks = {}

for _, name in ipairs({ "stage_rampart", "stage_dune" }) do
    for kind, model in pairs(require("love.render." .. name)) do StageWorks[kind] = model end
end

return StageWorks
