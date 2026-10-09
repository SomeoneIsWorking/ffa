-- scriptOpCodeCreateEffect ($BA, bank00 $0eb2) through the shipping decoder, runner, effect owner and
-- seven-slot attack table, driven by the ROM's own attack frame $10 and its bit-3 follow-up frame $20.
-- Every timing expectation is derived from the decoded frame headers and streams, not restated.
local ActiveAttack = require("love.game.active_attack")
local AttackAssets = require("love.assets.attack")
local AttackRuntime = require("love.game.attack_runtime")
local Program = require("love.assets.room_story_program")
local Progression = require("love.game.progression")
local RoomStoryEvents = require("love.game.room_story_events")
local Runner = require("love.game.room_story_runner")
local SpecialEffect = require("love.game.room_story_special_effect")

local Selftest = {}

local TRIGGER = { collision_flags = 0xC9, player_facing = 0 }
local ROOM = { x = 7, z = 3 }

local function decode(bytes)
    local root = { bank = 13, cpu_address = 0x4000, rom_offset = 0 }
    local decoded = Program.decode_set(bytes, { root })
    assert(decoded.ok, decoded.error)
    return root, decoded.programs
end

local function rom_frames(rom)
    return function(frame_type) return AttackAssets.decode_animation_frame(rom, frame_type) end
end

-- Script control sets wMainGameStateFlags bits 2/3, so moveGridlessObject skips the tile check at
-- bank00 $091b and moveObject skips checkNpcsForCollisions at $0973: neither seam may be asked.
local function script_runtime(sounds)
    local runtime = AttackRuntime.new()
    runtime:configure(nil, nil,
        function() error("a script-controlled special effect projected a source position") end,
        function() error("a script-controlled special effect queried tile collision") end,
        function(request)
            sounds[#sounds + 1] = request
            return { ok = true }
        end)
    return runtime
end

local function effect_runner(runtime, frames, bytes)
    local effect = SpecialEffect.new(runtime, frames, ROOM)
    local events = RoomStoryEvents.new(assert(Progression.new()), nil, nil, nil, nil, nil, nil, nil, nil, nil,
        nil, nil, nil, nil, effect)
    local root, programs = decode(bytes)
    local runner = Runner.new(programs, events)
    assert(runner.error == "", runner.error)
    assert(runner:start(root, TRIGGER).ok)
    return runner, effect
end

local function first_follow_up_index(records)
    for index, record in ipairs(records) do
        if math.floor(record.control / 8) % 2 == 1 then return index - 1 end
    end
    return nil
end

local function check_decode()
    local _, programs = decode(string.char(0xBA, 0x10, 0x06, 0x04, 0x00))
    local instruction = programs[0].instructions[1]
    assert(instruction.op == "special_effect" and instruction.handler == 0x0EB2
        and instruction.effect == 0x10 and instruction.x == 0x06 and instruction.y == 0x04
        and instruction.next == 4, "sCREATE_EFFECT must decode as three operand bytes A, E, D")
    assert(Program.handler_for(0xBA) == 0x0EB2, "$BA is scriptOpCodeCreateEffect at bank00 $0eb2")
end

-- The real room (7,3) story: the four sCREATE_EFFECT $10 rows at 0e:4fc9..4fd5 decode and execute.
-- The prefix hands over at 0e:4fb6 when wScriptFlags04.2 is set and wScriptFlags02.2 clear.
local function check_room_7_3(rom)
    local RoomScripts = require("love.assets.room_scripts")
    local scripts = assert(RoomScripts.decode(rom, 0x00))
    local story = RoomScripts.record(scripts, { x = 7, z = 3 })
    local program = story.story_programs[0x38FB6]
    local effects = {}
    for _, instruction in ipairs(program.instructions) do
        if instruction.op == "special_effect" then effects[#effects + 1] = instruction end
    end
    assert(#effects == 4 and effects[1].at == 0x38FC9 and effects[1].effect == 0x10
        and effects[1].x == 6 and effects[1].y == 4,
        "room (7,3)'s story no longer reaches its four special effects")
    assert(not program.unsupported or program.unsupported.opcode ~= 0xBA,
        "room (7,3)'s story still stops at $ba")
end

-- The bit-3 chain read straight from the ROM: each link's frame, first stream and the dispatcher pass
-- it launches on (0 is specialEffectInit's own frame). A bit-3 record at step k launches the next
-- frame k speed periods after its own launch, before that record is placed.
local function follow_up_chain(frames, frame_type)
    local chain, launch_pass = {}, 0
    while frame_type do
        local frame = assert(frames(frame_type))
        local stream = frame.programs[1]
        chain[#chain + 1] = { frame = frame, stream = stream, launch_pass = launch_pass }
        local index = first_follow_up_index(stream.records)
        frame_type = nil
        if index then
            for later = index + 2, #stream.records do
                assert(math.floor(stream.records[later].control / 8) % 2 == 0,
                    "this lifecycle check models one bit-3 record per stream")
            end
            launch_pass = launch_pass + index * frame.speed_ticks
            frame_type = frame.animation_type + AttackAssets.FOLLOW_UP_FRAME_DELTA
        end
    end
    return chain
end

local function slot_of(runtime, link)
    return runtime.slots[link.frame.object_id + 1]
end

local function check_effect_lifecycle(rom)
    local sounds = {}
    local runtime = script_runtime(sounds)
    local frames = rom_frames(rom)
    local chain = follow_up_chain(frames, 0x10)
    assert(#chain >= 2, "frame $10 no longer requests a follow-up frame")
    local lead = chain[1]
    -- The lead's terminator ends the effect, so every follow-up must still be live when it fires.
    local end_pass = #lead.stream.records * lead.frame.speed_ticks
    for index = 2, #chain do
        local link = chain[index]
        assert(link.launch_pass + #link.stream.records * link.frame.speed_ticks > end_pass,
            "a follow-up frame ends before the lead in this check's model")
    end
    -- createObject $0aae-$0abb: the anchor sits at ((E + 1) * 8, (D + 2) * 8) object pixels.
    local anchor_x, anchor_y = (6 + 1) * 8, (4 + 2) * 8
    local function check_launched(link, pass)
        local slot = slot_of(runtime, link)
        assert(slot and slot.active and slot.function_state == ActiveAttack.FUNCTION_EFFECT
            and slot.current_step == 1
            and slot.runtime.source_x == (anchor_x + link.stream.records[1].source_x_offset) % 256
            and slot.runtime.source_y == (anchor_y + link.stream.records[1].source_y_offset) % 256,
            string.format("frame $%02x must launch on pass %d, run function 07 once and place record 0"
                .. " against the anchor", link.frame.animation_type, pass))
    end

    local runner = effect_runner(runtime, frames, string.char(0xBA, 0x10, 0x06, 0x04, 0xC3, 0x00))
    local init = runner:tick()
    assert(init.ok and init.state == Runner.WAITING_SPECIAL_EFFECT,
        "specialEffectInit must park the script on the opcode: " .. tostring(init.error))
    for _, link in ipairs(chain) do
        if link.launch_pass == 0 then check_launched(link, 0) end
    end
    for pass = 1, end_pass do
        local step = runner:tick()
        assert(step.ok and step.state == Runner.WAITING_SPECIAL_EFFECT,
            "the script must wait while any slot survives (pass " .. pass .. "): " .. tostring(step.error))
        for _, link in ipairs(chain) do
            if pass == link.launch_pass then
                check_launched(link, pass)
            elseif pass < link.launch_pass then
                local slot = slot_of(runtime, link)
                assert(not (slot and slot.active), "a follow-up launched before its bit-3 record")
            end
        end
    end
    -- bank01 $5c8d: the lead's terminator runs playerAttackDestroy, so every slot is gone, but the
    -- follow-ups ran earlier in this pass and their survivors kept the dispatcher's flag NZ.
    assert(not runtime:is_active() and slot_of(runtime, lead).current_step == 0,
        "the lead's terminator must retire the whole table")
    local done = runner:tick()
    assert(done.ok and done.state == Runner.RUNNING,
        "the first zero-survivor pass must fetch the next instruction")
    local after = runner:tick()
    assert(after.ok and after.last_event.op == "alt_nop", "the instruction after $BA must execute next")
    assert(runner:tick().state == Runner.COMPLETED)
    -- playerUseWeaponOrItem $5be5-$5be9: each launch requests the byte two before its stream, masked.
    assert(#sounds == #chain, "each launch must make exactly one sound request")
    for index, link in ipairs(chain) do
        assert(sounds[index] == link.stream.launch_sfx % 0x80, "a launch requested the wrong sound")
    end
end

local function check_refusals(rom)
    -- attackFrames[$12] is $0000: playerUseWeaponOrItem returns at $5b81 with no slot to write.
    local runner = effect_runner(script_runtime({}), rom_frames(rom), string.char(0xBA, 0x12, 0x06, 0x04, 0x00))
    local refused = runner:tick()
    assert(not refused.ok and refused.state == Runner.FAILED and refused.error:find("$12", 1, true),
        "an effect frame with no attackFrames entry must refuse by name: " .. tostring(refused.error))
    -- A follow-up into the slot that requested it would overwrite the record being applied.
    local records = { { control = 0x08, sprite_selector = 0x11, source_y_offset = 0, source_x_offset = 0 } }
    local synthetic = function(frame_type)
        return { ok = true, speed_ticks = 1, collision_flags = 0x50, object_id = 3, range_pixels = 0,
            animation_type = frame_type, programs = { { records = records, launch_sfx = 0 } } }
    end
    local same_slot = effect_runner(script_runtime({}), synthetic, string.char(0xBA, 0x40, 0x01, 0x01, 0x00))
    local stopped = same_slot:tick()
    assert(not stopped.ok and stopped.error:find("same slot", 1, true),
        "a bit-3 follow-up into its own slot must refuse: " .. tostring(stopped.error))
end

function Selftest.run(rom)
    assert(type(rom) == "string", "the special-effect selftest needs the real ROM")
    check_decode()
    check_room_7_3(rom)
    check_effect_lifecycle(rom)
    check_refusals(rom)
    return true
end

return Selftest
