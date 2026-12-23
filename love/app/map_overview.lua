-- The map screen as script $001F runs it: a shutter closes over the room, the map is there when it opens
-- (openMinimap 01:4164), any button ends the wait (scriptOpCodeWaitMapClose 00:0DBC), and the shutter
-- brings the room back (closeMinimap 01:4180). App holds what is shown (`app.map_overview`).
local Overview = require("love.assets.overview")
local PlayerAttack = require("love.app.player_attack")
local Scripts = require("love.assets.room_scripts")
local Sequence = require("love.game.room_load_sequence")

local MapOverview = {}
MapOverview.SCRIPT = 0x1F
-- 00:0DCB: the marker is there for 32 frames and gone for 32.
MapOverview.MARKER_FRAMES = 32

local Turn = {}
Turn.__index = Turn

-- One shutter down and up, `change` made while it is shut.
local function turn(app, effects, change)
    local closed = effects:start_shutter_close()
    if not closed.ok then return nil, closed end
    app.audio_session:sound_effect(Sequence.SHUTTER_CLOSE_SFX)
    return setmetatable({ app = app, effects = effects, change = change }, Turn), { ok = true, complete = false }
end

function Turn:tick()
    local ticked = self.effects:tick()
    if not ticked.ok or not ticked.complete then return ticked end
    if not self.change then return ticked end
    local changed = self.change()
    self.change = nil
    if not changed.ok then return changed end
    PlayerAttack.stop(self.app)
    self.app.audio_session:sound_effect(Sequence.SHUTTER_OPEN_SFX)
    return self.effects:start_shutter_open()
end

function MapOverview.open(app, effects)
    return turn(app, effects, function()
        local location = app.room_session.location
        local picture, picture_error = Overview.picture(app.rom_bytes, location.map, location.room, function(room)
            return app.room_session.history:contains(location.map, room)
        end)
        if not picture then return { ok = false, error = picture_error } end
        app.map_overview = { picture = picture, frames = 0 }
        return { ok = true }
    end)
end

function MapOverview.close(app, effects)
    return turn(app, effects, function()
        app.map_overview = nil
        return { ok = true }
    end)
end

-- The wait: the marker blinks until a button is held.
function MapOverview.wait(app)
    return { tick = function()
        if app.input.held_buttons ~= 0 then return { ok = true, complete = true } end
        app.map_overview.frames = app.map_overview.frames + 1
        return { ok = true, complete = false }
    end }
end

function MapOverview.marker_shown(overview)
    return math.floor(overview.frames / MapOverview.MARKER_FRAMES) % 2 == 0
end

-- The menu's Map, runMinimapScript 02:4EC3.
function MapOverview.story(app)
    return Scripts.story_for_index(app.rom_bytes, MapOverview.SCRIPT)
end

return MapOverview
