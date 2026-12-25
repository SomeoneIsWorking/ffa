local FullPack = require("love.game.full_pack")
local GearUpgrade = require("love.game.gear_upgrade")

local Runner = {}
Runner.__index = Runner
Runner.IDLE, Runner.RUNNING, Runner.WAITING_MESSAGE, Runner.WAITING_CONVERSION =
    "idle", "running", "waiting_message", "waiting_conversion"
Runner.COMPLETED, Runner.FAILED = "completed", "failed"

local function failure(message)
    return { ok = false, error = message }
end

function Runner.new(decoded, effects, random_state)
    local self = setmetatable({ programs = {}, effects = effects, random_state = random_state,
        frames = {}, state = Runner.IDLE, pending = {}, last_event = {}, error = "" }, Runner)
    local valid = Runner.validate(decoded)
    if not valid.ok then self.error = valid.error; return self end
    self.programs = decoded.programs
    if not effects or not effects.execute then self.error = "chest runner requires a script effect owner" end
    if not random_state or not random_state.next_byte then self.error = "chest runner requires the FFA random owner" end
    return self
end

function Runner.validate(decoded)
    if type(decoded) ~= "table" or type(decoded.programs) ~= "table" then
        return failure("chest runner requires decoded programs")
    end
    for script_index, program in pairs(decoded.programs) do
        if type(script_index) ~= "number" or type(program) ~= "table"
            or type(program.instructions) ~= "table" or #program.instructions == 0
            or program.instructions[#program.instructions].op ~= "end" then
            return failure("chest runner received a malformed program")
        end
        for instruction_index, instruction in ipairs(program.instructions) do
            if type(instruction) ~= "table" or type(instruction.op) ~= "string" then
                return failure(string.format("chest program %04x instruction %d is malformed", script_index, instruction_index - 1))
            end
            if (instruction.op == "if_flags" or instruction.op == "else")
                and (type(instruction.target) ~= "number" or instruction.target < 1
                    or instruction.target > #program.instructions) then
                return failure(string.format("chest program %04x instruction %d has an invalid branch", script_index, instruction_index - 1))
            end
            if instruction.op == "call" and type(instruction.target_script_index) ~= "number" then
                return failure("chest call has no target script")
            end
        end
    end
    return { ok = true }
end

function Runner:start(script_index)
    if self.error ~= "" then return failure(self.error) end
    if self.state == Runner.RUNNING or self.state == Runner.WAITING_MESSAGE
        or self.state == Runner.WAITING_CONVERSION then
        return failure("cannot start a chest script while another is active")
    end
    if not self.programs[script_index] then return failure(string.format("chest script %04x is unavailable", script_index)) end
    self.frames, self.pending, self.last_event, self.error = {{ script_index = script_index, instruction = 1 }}, {}, {}, ""
    self.state, self.replaces = Runner.RUNNING, nil
    return self:_snapshot(true)
end

function Runner:tick()
    if self.state == Runner.IDLE then return failure("cannot tick a chest script before start") end
    if self.state == Runner.WAITING_MESSAGE or self.state == Runner.WAITING_CONVERSION then return self:_snapshot(true) end
    if self.state == Runner.COMPLETED or self.state == Runner.FAILED then return self:_snapshot(self.state == Runner.COMPLETED) end
    local frame_index = #self.frames
    local frame = self.frames[frame_index]
    local program = self.programs[frame.script_index]
    local instruction = program.instructions[frame.instruction]
    if not instruction then return self:_fail("chest program left its instruction range") end
    self.last_event = { script_index = frame.script_index, instruction = frame.instruction - 1, op = instruction.op }
    local op = instruction.op
    if op == "end" then
        self.frames[frame_index] = nil
        if #self.frames == 0 then self.state = Runner.COMPLETED end
    elseif op == "else" then
        frame.instruction = instruction.target
    elseif op == "if_flags" then
        local result = self.effects:execute({ op = "if_flags", conditions = instruction.conditions })
        if not result.ok then return self:_fail("chest condition failed: " .. result.error) end
        frame.instruction = result.matched and frame.instruction + 1 or instruction.target
        self.last_event.matched = result.matched
    elseif op == "call" then
        if not self.programs[instruction.target_script_index] then return self:_fail("chest call target is unavailable") end
        frame.instruction = frame.instruction + 1
        self.frames[#self.frames + 1] = { script_index = instruction.target_script_index, instruction = 1 }
        self.last_event.target_script_index = instruction.target_script_index
    elseif op == "random" then
        local value = self.random_state:next_byte()
        if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > 0xFF then return self:_fail("chest RNG did not return a byte") end
        local result = self.effects:execute({ op = "set_rng_bits", value = value % 4 })
        if not result.ok then return self:_fail("chest RNG flag update failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.value, self.last_event.bits = value, value % 4
    elseif op == "give_item" or op == "give_equipment" or op == "set_flag" then
        local command = { op = op, table_index = instruction.operand }
        if op == "set_flag" then command.index, command.table_index = instruction.operand, nil end
        local result = self.effects:execute(command)
        if not result.ok then return self:_fail("chest " .. op .. " failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
        self.replaces = GearUpgrade.message(result) or self.replaces
        local notice = FullPack.message(result)
        if notice then self.pending, self.state = notice, Runner.WAITING_MESSAGE end
    elseif op == "sound_effect" then
        local result = self.effects:execute({ op = op, request = instruction.operand })
        if not result.ok then return self:_fail("chest sound effect failed: " .. result.error) end
        frame.instruction = frame.instruction + 1
        self.last_event.effect = result
        self.last_event.sound_effect = instruction.operand
    elseif op == "message" then
        frame.instruction = frame.instruction + 1
        self.pending = { kind = "message", bytes = instruction.bytes, source = instruction.text_source }
        self.state = Runner.WAITING_MESSAGE
    elseif op == "change_into_empty_chest" then
        frame.instruction = frame.instruction + 1
        self.pending = { kind = "change_into_empty_chest" }
        self.state = Runner.WAITING_CONVERSION
    else
        return self:_fail("chest script uses unsupported operation '" .. tostring(op) .. "'")
    end
    return self:_snapshot(true)
end

function Runner:acknowledge_message()
    if self.state ~= Runner.WAITING_MESSAGE then return failure("no chest message is awaiting acknowledgement") end
    -- After "Found ...!" a second window names what the new gear takes the place of.
    if self.replaces then
        self.pending, self.replaces = self.replaces, nil
        return self:_snapshot(true)
    end
    self.pending, self.state = {}, Runner.RUNNING
    return self:_snapshot(true)
end

function Runner:confirm_chest_conversion()
    if self.state ~= Runner.WAITING_CONVERSION then return failure("no chest conversion is awaiting confirmation") end
    self.pending, self.state = {}, Runner.RUNNING
    return self:_snapshot(true)
end

function Runner:is_active()
    return self.state == Runner.RUNNING or self.state == Runner.WAITING_MESSAGE or self.state == Runner.WAITING_CONVERSION
end

function Runner:_fail(message)
    self.state, self.error = Runner.FAILED, message
    return self:_snapshot(false)
end

function Runner:_snapshot(ok)
    local result = { ok = ok, state = self.state, active = self:is_active(), call_depth = #self.frames }
    if #self.frames > 0 then result.script_index = self.frames[#self.frames].script_index end
    if next(self.pending) then result.pending = self.pending end
    if next(self.last_event) then result.last_event = self.last_event end
    if self.error ~= "" then result.error = self.error end
    return result
end

return Runner
