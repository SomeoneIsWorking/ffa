-- The models of the high places by the names of their records (love/world/stage_records_heights.lua): masonry
-- (stage_parapet.lua), the sky (stage_sky.lua), mountain rock (stage_crag.lua) and the giant trees (stage_giants.lua).
local StageCrag = require("love.render.stage_crag")
local StageGiants = require("love.render.stage_giants")
local StageParapet = require("love.render.stage_parapet")
local StageSky = require("love.render.stage_sky")

return { parapet = StageParapet.parapet, portal = StageParapet.portal, stairwell = StageParapet.stairwell, torch = StageParapet.torch,
    banner = StageParapet.banner, plug = StageParapet.plug, perch = StageCrag.perch, outfall = StageParapet.outfall, planks = StageParapet.planks, gloom = StageParapet.gloom,
    giant = StageGiants.giant, fallen = StageGiants.fallen,
    GROWTHS = { sky = StageSky.sky, crags = StageCrag.GROWTHS.crags, snowcrags = StageCrag.GROWTHS.snowcrags, rubble = StageCrag.GROWTHS.rubble } }
