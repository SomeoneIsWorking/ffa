local ScriptEvents = require("love.game.script_events")

local Events = {}
Events.__index = Events

-- `audio` is the playback owner (love/game/audio_session.lua), injected rather than reached into:
-- the set_music and sound_effect instructions hand their operand to it as they execute. It is
-- optional so a caller with no audio session keeps the record-only behaviour.
--
-- `vitals`, `mana` and `random` serve the three effects that reach past progression and inventory:
-- the two full-restore operations write the player's HP and MP, and the RNG operation draws the
-- random byte the source masks to two bits. Each is optional in the sense that a caller that
-- supplies none gets a refusal naming the missing owner, never a silently skipped effect.
function Events.new(progression, inventory, status, story_spawns, on_room_tile, on_player_step_start,
    on_player_step_tick, on_player_form, on_visual_effect, audio, vitals, mana, random)
    local self = setmetatable({ music_requests = {}, story_spawns = story_spawns,
        on_room_tile = on_room_tile, on_player_step_start = on_player_step_start,
        on_player_step_tick = on_player_step_tick, on_player_form = on_player_form,
        on_visual_effect = on_visual_effect, vitals = vitals, mana = mana, random = random }, Events)
    local function play_music(request)
        self.music_requests[#self.music_requests + 1] = request
        if audio == nil then return { ok = true, emitted = true } end
        return audio:music_request(request)
    end
    local function play_sound_effect(request)
        if audio == nil then return { ok = true, emitted = true } end
        return audio:sound_effect(request)
    end
    self.events = ScriptEvents.new(progression, inventory, play_music, status, play_sound_effect)
    return self
end

-- scriptOpCodeFullHealDummyFA (bank00 $3947) copies wMaxHP into wHP outright, and
-- scriptOpCodeFullMana (bank00 $3960) does the same for mana. Neither is a heal of an amount: both
-- are an assignment, so the source's own saturating restore owner is asked for the whole maximum.
function Events:full_heal()
    if not self.vitals or type(self.vitals.restore_health) ~= "function" then
        return { ok = false, error = "room story full heal has no player-vitals owner" }
    end
    return self.vitals:restore_health(self.vitals.max_hp)
end

function Events:full_mana()
    if not self.mana or type(self.mana.restore) ~= "function" then
        return { ok = false, error = "room story full mana has no player-mana owner" }
    end
    return self.mana:restore(self.mana.max_mana)
end

-- scriptOpCodeRNG (bank00 $39B2) takes one random byte, masks it to two bits and stores them in the
-- script flag byte the later IfFlags conditions read. The masking is the source's, so it happens
-- here; which flag indices those two bits are is the shared effect owner's decision.
function Events:rng()
    if not self.random or type(self.random.next_byte) ~= "function" then
        return { ok = false, error = "room story RNG operation has no random owner" }
    end
    return self.events:execute({ op = "set_rng_bits", value = self.random:next_byte() % 4 })
end

function Events:execute(command)
    if command.op == "full_heal" then return self:full_heal() end
    if command.op == "full_mana" then return self:full_mana() end
    if command.op == "rng" then return self:rng() end
    if command.op == "player_step" then
        if type(self.on_player_step_start) ~= "function" then
            return { ok = false, error = "room story player-step operation has no movement owner" }
        end
        return self.on_player_step_start(command)
    end
    if command.op == "player_on_chocobo" or command.op == "player_on_chocobot" then
        if type(self.on_player_form) ~= "function" then
            return { ok = false, error = "room story chocobo-form operation has no form owner" }
        end
        return self.on_player_form(command)
    end
    if command.op == "fade_to_black" or command.op == "flash_screen" or command.op == "shake_screen" then
        if type(self.on_visual_effect) ~= "function" then
            return { ok = false, error = "room story visual effect has no presentation owner" }
        end
        return self.on_visual_effect(command)
    end
    if command.op == "set_room_tile" then
        if type(self.on_room_tile) ~= "function" then
            return { ok = false, error = "room story room-tile operation has no art owner" }
        end
        return self.on_room_tile(command)
    end
    if command.op == "set_npc_types" or command.op == "spawn_npc" then
        if not self.story_spawns or type(self.story_spawns.execute) ~= "function" then
            return { ok = false, error = "room story NPC operation has no spawn owner" }
        end
        return self.story_spawns:execute(command)
    end
    return self.events:execute(command)
end

function Events:tick_player_step()
    if type(self.on_player_step_tick) ~= "function" then
        return { ok = false, error = "room story player-step operation has no movement owner" }
    end
    return self.on_player_step_tick()
end

function Events:tick_visual_effect()
    if type(self.on_visual_effect) ~= "function" then
        return { ok = false, error = "room story visual effect has no presentation owner" }
    end
    return self.on_visual_effect({ op = "tick_visual_effect" })
end

return Events
