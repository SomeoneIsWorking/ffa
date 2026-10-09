local Scripts = require("love.assets.map00_room_scripts")
local RoomSpawns = require("love.game.room_npc_spawns")
local SetupRuntime = require("love.game.room_setup_runtime")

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
    local selected_room = { x = room.x, z = room.z }
    if record.unsupported and not record.setup_program then
        self.spawns:clear()
        self.active_room = selected_room
        return { ok = true, room = selected_room, active = false,
            script_index = record.script_index, unsupported = record.unsupported, flag_writes = {},
            story_entry = record.unsupported.at }
    end
    local setup = SetupRuntime.evaluate(record.setup_program, self.progression)
    if not setup.ok then return setup end
    if not setup.active then
        self.spawns:clear()
        self.active_room = selected_room
        return { ok = true, room = selected_room, active = false,
            script_index = record.script_index, flag_writes = setup.flag_writes,
            unsupported = setup.unsupported, story_entry = setup.story_entry }
    end
    local activation = self.spawns:activate(setup.table_index)
    if not activation.ok then return activation end
    self.active_room = selected_room
    activation.room, activation.active = selected_room, true
    activation.script_index, activation.flag_writes = record.script_index, setup.flag_writes
    activation.unsupported, activation.story_entry = setup.unsupported, setup.story_entry
    activation.spawn_columns = setup.spawn_columns
    return activation
end

return Context
