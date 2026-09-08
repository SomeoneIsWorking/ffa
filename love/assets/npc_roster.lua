local Actors = require("love.world.actors")
local Npc = require("love.assets.npc")

local NpcRoster = {}

local function failure(message)
    return nil, message
end

function NpcRoster.from_filesystem(fs, path, rom)
    local document, document_error = Actors.from_filesystem(fs, path)
    if not document then
        return failure(document_error)
    end
    if type(rom) ~= "string" then
        return failure("NPC roster requires the validated FFA ROM")
    end
    local behavior_table, behavior_error = Npc.decode_behavior_table(rom)
    if not behavior_table then
        return failure(behavior_error)
    end
    local definitions = {}
    local entries = {}
    for _, source_entry in ipairs(document.entries) do
        local definition = definitions[source_entry.actor_id]
        if not definition then
            local definition_error
            definition, definition_error = Npc.decode_actor_definition(rom, source_entry.actor_id)
            if not definition then
                return failure(definition_error)
            end
            definitions[source_entry.actor_id] = definition
        end
        local stats, stats_error = Npc.decode_stats(rom, definition.stat_table_index)
        if not stats then
            return failure(stats_error)
        end
        local pose, pose_error = Npc.decode_pose(definition, source_entry.direction_index, 0)
        if not pose then
            return failure(pose_error)
        end
        local entry = {}
        for key, value in pairs(source_entry) do
            entry[key] = value
        end
        entry.definition = definition
        entry.pose = pose
        entry.stats = stats
        entry.active = true
        entry.current_hp = stats.base_hp
        entry.pending_damage = 0
        entry.behavior_delay = 1
        entry.movement_speed = stats.speed
        entry.default_movement_speed = stats.speed
        entry.damage_timer = 0
        entry.saved_speed = 0
        entry.pending_pose_selector = 0xFF
        entry.pose_animation = 0
        entry.pose_direction = source_entry.direction_index
        entry.action_counter = 0
        entry.status_flags = 0
        entry.current_behavior = 0
        entry.action_phase = 0
        entry.object_speed = 2
        entry.collision_flags = definition.collision_byte
        entry.default_collision_flags = definition.collision_byte
        entry.direction = 2 ^ source_entry.direction_index
        entries[#entries + 1] = entry
    end
    return {
        source_path = document.source_path,
        entries = entries,
        definitions = definitions,
        behavior_table = behavior_table.rows,
    }
end

return NpcRoster
