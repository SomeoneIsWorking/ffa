-- The models of the high places by the names of their records (love/world/stage_records_heights.lua): masonry
-- (stage_rampart.lua), the sky (stage_sky.lua), mountain rock (stage_crag.lua) and the giant trees (stage_giants.lua).
local StageCrag = require("love.render.stage_crag")
local StageGiants = require("love.render.stage_giants")
local StageRampart = require("love.render.stage_rampart")
local StageSky = require("love.render.stage_sky")

return { parapet = StageRampart.parapet, portal = StageRampart.portal, stairwell = StageRampart.stairwell, torch = StageRampart.torch,
    banner = StageRampart.banner, plug = StageRampart.plug, outfall = StageRampart.outfall, planks = StageRampart.planks, gloom = StageRampart.gloom,
    cloud = StageSky.cloud, giant = StageGiants.giant, fallen = StageGiants.fallen,
    GROWTHS = { sky = StageSky.sky, crags = StageCrag.GROWTHS.crags, rubble = StageCrag.GROWTHS.rubble } }
