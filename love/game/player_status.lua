local PlayerStatus = {}
PlayerStatus.__index = PlayerStatus

PlayerStatus.POISON = 1
PlayerStatus.DARK = 2
PlayerStatus.STONE = 4
PlayerStatus.MOOGLE = 8
PlayerStatus.FUJI_ASK = 16
PlayerStatus.CLEARABLE_MASK = 15
PlayerStatus.EFFECT_MASK = 31
PlayerStatus.STATUS_DURATION_FRAMES = 0x1E0
PlayerStatus.STATUS_TICK_INTERVAL_FRAMES = 0x3C

PlayerStatus.STATUS_ORDER = { PlayerStatus.POISON, PlayerStatus.DARK, PlayerStatus.STONE,
    PlayerStatus.MOOGLE, PlayerStatus.FUJI_ASK }
local TIMED_FLAGS = PlayerStatus.STATUS_ORDER
local PERIODIC_FLAGS = { [PlayerStatus.POISON] = true, [PlayerStatus.FUJI_ASK] = true }

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_u16(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFFFF
end

local function mask_and(first, second)
    local result = 0
    local bit = 1
    while bit <= 0x80 do
        if math.floor(first / bit) % 2 == 1 and math.floor(second / bit) % 2 == 1 then
            result = result + bit
        end
        bit = bit * 2
    end
    return result
end

local function mask_or(first, second)
    return first + second - mask_and(first, second)
end

function PlayerStatus.new(initial_flags)
    local status = setmetatable({ flags = 0, duration_remaining = {}, tick_remaining = {},
        validation_error = nil }, PlayerStatus)
    if initial_flags ~= nil then
        local result = status:inflict(initial_flags)
        if not result.ok then
            status.validation_error = result.error
        end
    end
    return status
end

function PlayerStatus:inflict(mask)
    if self.validation_error then
        return failure(self.validation_error)
    end
    if not is_byte(mask) then
        return failure("status mask must be an unsigned byte")
    end
    local previous = self.flags
    self.flags = mask_or(self.flags, mask)
    if mask_and(mask, PlayerStatus.DARK) ~= 0 then self.lit = false end
    for _, status_flag in ipairs(TIMED_FLAGS) do
        if mask_and(mask, status_flag) ~= 0 then
            self.duration_remaining[status_flag] = PlayerStatus.STATUS_DURATION_FRAMES
            if PERIODIC_FLAGS[status_flag] then
                self.tick_remaining[status_flag] = 1
            end
        end
    end
    return { ok = true, flags = self.flags, new = mask_and(mask, 0xFF - previous),
        refreshed = mask_and(mask, previous) }
end

-- wScriptDarknessEffect bit 0: a script's darkness, which stays with the place; `lit` is its picture lifted.
function PlayerStatus:set_script_darkness(active)
    self.script_darkness, self.lit = active == true, false
    return { ok = true, active = self.script_darkness }
end

-- wPlayerSpecialFlags bit 1, setDarkGraphicEffect 00:01F4 and removeDarkGraphicEffect 00:0204.
function PlayerStatus:is_dark()
    if self.script_darkness then return not self.lit end
    return self:has(PlayerStatus.DARK)
end

-- itemsListLights, 02:711C: the light burns its element byte times four frames.
function PlayerStatus:light(element)
    if not is_byte(element) then return failure("a light's element must be an unsigned byte") end
    self.lit, self.light_remaining = true, element * 4
    return { ok = true, light_remaining = self.light_remaining }
end

-- updateStatusEffects 02:78C6 looks at the burnt-out light only while some ailment runs, so a light in a dark
-- place lasts until then or until a script darkens the place again.
function PlayerStatus:_tick_light()
    if not self.light_remaining then return end
    self.light_remaining = math.max(self.light_remaining - 1, 0)
    if self.light_remaining == 0 and self.flags ~= 0 then self.light_remaining, self.lit = nil, false end
end

function PlayerStatus:apply(mask)
    return self:inflict(mask).ok
end

function PlayerStatus:clear(mask)
    if self.validation_error then
        return failure(self.validation_error)
    end
    if not is_byte(mask) then
        return failure("status mask must be an unsigned byte")
    end
    local removed = mask_and(self.flags, mask)
    self.flags = mask_and(self.flags, 0xFF - mask)
    for _, status_flag in ipairs(TIMED_FLAGS) do
        if mask_and(mask, status_flag) ~= 0 then
            self.duration_remaining[status_flag] = nil
            self.tick_remaining[status_flag] = nil
        end
    end
    return { ok = true, mask = mask, removed = removed, flags = self.flags }
end

function PlayerStatus:has(mask)
    return is_byte(mask) and mask_and(self.flags, mask) == mask
end

function PlayerStatus:snapshot()
    local durations = {}
    local ticks = {}
    for _, status_flag in ipairs(TIMED_FLAGS) do
        durations[status_flag] = self.duration_remaining[status_flag]
        ticks[status_flag] = self.tick_remaining[status_flag]
    end
    return { flags = self.flags, duration_remaining = durations, tick_remaining = ticks }
end

function PlayerStatus:restore(snapshot)
    if type(snapshot) ~= "table" or not is_byte(snapshot.flags) then
        return failure("status snapshot flags must be an unsigned byte")
    end
    if snapshot.duration_remaining ~= nil and type(snapshot.duration_remaining) ~= "table" then
        return failure("status snapshot durations must be a table")
    end
    if snapshot.tick_remaining ~= nil and type(snapshot.tick_remaining) ~= "table" then
        return failure("status snapshot ticks must be a table")
    end
    if snapshot.duration_remaining == nil and snapshot.tick_remaining == nil then
        local cleared = self:clear(0xFF)
        if not cleared.ok then
            return cleared
        end
        return self:inflict(snapshot.flags)
    end
    for _, status_flag in ipairs(TIMED_FLAGS) do
        local active = mask_and(snapshot.flags, status_flag) ~= 0
        local duration = snapshot.duration_remaining[status_flag]
        local tick = snapshot.tick_remaining[status_flag]
        if active then
            if type(duration) ~= "number" or duration ~= math.floor(duration)
                or duration < 1 or duration > PlayerStatus.STATUS_DURATION_FRAMES then
                return failure("status snapshot duration is outside its bounded lifetime")
            end
            if PERIODIC_FLAGS[status_flag] then
                if type(tick) ~= "number" or tick ~= math.floor(tick)
                    or tick < 1 or tick > PlayerStatus.STATUS_TICK_INTERVAL_FRAMES then
                    return failure("status snapshot tick is outside its bounded interval")
                end
            elseif tick ~= nil then
                return failure("status snapshot has a tick for a non-periodic status")
            end
        elseif duration ~= nil or tick ~= nil then
            return failure("status snapshot contains timing for an inactive status")
        end
    end
    local cleared = self:clear(0xFF)
    if not cleared.ok then
        return cleared
    end
    for _, status_flag in ipairs(TIMED_FLAGS) do
        local active = mask_and(snapshot.flags, status_flag) ~= 0
        if active then
            self.duration_remaining[status_flag] = snapshot.duration_remaining[status_flag]
            self.tick_remaining[status_flag] = snapshot.tick_remaining[status_flag]
        end
    end
    self.flags = snapshot.flags
    return { ok = true, flags = self.flags }
end

function PlayerStatus.resolve_infliction(status_mask, random_byte)
    if not is_byte(status_mask) or not is_byte(random_byte) then
        return failure("status roll inputs must be unsigned bytes")
    end
    local swapped = (math.floor(random_byte / 16) + (random_byte % 16) * 16) % 256
    local inflicted = mask_and(mask_and(mask_and(swapped, random_byte), status_mask),
        PlayerStatus.CLEARABLE_MASK)
    return { ok = true, status_mask = status_mask, random_byte = random_byte, inflicted = inflicted }
end

function PlayerStatus:tick(max_hp, current_hp, main_game_state)
    main_game_state = main_game_state or 0
    if not is_u16(max_hp) or not is_u16(current_hp) or current_hp > max_hp then
        return failure("status tick HP values are outside their bounded range")
    end
    if not is_byte(main_game_state) then
        return failure("status tick main-game-state must be an unsigned byte")
    end
    if main_game_state == 0 and current_hp > 0 then self:_tick_light() end
    local working_hp, damage, healing, ticked, expired = current_hp, 0, 0, 0, 0
    for _, status_flag in ipairs(TIMED_FLAGS) do
        if mask_and(self.flags, status_flag) ~= 0 then
            if main_game_state == 0 and working_hp > 0 and PERIODIC_FLAGS[status_flag] then
                local next_tick = (self.tick_remaining[status_flag] or 1) - 1
                if next_tick <= 0 then
                    local amount = math.floor(max_hp / 20) + 1
                    if status_flag == PlayerStatus.POISON then
                        local poison_damage = math.min(working_hp, amount)
                        working_hp = working_hp - poison_damage
                        damage = damage + poison_damage
                    else
                        local fuji_healing = math.min(max_hp - working_hp, amount)
                        working_hp = working_hp + fuji_healing
                        healing = healing + fuji_healing
                    end
                    ticked = mask_or(ticked, status_flag)
                    self.tick_remaining[status_flag] = PlayerStatus.STATUS_TICK_INTERVAL_FRAMES
                else
                    self.tick_remaining[status_flag] = next_tick
                end
            end
            local remaining = (self.duration_remaining[status_flag] or PlayerStatus.STATUS_DURATION_FRAMES) - 1
            if remaining <= 0 then
                expired = mask_or(expired, status_flag)
                self.duration_remaining[status_flag] = nil
                self.tick_remaining[status_flag] = nil
            else
                self.duration_remaining[status_flag] = remaining
            end
        end
    end
    if expired ~= 0 then
        self.flags = mask_and(self.flags, 0xFF - expired)
    end
    return { ok = true, damage = damage, healing = healing, ticked = ticked,
        expired = expired, flags = self.flags, remaining_hp = working_hp }
end

return PlayerStatus
