local ScriptEvents = require("love.game.script_events")

local Events = {}
Events.__index = Events

function Events.new(progression, inventory, status, story_spawns)
    local self = setmetatable({ music_requests = {}, story_spawns = story_spawns }, Events)
    self.events = ScriptEvents.new(progression, inventory, function(request)
        self.music_requests[#self.music_requests + 1] = request
        return { ok = true, emitted = true }
    end, status)
    return self
end

function Events:execute(command)
    if command.op == "set_npc_types" or command.op == "spawn_npc" then
        if not self.story_spawns or type(self.story_spawns.execute) ~= "function" then
            return { ok = false, error = "room story NPC operation has no spawn owner" }
        end
        return self.story_spawns:execute(command)
    end
    return self.events:execute(command)
end

return Events
