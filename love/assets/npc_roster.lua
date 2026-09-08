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
        entries[#entries + 1] = entry
    end
    return { source_path = document.source_path, entries = entries, definitions = definitions }
end

return NpcRoster
