local Actors = require("love.world.actors")
local Npc = require("love.assets.npc")
local SpawnState = require("love.game.npc_spawn_state")

local NpcRoster = {}

local function failure(message)
    return nil, message
end

local function validate_source_entry(source_entry)
    if type(source_entry) ~= "table" or type(source_entry.actor_id) ~= "number"
        or type(source_entry.position) ~= "table" or type(source_entry.direction_index) ~= "number" then
        return false
    end
    return true
end

local function bind_entry(source_entry, definition, stats, random)
    local pose, pose_error = Npc.decode_pose(definition, source_entry.direction_index, 0)
    if not pose then return failure(pose_error) end
    local spawned
    if random then
        spawned = SpawnState.create(source_entry.actor_id, definition, stats, random)
        if not spawned.ok then return failure(spawned.error) end
    end
    local entry = {}
    for key, value in pairs(source_entry) do entry[key] = value end
    entry.definition, entry.pose, entry.stats = definition, pose, stats
    entry.active, entry.current_hp, entry.pending_damage = true,
        spawned and spawned.current_hp or stats.base_hp, 0
    entry.behavior_delay, entry.movement_speed = spawned and spawned.behavior_delay or 1, stats.speed
    entry.default_movement_speed, entry.damage_timer, entry.saved_speed = stats.speed, 0, 0
    entry.pending_pose_selector, entry.pose_animation = 0xFF, 0
    entry.pose_direction, entry.action_counter, entry.status_flags = source_entry.direction_index, 0, 0
    entry.current_behavior, entry.action_phase, entry.object_speed = 0, 0, 2
    entry.collision_flags, entry.default_collision_flags = definition.collision_byte, definition.collision_byte
    entry.spawn_state = spawned
    entry.direction = source_entry.initial_direction or 2 ^ source_entry.direction_index
    return entry
end

function NpcRoster.entry_from_source(rom, source_entry, definitions, random)
    if not validate_source_entry(source_entry) then return failure("NPC source entry is incomplete") end
    definitions = definitions or {}
    local definition = definitions[source_entry.actor_id]
    if not definition then
        local definition_error
        definition, definition_error = Npc.decode_actor_definition(rom, source_entry.actor_id)
        if not definition then return failure(definition_error) end
        definitions[source_entry.actor_id] = definition
    end
    local stats, stats_error = Npc.decode_stats(rom, definition.stat_table_index)
    if not stats then return failure(stats_error) end
    return bind_entry(source_entry, definition, stats, random)
end

function NpcRoster.entry_from_assets(assets, source_entry, random)
    if not validate_source_entry(source_entry) then return failure("NPC source entry is incomplete") end
    local definition = assets and assets.definitions and assets.definitions[source_entry.actor_id]
    local stats = assets and assets.stats and assets.stats[source_entry.actor_id]
    if not definition or not stats then
        return failure(string.format("NPC $%02x has no decoded spawn asset", source_entry.actor_id))
    end
    return bind_entry(source_entry, definition, stats, random)
end

function NpcRoster.from_source_entries(rom, source_entries, behavior_table, random)
    if type(rom) ~= "string" or type(source_entries) ~= "table" then
        return failure("NPC source roster requires ROM bytes and source entries")
    end
    local definitions, entries = {}, {}
    for _, source_entry in ipairs(source_entries) do
        local entry, entry_error = NpcRoster.entry_from_source(rom, source_entry, definitions, random)
        if not entry then return failure(entry_error) end
        entries[#entries + 1] = entry
    end
    if #entries > 8 then return failure("NPC source roster exceeds the eight FFA runtime slots") end
    return { entries = entries, definitions = definitions, behavior_table = behavior_table }
end

function NpcRoster.from_filesystem(fs, path, rom)
    local document, document_error = Actors.from_filesystem(fs, path)
    if not document then return failure(document_error) end
    if type(rom) ~= "string" then return failure("NPC roster requires the validated FFA ROM") end
    local behavior_table, behavior_error = Npc.decode_behavior_table(rom)
    if not behavior_table then return failure(behavior_error) end
    local roster, roster_error = NpcRoster.from_source_entries(rom, document.entries, behavior_table.rows)
    if not roster then return failure(roster_error) end
    roster.source_path = document.source_path
    return {
        source_path = roster.source_path, entries = roster.entries, definitions = roster.definitions,
        behavior_table = roster.behavior_table,
    }
end

return NpcRoster
