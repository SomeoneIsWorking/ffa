local Scripts = require("love.assets.map00_room_scripts")
local Conditions = require("love.game.script_flag_conditions")
local RoomSpawns = require("love.game.room_npc_spawns")

local Context = {}
Context.__index = Context

function Context.new(decoded_scripts, decoded_spawns, progression, random)
    local result = setmetatable({ rooms = {}, progression = progression, error = nil, active_room = nil,
        spawns = RoomSpawns.new(decoded_spawns, random) }, Context)
    local valid = Scripts.validate(decoded_scripts)
    if not valid.ok then result.error = valid.error end
    if not progression or type(progression.get_script_flag) ~= "function" then
        result.error = "room NPC context requires the progression flag owner"
    end
    if not result.error then result.rooms = decoded_scripts.rooms end
    if not result.error and result.spawns.error then result.error = result.spawns.error end
    return result
end

function Context:activate(room)
    if self.error then return { ok = false, error = self.error } end
    if type(room) ~= "table" or room.x < 0 or room.x >= 16 or room.z < 0 or room.z >= 16 then
        return { ok = false, error = "map $00 room is outside the 16x16 source table" }
    end
    local record = self.rooms[room.z * 16 + room.x + 1]
    local matches = {}
    for _, candidate in ipairs(record.npc_type_candidates) do
        local matched = Conditions.matches(self.progression, candidate.conditions)
        if not matched.ok then return matched end
        if matched.matched then matches[#matches + 1] = candidate end
    end
    if #matches > 1 then return { ok = false, error = "room has multiple matching NPC setup candidates" } end
    self.active_room = { x = room.x, z = room.z }
    if #matches == 0 then
        self.spawns:clear()
        return { ok = true, room = self.active_room, active = false, script_index = record.script_index }
    end
    local candidate = matches[1]
    local activation = self.spawns:activate(candidate.table_index)
    if not activation.ok then return activation end
    activation.room, activation.active = self.active_room, true
    activation.script_index, activation.conditions = record.script_index, candidate.conditions
    activation.spawn_columns, activation.candidate_source = candidate.spawn_columns, candidate.source
    return activation
end

return Context
