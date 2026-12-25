local FlagConditions = require("love.game.script_flag_conditions")
local GearUpgrade = require("love.game.gear_upgrade")
local Inventory = require("love.game.inventory")

local ScriptEvents = {}
ScriptEvents.__index = ScriptEvents

local function failure(message)
    return { ok = false, error = message }
end

local function valid_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

-- `music_request` and `sound_effect_request` are the audio request boundaries, injected rather
-- than reached into: a script that plays music or a sound effect hands the id to whoever owns
-- playback. They are appended after the owners the first version of this boundary took, so a
-- caller that supplies neither keeps the refusal it had before.
function ScriptEvents.new(progression, inventory, music_request, status, sound_effect_request)
    return setmetatable({ progression = progression, inventory = inventory,
        music_request = music_request, status = status,
        sound_effect_request = sound_effect_request }, ScriptEvents)
end

-- The audio boundary as this owner takes it: one session, two request callbacks.
function ScriptEvents.with_audio(progression, inventory, status, audio)
    return ScriptEvents.new(progression, inventory,
        audio and function(request) return audio:music_request(request) end,
        status,
        audio and function(request) return audio:sound_effect(request) end)
end

function ScriptEvents:execute(command)
    if type(command) == "table" and command.op == "set_direction_flags" and self.progression then
        return self.progression:set_direction_flags(command.facing)
    end
    if not self.progression or not self.inventory then
        return failure("script effects require progression and inventory owners")
    end
    if type(command) ~= "table" then return failure("script operation must be a table") end
    local operation = command.op
    if operation == "if_flags" then
        return FlagConditions.matches(self.progression, command.conditions, true)
    elseif operation == "if_inventory" or operation == "if_equipped" then
        return self:_holds_all(command.conditions, operation == "if_equipped")
    elseif operation == "set_flag" then
        return self:_set_flag(command.index, true)
    elseif operation == "clear_flag" then
        return self:_set_flag(command.index, false)
    elseif operation == "clear_status" then
        return self:_clear_status(command.mask)
    elseif operation == "give_status" then
        return self:_give_status(command.mask)
    elseif operation == "set_location_flags" then
        return self:_set_location_flags(command.value)
    elseif operation == "yes_no_answer" then
        return self:_yes_no_answer(command.answer)
    elseif operation == "set_rng_bits" then
        return self:_set_rng_bits(command.value)
    elseif operation == "set_music" then
        return self:_set_music(command.request)
    elseif operation == "sound_effect" then
        return self:_sound_effect(command.request)
    elseif operation == "give_xp" then
        return self.progression:add_experience(command.amount)
    elseif operation == "give_money" then
        return self.progression:add_money(command.amount)
    elseif operation == "take_money" then
        return self:_take_money(command.amount)
    elseif operation == "give_item" or operation == "give_magic" or operation == "give_equipment" then
        return self:_give_table_entry(command.table_index, operation:sub(6))
    elseif operation == "remove_item" or operation == "remove_magic" or operation == "remove_equipment" then
        return self:_remove_table_entry(command.table_index, operation:sub(8))
    end
    return failure("script operation '" .. tostring(operation) .. "' is not ported")
end

-- findSpellItemOrEquipment 00:33CF: every listed unified inventory ID must be held (owned anywhere for
-- IfInventory, equipped for IfEquiped).
function ScriptEvents:_holds_all(ids, equipped)
    if type(ids) ~= "table" or #ids == 0 then return failure("inventory condition needs at least one ID") end
    for _, id in ipairs(ids) do
        if not valid_byte(id) or id == 0 then return failure("inventory condition ID must be in $01..$FF") end
        -- The stored bytes are masked to seven bits and the listed ID is not, so $80 and up never match.
        -- What the story asks for in hand it may take out of the pack (plan 0195); gear has to be worn.
        local from_pack = not equipped or Inventory.resolve_unified(id) == "item"
        local held = id < 0x80 and (self.inventory:has_equipped(id) or from_pack and self.inventory:owns(id))
        -- Who carries a better axe, for which the Battle Axe went, has an axe.
        held = held or not equipped and id < 0x80 and GearUpgrade.stands_for(self.inventory, id)
        if held and equipped and from_pack then self.inventory.asked_item_id = id end
        if not held then return { ok = true, matched = false } end
    end
    return { ok = true, matched = true }
end

function ScriptEvents:_clear_status(mask)
    if not valid_byte(mask) or mask > 0x1F then
        return failure("status clear mask must be an unsigned five-bit value")
    end
    if not self.status or type(self.status.clear) ~= "function" then
        return failure("script status effect requires the player status owner")
    end
    return self.status:clear(mask)
end

function ScriptEvents:_give_status(mask)
    if not valid_byte(mask) or mask == 0 then
        return failure("status grant mask must be a non-zero unsigned byte")
    end
    if not self.status or type(self.status.inflict) ~= "function" then
        return failure("script status grant requires the player status owner")
    end
    return self.status:inflict(mask)
end

-- scriptOpCodeSetLocationFlags (bank00 $3B66) masks its operand to six bits and writes them into
-- wScriptFlags0E ($d7d4), keeping that byte's top two bits. getScriptFlag (bank00 $3602) numbers a
-- byte's flags from its top bit, so byte bit 0 is flag 0E.7 ($77) and bit 5 is flag 0E.2 ($72).
local LOCATION_FLAG_COUNT = 6
local LOCATION_FLAG_BASE = 0x0E * 8 + 7

function ScriptEvents:_set_location_flags(value)
    if not valid_byte(value) then
        return failure("location flags must be an unsigned byte")
    end
    local bits, indices = value % (2 ^ LOCATION_FLAG_COUNT), {}
    for bit = 0, LOCATION_FLAG_COUNT - 1 do
        local index = LOCATION_FLAG_BASE - bit
        local enabled = math.floor(bits / (2 ^ bit)) % 2 == 1
        local written = self.progression:set_script_flag(index, enabled)
        if not written.ok then return written end
        indices[#indices + 1] = { index = index, set = enabled }
    end
    return { ok = true, value = value, bits = bits, flag_indices = indices }
end

function ScriptEvents:_set_flag(index, enabled)
    if not valid_byte(index) or index > 0x7F then
        return failure("script flag index must be an unsigned 7-bit value")
    end
    return self.progression:set_script_flag(index, enabled)
end

-- scriptOpCodeRNG (bank00 00:39b2) does `B = getRandomByte & $03` and then
-- `wScriptFlags0F = (wScriptFlags0F & $fc) | B`, so the value's LOW bit lands in bit 0 and its high bit
-- in bit 1 of wScriptFlags0F ($d7d5). Under getScriptFlag's numbering (00:3602) bit 0 of $d7d5 is flag
-- 127 and bit 1 is flag 126 -- the reversed bit order means the low bit is the *higher* index. Assigning
-- 126 the low bit transposes the two, so `rng` reads back swapped.
function ScriptEvents:_set_rng_bits(value)
    if not valid_byte(value) or value > 3 then
        return failure("script RNG value must be in the range 0..3")
    end
    local low = self.progression:set_script_flag(127, value % 2 == 1)
    if not low.ok then return low end
    local high = self.progression:set_script_flag(126, math.floor(value / 2) % 2 == 1)
    if not high.ok then return high end
    return { ok = true, value = value, flag_indices = { 127, 126 } }
end

-- yesNoWindowFinish 00:3547: the confirm sound, then the answer's bit 0 into wScriptFlags0F bit 0, flag
-- 127 (set for No), the bit scriptOpCodeRNG also writes.
ScriptEvents.YES_NO_SOUND = 0x12

function ScriptEvents:_yes_no_answer(answer)
    if answer ~= 0 and answer ~= 1 then return failure("yes/no answer must be 0 (Yes) or 1 (No)") end
    local sounded = self:_sound_effect(ScriptEvents.YES_NO_SOUND)
    if not sounded.ok then return sounded end
    return self.progression:set_script_flag(127, answer == 1)
end

function ScriptEvents:_set_music(request)
    if not valid_byte(request) then
        return failure("music request must be an unsigned byte")
    end
    if type(self.music_request) ~= "function" then
        return failure("script music effect requires the native audio request boundary")
    end
    local result = self.music_request(request)
    if type(result) ~= "table" or not result.ok then
        return failure(type(result) == "table" and result.error or "native audio request failed")
    end
    result.music_request = request
    return result
end

function ScriptEvents:_sound_effect(request)
    if not valid_byte(request) then
        return failure("sound effect request must be an unsigned byte")
    end
    if type(self.sound_effect_request) ~= "function" then
        return failure("script sound effect requires the native audio request boundary")
    end
    local result = self.sound_effect_request(request)
    if type(result) ~= "table" or not result.ok then
        return failure(type(result) == "table" and result.error
            or "native sound effect request failed")
    end
    result.sound_effect_request = request
    return result
end

function ScriptEvents:_give_table_entry(index, kind)
    if not valid_byte(index) then
        return failure(kind .. " table index must be an unsigned byte")
    end
    local result
    if kind == "item" then
        result = self.inventory:give_item(9 + index)
    elseif kind == "magic" then
        result = self.inventory:give_magic(1 + index)
    elseif kind == "equipment" then
        result = GearUpgrade.give(self.inventory, 1 + index)
        if result.gold then
            local gained = self.progression:add_money(result.gold)
            if not gained.ok then return gained end
        end
    else
        return failure("unknown script reward kind '" .. kind .. "'")
    end
    if not result.ok then return result end
    local capacity = self.progression:set_script_flag(5, not result.added)
    if not capacity.ok then return capacity end
    result.table_index, result.kind, result.capacity_flag = index, kind, 5
    return result
end

function ScriptEvents:_remove_table_entry(index, kind)
    if not valid_byte(index) then
        return failure(kind .. " table index must be an unsigned byte")
    end
    local removed
    if kind == "item" then
        removed = self.inventory:remove_item(9 + index)
    elseif kind == "magic" then
        removed = self.inventory:remove_magic(1 + index)
    elseif kind == "equipment" then
        removed = self.inventory:remove_equipment(1 + index)
    else
        return failure("unknown script reward kind '" .. kind .. "'")
    end
    return { ok = true, removed = removed, table_index = index, kind = kind }
end

function ScriptEvents:_take_money(amount)
    if not valid_byte(amount) and not (type(amount) == "number" and amount == math.floor(amount)
        and amount >= 0 and amount <= 0xFFFF) then
        return failure("money cost must be an unsigned 16-bit value")
    end
    local result = self.progression:take_money(amount)
    if result.ok then
        local cleared = self.progression:set_script_flag(6, false)
        if not cleared.ok then return cleared end
        result.insufficient_money, result.flag_index = false, 6
        return result
    end
    if result.error ~= "not enough money" then return result end
    local flagged = self.progression:set_script_flag(6, true)
    if not flagged.ok then return flagged end
    return { ok = true, spent = 0, money = self.progression.money,
        insufficient_money = true, flag_index = 6 }
end

return ScriptEvents
