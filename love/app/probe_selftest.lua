local Input = require("love.input")
local ProbeController = require("love.app.probe")

local Selftest = {}

function Selftest.run()
    local commands = {
        { method = "POST", target = "/command", body = "action=right&state=pressed" },
        { method = "POST", target = "/command", body = "action=a&state=released" },
        { method = "POST", target = "/command", body = "action=%ZZ&state=pressed" },
        { method = "GET", target = "/state", body = "" },
    }
    local snapshot
    local probe = {
        poll = function() return commands end,
        setState = function(state)
            snapshot = state
            return true
        end,
    }
    local input = Input.new()
    local controller = ProbeController.new(probe)
    controller:poll_input(input)
    assert(input:is_held(Input.RIGHT) and not input:is_held(Input.A)
        and controller.rejected_commands == 2)
    controller:publish({ simulation = {
        tick_count = 4, position = { x = 1, y = 0, z = 2 }, facing = "south", walking = true, form = "normal",
    }, player_vitals = { current_hp = 19 }, error_message = nil })
    assert(snapshot and snapshot:find('"tick":4', 1, true)
        and snapshot:find('"walking":true', 1, true)
        and snapshot:find('"form":"normal"', 1, true)
        and snapshot:find('"player_hp":19', 1, true)
        and snapshot:find('"room_script_unported":false', 1, true)
        and snapshot:find('"npc_count":0', 1, true)
        and snapshot:find('"room_story_state":"none"', 1, true)
        and snapshot:find('"room_story_source":-1', 1, true)
        and snapshot:find('"room_story_music_requests":0', 1, true)
        and snapshot:find('"audio_device":"absent"', 1, true)
        and snapshot:find('"audio_sfx_request":-1', 1, true)
        and snapshot:find('"audio_delivered_samples":0', 1, true))
    -- A session with no host device reports that, and reports no samples delivered, rather than
    -- reporting a sound that was never played.
    controller:publish({ simulation = {
        tick_count = 4, position = { x = 1, y = 0, z = 2 }, facing = "south", walking = true, form = "normal",
    }, audio_session = { state = function() return { device = "no_device", playing_request_id = -1,
        music_voice = "no_music_voice", delivered_samples = 0 } end } })
    assert(snapshot:find('"audio_device":"no_device"', 1, true)
        and snapshot:find('"audio_music_voice":"no_music_voice"', 1, true)
        and snapshot:find('"audio_delivered_samples":0', 1, true))
    controller:publish({ simulation = {
        tick_count = 5, position = { x = 1, y = 0, z = 2 }, facing = "south", walking = false, form = "chocobo",
    }, room_session = { current = { script_index = 1000, unsupported_script = { opcode = 0xF8 } } },
        room_story_session = { runner = { state = "waiting_message", error = "", frames = {
            { source_key = 0x1234, instruction = 7 }, }, } },
        room_story_events = { music_requests = { 7 } } })
    assert(snapshot:find('"room_script_index":1000', 1, true)
        and snapshot:find('"room_script_unported":true', 1, true)
        and snapshot:find('"npc_count":0', 1, true)
        and snapshot:find('"room_story_state":"waiting_message"', 1, true)
        and snapshot:find('"room_story_source":4660', 1, true)
        and snapshot:find('"room_story_instruction":7', 1, true)
        and snapshot:find('"room_story_music_requests":1', 1, true))
    controller:publish({ simulation = nil, error_message = 'bad"line\n' })
    assert(snapshot:find('"ready":false', 1, true)
        and snapshot:find('"error":"bad\\"line\\u000a"', 1, true))
    return true
end

return Selftest
