local Npc = require("love.assets.npc")
local Spawn = require("love.assets.npc_spawn")

local Assets = {}

function Assets.decode(rom, spawn_table)
    local valid = Spawn.validate(spawn_table)
    if not valid.ok then return nil, valid.error end
    local definitions, stats = {}, {}
    local actor_count = 0
    for _, row in ipairs(spawn_table.rows) do
        for _, column in ipairs(row) do
            for _, actor_id in ipairs(column.choices) do
                if not definitions[actor_id] then
                    local definition, definition_error = Npc.decode_actor_definition(rom, actor_id)
                    if not definition then return nil, definition_error end
                    local actor_stats, stats_error = Npc.decode_stats(rom, definition.stat_table_index)
                    if not actor_stats then return nil, stats_error end
                    definitions[actor_id], stats[actor_id] = definition, actor_stats
                    actor_count = actor_count + 1
                end
            end
        end
    end
    return { definitions = definitions, stats = stats, actor_count = actor_count }
end

-- Ice's snowman (NPC type 0, spawnSnowman 00:2D03) and the nine companions $9C gives (types 1-9), which no
-- spawn table names.
Assets.FOLLOWER_COUNT = 9
function Assets.add_followers(rom, assets)
    for actor_id = 0, Assets.FOLLOWER_COUNT do
        if not assets.definitions[actor_id] then
            local definition, definition_error = Npc.decode_actor_definition(rom, actor_id)
            if not definition then return nil, definition_error end
            local stats, stats_error = Npc.decode_stats(rom, definition.stat_table_index)
            if not stats then return nil, stats_error end
            assets.definitions[actor_id], assets.stats[actor_id] = definition, stats
        end
    end
    return assets
end

return Assets
