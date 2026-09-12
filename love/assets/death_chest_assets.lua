local Npc = require("love.assets.npc")
local Conversion = require("love.game.death_chest_conversion")

local Assets = {}

function Assets.decode(rom)
    if type(rom) ~= "string" then return nil, "death-chest assets require the validated FFA ROM" end
    local actors = {}
    for actor_id = Conversion.FIRST_CHEST_ACTOR_ID, Conversion.EMPTY_CHEST_ACTOR_ID do
        local definition, definition_error = Npc.decode_actor_definition(rom, actor_id)
        if not definition then return nil, definition_error end
        local stats, stats_error = Npc.decode_stats(rom, definition.stat_table_index)
        if not stats then return nil, stats_error end
        local pose, pose_error = Npc.decode_pose(definition, 3, 0)
        if not pose then return nil, pose_error end
        actors[actor_id] = { definition = definition, stats = stats, pose = pose }
    end
    return { actors = actors }
end

return Assets
