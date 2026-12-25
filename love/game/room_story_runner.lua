local FullPack = require("love.game.full_pack")
local GearUpgrade = require("love.game.gear_upgrade")
local Program = require("love.assets.room_story_program")

local Runner = {}
Runner.__index = Runner
Runner.IDLE, Runner.RUNNING, Runner.WAITING_MESSAGE, Runner.WAITING_DELAY =
    "idle", "running", "waiting_message", "waiting_delay"
Runner.WAITING_PLAYER_STEP = "waiting_player_step"
Runner.WAITING_VISUAL_EFFECT = "waiting_visual_effect"
Runner.WAITING_SPECIAL_EFFECT = "waiting_special_effect"
Runner.WAITING_ROOM_LOAD = "waiting_room_load"
Runner.WAITING_SHOP = "waiting_shop"
Runner.WAITING_HOST = "waiting_host"
Runner.COMPLETED, Runner.FAILED = "completed", "failed"

-- The waits an effect owner ends: each tick asks the owner once and resumes when it reports complete.
local OWNER_WAITS = {
    [Runner.WAITING_PLAYER_STEP] = { tick = "tick_player_step", label = "player step",
        owner = "movement owner" },
    [Runner.WAITING_VISUAL_EFFECT] = { tick = "tick_visual_effect", label = "visual effect",
        owner = "presentation owner" },
    [Runner.WAITING_SPECIAL_EFFECT] = { tick = "tick_special_effect", label = "special effect",
        owner = "attack-table owner" },
    [Runner.WAITING_HOST] = { tick = "tick_host", label = "host operation", owner = "host-operation owner" },
    [Runner.WAITING_ROOM_LOAD] = { tick = "tick_room_load", label = "room load",
        owner = "room-load owner" },
}
-- scriptOpCodeHalt (bank00 $3A9B) decrements the script pointer back onto its own opcode byte and
-- fetches that byte again, so the guest re-enters the halt forever and the game stays in
-- wMainGameState $10. This is the state that models it: the script never completes and the session
-- keeps holding the room.
Runner.HALTED = "halted"

local function failure(message)
    return { ok = false, error = message }
end

local function valid_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function source_key(source)
    return type(source) == "table" and source.rom_offset
end

-- Every ported operation, one transition each. `runner` is the interpreter, `frame` the live call
-- frame the instruction belongs to, and `instruction` the decoded row. A transition returns nil when
-- the instruction is consumed, or `false, message` when it could not be performed; there is no third
-- outcome, because a transition that consumes nothing and reports nothing is the silent no-op this
-- interpreter must not contain.
local TRANSITIONS = {}

-- `end` and `else` are Lua keywords, so those two decoded names reach this table by a bracketed key.
TRANSITIONS["end"] = function(runner, frame)
    -- scriptOpCodeEND (bank00 $3297) pops the script stack when one is left. A sLOOP frame holds a
    -- repeat count, and $32E3 decrements it before deciding: at zero the loop is over and the script
    -- reads on after this sEND ($32EF), otherwise the saved body pointer is restored and the body runs again.
    local loop = frame.loops and table.remove(frame.loops)
    if loop then
        loop.remaining = loop.remaining - 1
        if loop.remaining > 0 then
            frame.loops[#frame.loops + 1] = loop
            frame.instruction = loop.body
        else
            frame.instruction = frame.instruction + 1
        end
        return nil
    end
    runner.frames[#runner.frames] = nil
    if #runner.frames == 0 then runner.state = Runner.COMPLETED end
    return nil
end

TRANSITIONS["else"] = function(runner, frame, instruction)
    if not runner:_advance_to(frame, frame.source_key, instruction.jump) then
        return false, "room story else target is unavailable"
    end
    return nil
end

-- scriptOpCodeIfFlags ($3370), IfEquiped ($3390) and IfInventory ($33B0) share one branch: every
-- listed condition must hold to run the body, otherwise the distance byte skips it.
local function branch_on_conditions(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op, conditions = instruction.conditions })
    if not result.ok then return false, "room story " .. instruction.op .. " condition failed: " .. result.error end
    local target = result.matched and instruction.next or instruction.jump
    if not runner:_advance_to(frame, frame.source_key, target) then
        return false, "room story flag branch target is unavailable"
    end
    runner.last_event.matched = result.matched
    return nil
end

TRANSITIONS.if_flags = branch_on_conditions
TRANSITIONS.if_equipped = branch_on_conditions
TRANSITIONS.if_inventory = branch_on_conditions

-- scriptOpCodeIfTriggeredOnBy ($344E) and scriptOpCodeIfTriggeredOffBy ($345B) are one branch with
-- the facing test inverted: a match falls through to the byte after the condition list and a miss
-- executes the distance byte that follows it, which is why `jump` is the distance target.
local function branch_on_trigger(runner, frame, instruction)
    local matches = runner:_trigger_matches(instruction)
    local target = matches and instruction.next or instruction.jump
    if not runner:_advance_to(frame, frame.source_key, target) then
        return false, "room story trigger branch target is unavailable"
    end
    runner.last_event.matched = matches
    return nil
end

TRANSITIONS.if_triggered_on = branch_on_trigger
TRANSITIONS.if_triggered_off = branch_on_trigger

function TRANSITIONS.call(runner, frame, instruction)
    local target_key = source_key(instruction.target_source)
    if not runner.programs[target_key] then return false, "room story call target is unavailable" end
    frame.instruction = frame.instruction + 1
    runner.frames[#runner.frames + 1] = { source_key = target_key, instruction = 1 }
    runner.last_event.target_source = target_key
    return nil
end

function TRANSITIONS.loop(_, frame, instruction)
    -- scriptOpCodeLoop pushes (count, body pointer) and falls straight into the body. `body` is the
    -- instruction index the byte stream lands on after the two operand bytes.
    frame.loops = frame.loops or {}
    frame.loops[#frame.loops + 1] = { body = frame.instruction + 1, remaining = instruction.operand }
    frame.instruction = frame.instruction + 1
    return nil
end

-- scriptOpCodeMsg opens the dialog window and does not fetch the next instruction until the text is
-- acknowledged, so this transition parks the runner rather than advancing past the message.
function TRANSITIONS.message(runner, frame, instruction)
    frame.instruction = frame.instruction + 1
    runner.pending = { kind = "message", bytes = instruction.bytes, source = instruction.text_source }
    runner.state = Runner.WAITING_MESSAGE
    return nil
end

-- scriptOpCodeOpenShop (bank00 $3C97) opens the vendor window and the script resumes at the next
-- instruction only when the window returns to it (scriptResumeAfterWindow $3CD1).
function TRANSITIONS.open_shop(runner, frame, instruction)
    frame.instruction = frame.instruction + 1
    runner.pending = { kind = "shop", vendor = instruction.operand }
    runner.state = Runner.WAITING_SHOP
    return nil
end

function TRANSITIONS.delay(runner, frame, instruction)
    frame.instruction = frame.instruction + 1
    -- scriptOpCodeDelay (bank00 $3bf9) loads the operand as a sixteen-bit tick count and hands it to
    -- a timer; a zero operand is a timer that expires on the frame it is checked. The session's
    -- tick is the host's frame, so the operand counts ticks one for one.
    runner.delay_remaining = instruction.operand
    runner.state = Runner.WAITING_DELAY
    runner.last_event.duration = instruction.operand
    return nil
end

-- scriptOpCodeHalt (bank00 $3a9b) steps the script pointer back onto its own opcode byte and fetches
-- that byte again, so the guest re-enters the halt forever.
function TRANSITIONS.halt(runner)
    runner.state = Runner.HALTED
    return nil
end

-- The NPC script-movement families, all of them one transition. Every handler in the eight blocks is
-- `call checkForFollower / add A, row / ld C, A / ld A, behavior / call scriptObjectBehaviorMove`, so
-- what reaches the effect owner is the row number and the action byte, both decoded from the
-- handler's own constants, and what comes back is one decision: objectBehaviorMove's Z flag.
--
-- scriptObjectBehaviorMove returns through `ret NZ` ($287e) when it could not queue, so the guest
-- fetches nothing and the SAME opcode runs again next frame -- that is how a script's second movement
-- waits for its first one to finish rather than overriding it. This transition reads the flag
-- directly: advance only when the guest would, and otherwise leave the frame on the instruction so the
-- next tick re-runs it. A movement the effect owner cannot perform returns `ok = false`, which fails
-- the script by name; nothing here reports a movement that did not happen.
local function npc_movement(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op, npc = instruction.npc,
        behavior = instruction.behavior, follower = instruction.follower, x = instruction.x, y = instruction.y })
    if not result.ok then
        return false, "room story " .. instruction.op .. " failed: " .. result.error
    end
    runner.last_event.effect = result
    if result.queued then
        frame.instruction = frame.instruction + 1
    end
    return nil
end

for _, operation in ipairs({
    "npc_step_forward", "npc_step_backward", "npc_face_right", "npc_face_left", "npc_face_up",
    "npc_face_down", "npc_walk_speed_4", "npc_walk_speed_default", "npc_delete", "npc_set_position",
}) do
    TRANSITIONS[operation] = npc_movement
end

-- scriptOpCodeAltNOP (bank00 $3A01) and scriptOpCodeNOP (bank00 $3F01) are both exactly "fetch the
-- next instruction": no effect, no operand. Reaching either must advance, because the guest's own
-- dispatch table treats them as operations rather than as gaps in the script.
local function advance_without_effect(_, frame)
    frame.instruction = frame.instruction + 1
    return nil
end

TRANSITIONS.alt_nop = advance_without_effect
TRANSITIONS.nop = advance_without_effect

-- One effect per operand instruction. `command` is what the effect owner receives; the runner owns
-- no policy beyond which effect an operation names, so money saturation, inventory capacity flags
-- and status durations stay in the owners that already hold them.
local function effect_op(command_for)
    return function(runner, frame, instruction)
        local result = runner.effects:execute(command_for(instruction))
        if not result.ok then
            return false, "room story " .. instruction.op .. " failed: " .. result.error
        end
        frame.instruction = frame.instruction + 1
        runner.last_event.effect = result
        return nil
    end
end

TRANSITIONS.clear_room_history = effect_op(function()
    return { op = "clear_room_history" }
end)
TRANSITIONS.set_flag = effect_op(function(instruction)
    return { op = "set_flag", index = instruction.operand }
end)
TRANSITIONS.clear_flag = effect_op(function(instruction)
    return { op = "clear_flag", index = instruction.operand }
end)
TRANSITIONS.clear_status = effect_op(function(instruction)
    return { op = "clear_status", mask = instruction.operand }
end)
TRANSITIONS.give_status = effect_op(function(instruction)
    return { op = "give_status", mask = instruction.operand }
end)
TRANSITIONS.set_location_flags = effect_op(function(instruction)
    return { op = "set_location_flags", value = instruction.operand }
end)
-- openDoor 00:235B and closeDoor 00:22FE with each handler's fixed direction (E=1, W=2, N=4, S=8).
for direction, mask in pairs({ east = 0x01, west = 0x02, north = 0x04, south = 0x08 }) do
    TRANSITIONS["open_" .. direction .. "_door"] = effect_op(function()
        return { op = "door", direction = mask, open = true }
    end)
    TRANSITIONS["close_" .. direction .. "_door"] = effect_op(function()
        return { op = "door", direction = mask, open = false }
    end)
end
TRANSITIONS.rng = effect_op(function() return { op = "rng" } end)
TRANSITIONS.full_heal = effect_op(function() return { op = "full_heal" } end)
TRANSITIONS.full_mana = effect_op(function() return { op = "full_mana" } end)
TRANSITIONS.give_xp = effect_op(function(instruction)
    return { op = "give_xp", amount = instruction.operand }
end)
TRANSITIONS.give_money = effect_op(function(instruction)
    return { op = "give_money", amount = instruction.operand }
end)
TRANSITIONS.take_money = effect_op(function(instruction)
    return { op = "take_money", amount = instruction.operand }
end)
for _, reward in ipairs({ "item", "magic", "equipment" }) do
    local give = effect_op(function(instruction) return { op = "give_" .. reward, table_index = instruction.operand } end)
    TRANSITIONS["give_" .. reward] = function(runner, frame, instruction)
        local failed, problem = give(runner, frame, instruction)
        runner.replaces = failed == nil and GearUpgrade.message(runner.last_event.effect) or runner.replaces
        local notice = failed == nil and FullPack.message(runner.last_event.effect)
        if notice then runner.pending, runner.state = notice, Runner.WAITING_MESSAGE end
        return failed, problem
    end
    TRANSITIONS["remove_" .. reward] = effect_op(function(instruction)
        return { op = "remove_" .. reward, table_index = instruction.operand }
    end)
end
TRANSITIONS.set_music = effect_op(function(instruction)
    return { op = "set_music", request = instruction.operand }
end)

-- The sound effect keeps its request on the event as well as on the effect result: the probe and the
-- audio session tests both read `last_event.sound_effect` to prove which request the script made.
local function sound_effect(runner, frame, instruction)
    local result = runner.effects:execute({ op = "sound_effect", request = instruction.operand })
    if not result.ok then
        return false, "room story sound_effect failed: " .. result.error
    end
    frame.instruction = frame.instruction + 1
    runner.last_event.effect = result
    runner.last_event.sound_effect = instruction.operand
    return nil
end

TRANSITIONS.sound_effect = sound_effect

TRANSITIONS.set_room_tile = effect_op(function(instruction)
    return { op = "set_room_tile", tile = instruction.tile, x = instruction.x, y = instruction.y }
end)
TRANSITIONS.set_npc_types = effect_op(function(instruction)
    return { op = "set_npc_types", table_index = instruction.operand }
end)
TRANSITIONS.spawn_npc = effect_op(function(instruction)
    return { op = "spawn_npc", column = instruction.operand }
end)

function TRANSITIONS.player_on_chocobo(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op })
    if not result.ok then return false, "room story player-form operation failed: " .. result.error end
    frame.instruction = frame.instruction + 1
    runner.last_event.effect = result
    return nil
end

TRANSITIONS.player_on_chocobot = TRANSITIONS.player_on_chocobo

function TRANSITIONS.player_step(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op })
    if not result.ok then return false, "room story player step failed: " .. result.error end
    frame.instruction = frame.instruction + 1
    runner.last_event.effect = result
    if not result.complete then
        runner.pending = { kind = "player_step" }
        runner.state = Runner.WAITING_PLAYER_STEP
    end
    return nil
end

-- The three screen transitions all hand their operand-free request to the presentation owner and
-- wait for it to report completion, exactly as the source's own frame counter does.
local function visual_effect(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op })
    if not result.ok then return false, "room story visual effect failed: " .. result.error end
    frame.instruction = frame.instruction + 1
    runner.last_event.effect = result
    if not result.complete then
        runner.pending = { kind = instruction.op }
        runner.state = Runner.WAITING_VISUAL_EFFECT
    end
    return nil
end

TRANSITIONS.fade_to_black = visual_effect
TRANSITIONS.fade_to_normal = visual_effect
TRANSITIONS.flash_screen = visual_effect
TRANSITIONS.shake_screen = visual_effect

-- scriptOpCodeCreateEffect (bank00 $0eb2): specialEffectInit never fetches the next instruction, so
-- the script always parks here; the effect owner reports completion on its first zero-survivor pass.
function TRANSITIONS.special_effect(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op, effect = instruction.effect,
        x = instruction.x, y = instruction.y })
    if not result.ok then return false, "room story special effect failed: " .. result.error end
    frame.instruction = frame.instruction + 1
    runner.last_event.effect = result
    runner.pending = { kind = instruction.op }
    runner.state = Runner.WAITING_SPECIAL_EFFECT
    return nil
end

-- scriptOpCodeLoadRoom (bank00 $11B7) and scriptOpCodeLoadRoomInstant ($11CE) run one bank01 sequence
-- step per frame and fetch the instruction after their four operands once LoadMapEnd clears the counter.
local function room_load(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op, map = instruction.map,
        room_x = instruction.room_x, room_y = instruction.room_y, tile_x = instruction.tile_x,
        tile_y = instruction.tile_y })
    if not result.ok then return false, "room story room load failed: " .. result.error end
    frame.instruction = frame.instruction + 1
    runner.last_event.effect = result
    if not result.complete then
        runner.pending = { kind = instruction.op }
        runner.state = Runner.WAITING_ROOM_LOAD
    end
    return nil
end

TRANSITIONS.load_room = room_load
TRANSITIONS.load_room_instant = room_load

-- scriptOpCodeRunRoomScript (bank00 $0E73) -> runRoomScript $24D4 -> runSubScriptFromScriptByIndex
-- $3213: the current room's entry script N becomes a call frame (stack kind 2, as sCALL) returning to
-- the byte after $EC. It enters at runScriptFromScriptByIndex $31C7, past runScriptByIndex's busy drop
-- and its trigger and facing stores, so the sub-script keeps this script's trigger. The effect owner
-- runs the setup prefix and answers the story its control flow reaches, or none.
local function run_room_script(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op })
    if not result.ok then return false, "room story " .. instruction.op .. " failed: " .. result.error end
    frame.instruction = frame.instruction + 1
    runner.last_event.effect = result
    if result.story then
        local added = runner:_add_programs(result.story.programs)
        if added then return false, "room story run_room_script failed: " .. added end
        local target_key = source_key(result.story.source)
        if not runner.programs[target_key] then return false, "room story room-script entry is unavailable" end
        runner.frames[#runner.frames + 1] = { source_key = target_key, instruction = 1 }
        runner.last_event.target_source = target_key
    end
    return nil
end

TRANSITIONS.run_room_script = run_room_script
-- $ED runRoomExitScript 00:24F9 and $EE runRoomAllKilledScript: scripts N+1 and N+2 the same way.
TRANSITIONS.run_exit_script = run_room_script
TRANSITIONS.run_all_killed_script = run_room_script

-- Every operation the host performs whole (love/app/story_operations.lua). `retry` is a handler that
-- returned without fetching, so the same opcode runs again next frame; `complete == false` is one that
-- counts frames, and its owner reports the frame it fetches on.
local function host_operation(runner, frame, instruction)
    local result = runner.effects:execute({ op = instruction.op, operand = instruction.operand, x = instruction.x,
        y = instruction.y, script_index = instruction.script_index })
    if not result.ok then return false, "room story " .. instruction.op .. " failed: " .. result.error end
    runner.last_event.effect = result
    if result.retry then return nil end
    frame.instruction = frame.instruction + 1
    if result.complete == false then
        runner.pending = { kind = instruction.op }
        runner.state = Runner.WAITING_HOST
    end
    return nil
end

for name in pairs(Program.HOST_OPERATIONS) do TRANSITIONS[name] = host_operation end

-- The nine NPC script-movement operations ($10-$1B, $20-$2B ... $70-$7B and $90-$9B, less the tenth,
-- set-position, which refuses). Each is the guest's `checkForFollower / add A, row / ld C, A / ld A,
-- action / call scriptObjectBehaviorMove`, so the operation names the handler's action byte and the
-- row its handler adds; the row's follower and queue semantics belong to the movement owner.
--
-- The advance decision is the owner's, because it is the guest's: scriptObjectBehaviorMove ($2879)
-- calls getNextScriptInstruction only when bank03 objectBehaviorMove ($4B70) returns Z set. A record
-- that is already moving returns with Z clear, so the pointer stays where it was and this same
-- opcode runs again next frame -- the script waits for the running move, then issues its own. Leaving
-- the instruction in place is that wait; advancing on the owner's word and nothing else is the guest's
-- branch, not a timer this runner invented.
function Runner.new(programs, effects)
    local self = setmetatable({ programs = {}, effects = effects, indices = {}, frames = {},
        trigger = {}, state = Runner.IDLE, pending = {}, last_event = {}, error = "" }, Runner)
    if type(programs) ~= "table" then
        self.error = "room story runner requires a decoded program set"
        return self
    end
    self.error = self:_add_programs(programs) or ""
    if self.error == "" and (not effects or type(effects.execute) ~= "function") then
        self.error = "room story runner requires a script effect owner"
    end
    return self
end

-- Validates and indexes a decoded program set into the runner's own table (a decoded set is shared by
-- its room record, so it is never written). Answers an error message, or nil.
function Runner:_add_programs(programs)
    for key, program in pairs(programs) do
        if type(key) ~= "number" then return "room story program keys must be source offsets" end
        local valid = Program.validate(program)
        if not valid.ok then return valid.error end
        if TRANSITIONS[program.instructions[1].op] == nil then
            return "room story runner has no transition for operation '" .. tostring(program.instructions[1].op) .. "'"
        end
        local instruction_indices = {}
        for index, instruction in ipairs(program.instructions) do
            if TRANSITIONS[instruction.op] == nil then
                return "room story runner has no transition for operation '"
                    .. tostring(instruction.op) .. "' at $" .. string.format("%x", instruction.at)
            end
            instruction_indices[instruction.at] = index
        end
        self.programs[key], self.indices[key] = program, instruction_indices
    end
    return nil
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
    -- runScriptByIndex 00:31B8 sets the direction script flags from A before the first instruction.
    local flagged = self.effects:execute({ op = "set_direction_flags", facing = trigger.player_facing })
    if not flagged.ok then return failure("room story direction flags failed: " .. flagged.error) end
    self.frames, self.trigger, self.pending, self.last_event, self.error =
        { { source_key = key, instruction = 1 } }, trigger, {}, {}, ""
    self.state, self.replaces = Runner.RUNNING, nil
    return self:_snapshot(true)
end

function Runner:tick()
    if self.state == Runner.IDLE then return failure("cannot tick a room story before start") end
    if self.state == Runner.HALTED then return self:_snapshot(true) end
    if self.state == Runner.WAITING_DELAY then
        self.delay_remaining = self.delay_remaining - 1
        if self.delay_remaining <= 0 then
            self.delay_remaining, self.state = 0, Runner.RUNNING
        end
        return self:_snapshot(true)
    end
    if self.state == Runner.WAITING_MESSAGE or self.state == Runner.WAITING_SHOP then return self:_snapshot(true) end
    local wait = OWNER_WAITS[self.state]
    if wait then
        if type(self.effects[wait.tick]) ~= "function" then
            return self:_fail("room story " .. wait.label .. " has no " .. wait.owner)
        end
        local result = self.effects[wait.tick](self.effects)
        if not result.ok then return self:_fail("room story " .. wait.label .. " failed: " .. result.error) end
        self.last_event.effect = result
        if result.complete then
            self.pending, self.state = {}, Runner.RUNNING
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
        return self:_fail(self:_boundary_message(program))
    end
    self.last_event = { source_key = frame.source_key, instruction = instruction.at,
        opcode = instruction.opcode, op = instruction.op, handler = instruction.handler }
    local transition = TRANSITIONS[instruction.op]
    local accepted, message = transition(self, frame, instruction)
    if accepted == false then return self:_fail(message) end
    return self:_snapshot(true)
end

function Runner:acknowledge_message()
    if self.state ~= Runner.WAITING_MESSAGE then
        return failure("no room story message is awaiting acknowledgement")
    end
    -- After "Found ...!" a second window names what the new gear takes the place of.
    if self.replaces then
        self.pending, self.replaces = self.replaces, nil
        return self:_snapshot(true)
    end
    self.pending, self.state = {}, Runner.RUNNING
    return self:_snapshot(true)
end

function Runner:close_shop()
    if self.state ~= Runner.WAITING_SHOP then return failure("no room story shop window is open") end
    self.pending, self.state = {}, Runner.RUNNING
    return self:_snapshot(true)
end

-- moveObjectsDuringScript (bank03 $4B4F) runs once per frame for every object a script's movement
-- opcodes put in wObjectsMovingDuringScript, whether or not the script itself is waiting on a message.
-- The session pumps it before it asks the runner for the next instruction, so an NPC a script moved
-- keeps moving while its script is parked on a dialog box.
function Runner:pump()
    if type(self.effects) ~= "table" or type(self.effects.tick_npc_movement) ~= "function" then
        return nil
    end
    local result = self.effects:tick_npc_movement()
    if type(result) == "table" and result.ok == false then
        return self:_fail("room story NPC movement failed: " .. tostring(result.error))
    end
    return result
end

function Runner:is_active()
    return self.state == Runner.RUNNING or self.state == Runner.WAITING_MESSAGE
        or self.state == Runner.WAITING_SHOP or self.state == Runner.WAITING_DELAY or OWNER_WAITS[self.state] ~= nil
        or self.state == Runner.HALTED
end

-- The refusal contract: an operation this interpreter cannot perform stops the script and names
-- the opcode byte and the ROM address it sits at, so the wall is a place to work from rather than a
-- message about "an unsupported operation".
function Runner:_boundary_message(program)
    local boundary = program and program.unsupported
    if boundary then
        -- Two sources for the same sixteen-bit bank $00 address: the ported table for an opcode this
        -- interpreter knows, and the ROM's own scriptOpcodeTable for one it does not. An unported opcode
        -- is by definition absent from the first, so quoting the second is what keeps a refusal naming
        -- the guest routine the game would have called.
        local ported = Program.handler_for(boundary.opcode)
        local address = ported or boundary.handler
        local handler = address and string.format(" (guest handler $%04x)", address)
            or " (guest handler not identified)"
        return string.format("room story opcode $%02x at $%x is not ported%s",
            boundary.opcode, boundary.at, handler)
    end
    return string.format("room story source $%x reached an unported boundary",
        self.frames[#self.frames].source_key)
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