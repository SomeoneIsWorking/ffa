local ScriptEvents = require("love.game.script_events")

local Events = {}
Events.__index = Events

function Events.new(progression, inventory, status)
    local self = setmetatable({ music_requests = {} }, Events)
    self.events = ScriptEvents.new(progression, inventory, function(request)
        self.music_requests[#self.music_requests + 1] = request
        return { ok = true, emitted = true }
    end, status)
    return self
end

function Events:execute(command)
    return self.events:execute(command)
end

return Events
