local Program = require("love.assets.room_story_program")

local Runner = {}
Runner.__index = Runner
Runner.IDLE, Runner.RUNNING, Runner.WAITING_MESSAGE, Runner.WAITING_DELAY =
    "idle", "running", "waiting_message", "waiting_delay"
Runner.WAITING_PLAYER_STEP = "waiting_player_step"
Runner.WAITING_VISUAL_EFFECT = "waiting_visual_effect"
Runner.COMPLETED, Runner.FAILED = "completed", "failed"

local function failure(message)
    return { ok = false, error = message }
end

local function valid_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function source_key(source)
    return type(source) == "table" and source.rom_offset
end

function Runner.new(programs, effects)
    local self = setmetatable({ programs = programs or {}, effects = effects, indices = {}, frames = {},
        trigger = {}, state = Runner.IDLE, pending = {}, last_event = {}, error = "" }, Runner)
    if type(programs) ~= "table" then
        self.error = "room story runner requires a decoded program set"
        return self
    end
    for key, program in pairs(programs) do
        if type(key) ~= "number" then
            self.error = "room story program keys must be source offsets"
            return self
        end
        local valid = Program.validate(program)
        if not valid.ok then
            self.error = valid.error
            return self
        end
        local instruction_indices = {}
        for index, instruction in ipairs(program.instructions) do
            instruction_indices[instruction.at] = index
        end
        self.indices[key] = instruction_indices
    end
    if not effects or type(effects.execute) ~= "function" then
        self.error = "room story runner requires a script effect owner"
    end
    return self
end

function Runner:start(source, trigger)
    if self.error ~= "" then return failure(self.error) end
    if self:is_active() then return failure("cannot start a room story while another is active") end
    local key = source_key(source)
    if type(key) ~= "number" then return failure("room story source is missing its ROM offset") end
    if not self.programs[key] then return failure("room story source has no executable decoded program") end
    if type(trigger) ~= "table" or not valid_byte(trigger.collision_flags)
        or not valid_byte(trigger.player_facing) then
        return failure("room story trigger requires collision and facing bytes")
    end
    self.frames, self.trigger, self.pending, self.last_event, self.error =
        { { source_key = key, instruction = 1 } }, trigger, {}, {}, ""
    self.state = Runner.RUNNING
    return self:_snapshot(true)
end

function Runner:tick()
    if self.state == Runner.IDLE then return failure("cannot tick a room story before start") end
    if self.state == Runner.WAITING_MESSAGE or self.state == Runner.WAITING_DELAY
        or self.state == Runner.WAITING_PLAYER_STEP or self.state == Runner.WAITING_VISUAL_EFFECT then
        if self.state == Runner.WAITING_DELAY then
            self.delay_remaining = self.delay_remaining - 1
            if self.delay_remaining <= 0 then
                self.delay_remaining, self.state = 0, Runner.RUNNING
            end
        elseif self.state == Runner.WAITING_PLAYER_STEP then
            if type(self.effects.tick_player_step) ~= "function" then
                return self:_fail("room story player step has no movement owner")
            end
            local result = self.effects:tick_player_step()
            if not result.ok then return self:_fail("room story player step failed: " .. result.error) end
            self.last_event.effect = result
            if result.complete then
                self.pending, self.state = {}, Runner.RUNNING
            end
        elseif self.state == Runner.WAITING_VISUAL_EFFECT then
            if type(self.effects.tick_visual_effect) ~= "function" then
                return self:_fail("room story visual effect has no presentation owner")
            end
            local result = self.effects:tick_visual_effect()
            if not result.ok then return self:_fail("room story visual effect failed: " .. result.error) end
            self.last_event.effect = result
            if result.complete then
                self.pending, self.state = {}, Runner.RUNNING
            end
        end
        return self:_snapshot(true)
    end
    if self.state == Runner.COMPLETED or self.state == Runner.FAILED then
        return self:_snapshot(self.state == Runner.COMPLETED)
    end
    local frame_index = #self.frames
    local frame = self.frames[frame_index]
    local program = self.programs[frame.source_key]
    local instruction = program and program.instructions[frame.instruction]
    if not instruction then
        return self:_fail(string.format("room story source $%x reached an unported boundary", frame.source_key))
    end
    self.last_event = { source_key = frame.source_key, instruction = instruction.at, op = instruction.op }
    if instruction.op == "end" then
        self.frames[frame_index] = nil
        if #self.frames == 0 then self.state = Runner.COMPLETED end
    elseif instruction.op == "else" then
        local jumped = self:_jump(frame, frame.source_key, instruction.jump)
        if not jumped then return self:_fail("room story else target is unavailable") end
    elseif instruction.op == "if_flags" then
        local result = self.effects:execute({ op = "if_flags", conditions = instruction.conditions })
        if not result.ok then return self:_fail("room story flag condition failed: " .. result.error) end
        local target = result.matched and instruction.next or instruction.jump
        if not self:_advance_to(frame, frame.source_key, target) then
            return self:_fail("room story flag branch target is unavailable")
        end
        self.last_event.matched = result.matched
    elseif instruction.op == "if_triggered_on" or instruction.op == "if_triggered_off" then
        local matches = self:_trigger_matches(instruction)
        local target = matches and instruction.next or instruction.jump
        if not self:_advance_to(frame, frame.source_key, target) then
            return self:_fail("room story trigger branch target is unavailable")
        end
        self.last_event.matched = matches
    elseif instruction.op == "call" then
        local target_key = source_key(instruction.target_source)
        if not self.programs[target_key] then return self:_fail("room story call target is unavailable") end
        frame.instruction = frame.instruction + 1
        self.frames[#self.frames + 1] = { source_key = target_key, instruction = 1 }
        self.last_event.target_source = target_key
    elseif instruction.op == "message" then
        frame.instruction = frame.instruction + 1
        self.pending = { kind = "message", bytes = instruction.bytes, source = instruction.text_source }
        self.state = Runner.WAITING_MESSAGE
    elseif instruction.op == "delay" then
        frame.instruction = frame.instruction + 1
        self.delay_remaining = instruction.operand == 0 and 0x10000 or instruction.operand
        self.state = Runner.WAITING_DELAY
        self.last_event.duration = instruction.operand
    elseif instruction.op == "set_flag" or instruction.op == "clear_flag" then
        local result = self.effects:execute({ op = instruction.op, index = instruction.operand })
        if not result.ok then return self:_fail("room story " .. instruction.op .. " failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
    elseif instruction.op == "clear_status" then
        local result = self.effects:execute({ op = "clear_status", mask = instruction.operand })
        if not result.ok then return self:_fail("room story status clear failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
    elseif instruction.op == "set_music" then
        local result = self.effects:execute({ op = "set_music", request = instruction.operand })
        if not result.ok then return self:_fail("room story music request failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
    elseif instruction.op == "sound_effect" then
        local result = self.effects:execute({ op = instruction.op, request = instruction.operand })
        if not result.ok then return self:_fail("room story sound effect failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
        self.last_event.sound_effect = instruction.operand
    elseif instruction.op == "set_room_tile" then
        local result = self.effects:execute({ op = instruction.op, tile = instruction.tile,
            x = instruction.x, y = instruction.y })
        if not result.ok then return self:_fail("room story room tile failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
    elseif instruction.op == "player_step" then
        local result = self.effects:execute({ op = instruction.op })
        if not result.ok then return self:_fail("room story player step failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
        if not result.complete then
            self.pending = { kind = "player_step" }
            self.state = Runner.WAITING_PLAYER_STEP
        end
    elseif instruction.op == "player_on_chocobo" or instruction.op == "player_on_chocobot" then
        local result = self.effects:execute({ op = instruction.op })
        if not result.ok then return self:_fail("room story player-form operation failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
    elseif instruction.op == "fade_to_black" or instruction.op == "flash_screen"
        or instruction.op == "shake_screen" then
        local result = self.effects:execute({ op = instruction.op })
        if not result.ok then return self:_fail("room story visual effect failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
        if not result.complete then
            self.pending = { kind = instruction.op }
            self.state = Runner.WAITING_VISUAL_EFFECT
        end
    elseif instruction.op == "set_npc_types" or instruction.op == "spawn_npc" then
        local command = { op = instruction.op }
        if instruction.op == "set_npc_types" then
            command.table_index = instruction.operand
        else
            command.column = instruction.operand
        end
        local result = self.effects:execute(command)
        if not result.ok then
            return self:_fail("room story " .. instruction.op .. " failed: " .. result.error)
        end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
    else
        return self:_fail("room story uses unsupported operation '" .. tostring(instruction.op) .. "'")
    end
    return self:_snapshot(true)
end

function Runner:acknowledge_message()
    if self.state ~= Runner.WAITING_MESSAGE then
        return failure("no room story message is awaiting acknowledgement")
    end
    self.pending, self.state = {}, Runner.RUNNING
    return self:_snapshot(true)
end

function Runner:is_active()
    return self.state == Runner.RUNNING or self.state == Runner.WAITING_MESSAGE
        or self.state == Runner.WAITING_DELAY or self.state == Runner.WAITING_PLAYER_STEP
        or self.state == Runner.WAITING_VISUAL_EFFECT
end

function Runner:_trigger_matches(instruction)
    local facing_matches = instruction.op == "if_triggered_on"
        and self.trigger.player_facing < 0x80
        or instruction.op == "if_triggered_off" and self.trigger.player_facing >= 0x80
    if not facing_matches then return false end
    for _, collision_flags in ipairs(instruction.conditions) do
        if collision_flags == self.trigger.collision_flags then return true end
    end
    return false
end

function Runner:_advance_to(frame, key, target)
    local index = self.indices[key] and self.indices[key][target]
    if not index then return false end
    frame.instruction = index
    return true
end

function Runner:_jump(frame, key, target)
    return self:_advance_to(frame, key, target)
end

function Runner:_fail(message)
    self.state, self.error = Runner.FAILED, message
    return self:_snapshot(false)
end

function Runner:_snapshot(ok)
    local result = { ok = ok, state = self.state, active = self:is_active(), call_depth = #self.frames }
    if #self.frames > 0 then
        result.source_key, result.instruction = self.frames[#self.frames].source_key, self.frames[#self.frames].instruction
    end
    if next(self.pending) then result.pending = self.pending end
    if next(self.last_event) then result.last_event = self.last_event end
    if self.state == Runner.WAITING_DELAY then result.delay_remaining = self.delay_remaining end
    if self.error ~= "" then result.error = self.error end
    return result
end

return Runner
