local ScriptEvents = require("love.game.script_events")
local Movement = require("love.game.script_npc_movement")
local HostOperations = require("love.assets.room_story_opcodes").host_names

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
-- `npc_movement` is love/game/script_npc_movement.lua: the guest's checkForFollower,
-- scriptObjectBehaviorMove and the bank03 objectBehaviorMove they dispatch to. It is injected rather
-- than reached into, and its result carries the advance decision the runner obeys (`queued`), so no
-- part of the queue or the stall lives here.
-- `special_effect` is love/game/room_story_special_effect.lua, the owner of $BA's two states.
-- `room_load` is love/game/room_load_sequence.lua, the owner of $F3/$F4's steps.
-- `on_room_script` is $EC's host: it populates the current room from its entry script's setup prefix
-- and answers the story the prefix hands over, or none.
-- `room_history` is the cleared-area history (love/game/room_cleared_history.lua) $AB empties.
function Events.new(progression, inventory, status, story_spawns, on_room_tile, on_player_step_start,
    on_player_step_tick, on_player_form, on_visual_effect, audio, vitals, mana, random, npc_movement,
    special_effect, room_load, on_room_script, room_history)
    local self = setmetatable({ music_requests = {}, on_player_step_start = on_player_step_start,
        on_player_step_tick = on_player_step_tick, on_player_form = on_player_form,
        on_visual_effect = on_visual_effect, vitals = vitals, mana = mana, random = random,
        room_load = room_load, on_room_script = on_room_script, room_history = room_history }, Events)
    self:bind_area(story_spawns, on_room_tile, npc_movement, special_effect)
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

-- The owners bound to the room the script runs in. A room load moves the script to another room, so the
-- host rebinds them there; an offstage room has none, and its operations refuse by name.
function Events:bind_area(story_spawns, on_room_tile, npc_movement, special_effect, on_door)
    self.story_spawns, self.on_room_tile = story_spawns, on_room_tile
    self.npc_movement, self.special_effect, self.on_door = npc_movement, special_effect, on_door
end

-- The owner of the operations the host performs whole (love/app/story_operations.lua).
function Events:bind_host(host)
    self.host = host
end

function Events:tick_host()
    if not self.host then return { ok = false, error = "room story host operation has no owner" } end
    return self.host:tick()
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
    if command.op == "fade_to_black" or command.op == "fade_to_normal" or command.op == "flash_screen"
        or command.op == "shake_screen" then
        if type(self.on_visual_effect) ~= "function" then
            return { ok = false, error = "room story visual effect has no presentation owner" }
        end
        return self.on_visual_effect(command)
    end
    if command.op == "special_effect" then
        if not self.special_effect or type(self.special_effect.start) ~= "function" then
            return { ok = false, error = "room story special effect has no attack-table owner" }
        end
        return self.special_effect:start(command)
    end
    if command.op == "load_room" or command.op == "load_room_instant" then
        if not self.room_load or type(self.room_load.start) ~= "function" then
            return { ok = false, error = "room story room load has no room-load owner" }
        end
        return self.room_load:start(command)
    end
    if HostOperations[command.op] then
        if not self.host then return { ok = false, error = "room story operation has no host owner" } end
        return self.host:execute(command)
    end
    if command.op == "run_room_script" or command.op == "run_exit_script"
        or command.op == "run_all_killed_script" then
        if type(self.on_room_script) ~= "function" then
            return { ok = false, error = "room story run_room_script has no room owner" }
        end
        return self.on_room_script(command)
    end
    if command.op == "clear_room_history" then
        if not self.room_history or type(self.room_history.clear) ~= "function" then
            return { ok = false, error = "room story clear_room_history has no cleared-history owner" }
        end
        return self.room_history:clear()
    end
    if command.op == "set_room_tile" then
        if type(self.on_room_tile) ~= "function" then
            return { ok = false, error = "room story room-tile operation has no art owner" }
        end
        return self.on_room_tile(command)
    end
    if command.op == "door" then
        if type(self.on_door) ~= "function" then
            return { ok = false, error = "room story door operation has no door owner" }
        end
        return self.on_door(command)
    end
    if command.op == "set_npc_types" or command.op == "spawn_npc" then
        if not self.story_spawns or type(self.story_spawns.execute) ~= "function" then
            return { ok = false, error = "room story NPC operation has no spawn owner" }
        end
        return self.story_spawns:execute(command)
    end
    if Movement.is_operation(command.op) then
        if not self.npc_movement or type(self.npc_movement.execute) ~= "function" then
            return { ok = false, error = "room story NPC movement has no movement owner" }
        end
        return self.npc_movement:execute(command)
    end
    return self.events:execute(command)
end

-- One frame of moveObjectsDuringScript (bank03 $4B4F). The guest drains its moving-object list from
-- the frame loop rather than from the script, so the session asks for it once per tick; a caller with
-- no movement owner has no list to drain, which is not an error.
function Events:tick_npc_movement()
    if not self.npc_movement or type(self.npc_movement.tick) ~= "function" then
        return { ok = true, moved = 0, retired = 0 }
    end
    return self.npc_movement:tick()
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

function Events:tick_room_load()
    if not self.room_load or type(self.room_load.tick) ~= "function" then
        return { ok = false, error = "room story room load has no room-load owner" }
    end
    return self.room_load:tick()
end

function Events:tick_special_effect()
    if not self.special_effect or type(self.special_effect.tick) ~= "function" then
        return { ok = false, error = "room story special effect has no attack-table owner" }
    end
    return self.special_effect:tick()
end

return Events
