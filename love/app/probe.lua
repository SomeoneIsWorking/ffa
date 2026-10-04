local ProbeController = {}
ProbeController.__index = ProbeController

local ACTION_KEYS = {
    right = "right",
    left = "left",
    up = "up",
    down = "down",
    a = "z",
    b = "x",
    item = "c",
    menu = "m",
    spell = "v",
}

local function decode_form_value(value)
    if value:find("%%([^%x]|$)") then
        return nil
    end
    return (value:gsub("+", " "):gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

local function form_fields(body)
    local fields = {}
    for pair in body:gmatch("[^&]+") do
        local key, value = pair:match("^([^=]+)=?(.*)$")
        if not key then
            return nil
        end
        key, value = decode_form_value(key), decode_form_value(value)
        if not key or not value then
            return nil
        end
        fields[key] = value
    end
    return fields
end

local function json_number(value)
    return string.format("%.6f", value)
end

local function json_string(value)
    local escaped = tostring(value):gsub("\\", "\\\\"):gsub('"', '\\"')
    escaped = escaped:gsub("[%z\1-\31]", function(character)
        return string.format("\\u%04x", string.byte(character))
    end)
    return '"' .. escaped .. '"'
end

function ProbeController.new(engine_probe)
    assert(engine_probe and engine_probe.poll and engine_probe.setState,
        "probe controller requires the engine probe module")
    return setmetatable({ engine_probe = engine_probe, rejected_commands = 0 }, ProbeController)
end

function ProbeController:poll_input(input)
    for _, command in ipairs(self.engine_probe.poll()) do
        local fields = command.target == "/command" and form_fields(command.body) or nil
        local key = fields and ACTION_KEYS[fields.action]
        local state = fields and fields.state or "pressed"
        if command.method ~= "POST" or not key or (state ~= "pressed" and state ~= "released") then
            self.rejected_commands = self.rejected_commands + 1
        elseif state == "pressed" then
            input:keypressed(key)
        else
            input:keyreleased(key)
        end
    end
end

function ProbeController:publish(app)
    local simulation = app.simulation
    local attack_runtime = app.attack_runtime
    local attack = attack_runtime and attack_runtime.timeline
    local attack_active = attack and attack.active or false
    local attack_step = attack_active and attack.current_step or -1
    local last_hit_target = attack_runtime and attack_runtime.last_hit_target or -1
    local last_collision_direction = attack_runtime and attack_runtime.last_collision_direction or 0
    local last_hit_damage = attack_runtime and attack_runtime.last_hit_damage or -1
    local projectile_runtime = app.projectile_runtime
    local projectile_count = projectile_runtime and #projectile_runtime.projectiles or 0
    local last_player_damage = projectile_runtime and projectile_runtime.last_player_damage or -1
    local room = app.room_session and app.room_session.current
    local room_script_index = room and room.script_index or -1
    local room_script_unported = room and room.unsupported_script ~= nil or false
    local story_session = app.room_story_session
    local story_runner = story_session and story_session.runner
    local story_state = story_runner and story_runner.state or "none"
    local story_source = story_runner and story_runner.frames
        and story_runner.frames[#story_runner.frames]
        and story_runner.frames[#story_runner.frames].source_key or -1
    local story_instruction = story_runner and story_runner.frames
        and story_runner.frames[#story_runner.frames]
        and story_runner.frames[#story_runner.frames].instruction or -1
    local story_error = story_runner and story_runner.error or ""
    local music_request_count = app.room_story_events and #app.room_story_events.music_requests or 0
    -- What the playback owner actually did: the device it opened, the request it is sounding and
    -- how many samples the device took. Without these the snapshot cannot tell a played sound from
    -- a rendered one nobody heard.
    local audio = app.audio_session and app.audio_session:state() or nil
    local audio_device = audio and audio.device or "absent"
    local audio_sfx = audio and audio.playing_request_id or -1
    local audio_music = audio and audio.music_voice or "absent"
    local audio_samples = audio and audio.delivered_samples or 0
    local npc_count = app.targets and #app.targets or 0
    local state
    if not simulation then
        -- The title screen is a live, drivable state, not a failure: report its phase so a control
        -- client can see which screen it is on instead of reading "not ready".
        local title_phase = app.title_screen and app.title_screen.phase or "absent"
        state = string.format('{"ready":false,"at_title":true,"title_phase":%s,"error":%s}',
            json_string(tostring(title_phase)), json_string(app.error_message or "awaiting title decision"))
    else
        state = string.format(
            '{"ready":true,"tick":%d,"x":%s,"y":%s,"z":%s,"facing":%s,"walking":%s,"form":%s,"attack_active":%s,"attack_step":%d,"last_hit_target":%d,"last_collision_direction":%d,"last_hit_damage":%d,"player_hp":%d,"projectile_count":%d,"npc_count":%d,"last_player_damage":%d,"room_script_index":%d,"room_script_unported":%s,"room_story_state":%s,"room_story_source":%d,"room_story_instruction":%d,"room_story_error":%s,"room_story_music_requests":%d,"audio_device":%s,"audio_sfx_request":%d,"audio_music_voice":%s,"audio_delivered_samples":%d,"rejected_commands":%d}',
            simulation.tick_count, json_number(simulation.position.x), json_number(simulation.position.y),
            json_number(simulation.position.z), json_string(simulation.facing), tostring(simulation.walking),
            json_string(simulation.form),
            tostring(attack_active), attack_step, last_hit_target, last_collision_direction,
            last_hit_damage, app.player_vitals and app.player_vitals.current_hp or -1,
            projectile_count, npc_count, last_player_damage, room_script_index, tostring(room_script_unported),
            json_string(story_state), story_source, story_instruction, json_string(story_error),
            music_request_count, json_string(audio_device), audio_sfx, json_string(audio_music),
            audio_samples, self.rejected_commands)
    end
    assert(self.engine_probe.setState(state), "engine probe rejected the state snapshot")
end

return ProbeController
