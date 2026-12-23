-- One slot of the guest's seven-slot attack-object table (bank01 runPlayerAttackObjectFunctions
-- $52b3). A slot owns a function state, its own speed timer and its own program step; the object
-- record it moves is the four-byte runtime object the guest keeps in wObjectRuntimeData.
--
-- The function states are the banking boundary, not the record stream: state 01 advances one
-- record per speed tick and can convert into 03/04/08, state 03 wraps an eight-record program
-- forever, and state 08 steers by a fixed per-facing vector with no record at all. Frame $1D
-- carries exactly one record per stream, so every state-08 tick is pure steering and cannot be
-- approximated by replaying records.
--
-- State 07 is the script special effect (bank01 attackObjectFunction07 $5bf1): records are placed
-- relative to the anchor object in wFireHomingTarget rather than to the player, a blocked move does
-- not retire the slot, and the stream's terminator tears down the whole table. Its cross-slot work
-- (the bit-3 follow-up launch and playerAttackDestroy) belongs to the table, reached through `host`.
--
-- Paths this port does NOT model refuse loudly rather than inventing a value: a control byte with
-- bit 2 (the state-02 conversion), bit 3 (the +$10 follow-up frame) and control kind 5 (the
-- flying sword) are named here so the refusal says which one occurred.

local AttackPlacement = require("love.game.attack_record_placement")

local ActiveAttack = {}
ActiveAttack.__index = ActiveAttack

ActiveAttack.FACING_COUNT = 4
ActiveAttack.FACING_DIRECTION_MASKS = { 0x01, 0x02, 0x04, 0x08 }
ActiveAttack.NORMAL_HOLDING_STREAM_BASE = 0
ActiveAttack.NORMAL_STANDING_STREAM_BASE = 4
ActiveAttack.SPECIAL_HOLDING_STREAM_BASE = 8
ActiveAttack.SPECIAL_STANDING_STREAM_BASE = 12

-- bank01 attackFrameSpeedTick $53a0: the slot's timer counts down and reloads the frame header's
-- speed, so a header speed of 0 reloads 0 and every later tick sees 0-1 = $ff, which is the guest's
-- timer-zero wrap rather than a stalled frame.
--
-- bank01 attackObjectFunction08 $531d..$5358: facing mask -> (sprite selector, dY, dX) in source
-- pixels. The default is the $5316 A=0/DE=0 entry, which is why a facing with no table row moves
-- nothing and presents selector $00.
ActiveAttack.STEER_VECTORS = {
    [0x00] = { selector = 0x00, delta_y = 0, delta_x = 0 },
    [0x01] = { selector = 0x01, delta_y = 0, delta_x = 3 },
    [0x02] = { selector = 0x02, delta_y = 0, delta_x = -3 },
    [0x04] = { selector = 0x04, delta_y = -3, delta_x = 0 },
    [0x05] = { selector = 0x81, delta_y = -2, delta_x = 2 },
    [0x06] = { selector = 0x84, delta_y = -2, delta_x = -2 },
    [0x08] = { selector = 0x08, delta_y = 3, delta_x = 0 },
    [0x09] = { selector = 0x88, delta_y = 2, delta_x = 2 },
    [0x0A] = { selector = 0x82, delta_y = 2, delta_x = -2 },
}
ActiveAttack.STEER_DEFAULT = { selector = 0x00, delta_y = 0, delta_x = 0 }

-- The right edge of the attack object's playfield. bank00 $b0 is the playfield class and the
-- guest's own window test retires the slot at x >= $a1.
ActiveAttack.STEER_EDGE_X = 0xA1

ActiveAttack.FUNCTION_NONE = 0
ActiveAttack.FUNCTION_NORMAL = 1
ActiveAttack.FUNCTION_WRAPPING = 3
ActiveAttack.FUNCTION_EFFECT = 7
ActiveAttack.FUNCTION_STEERING = 8

local function copy_position(position)
    return { x = position.x, y = position.y, z = position.z }
end

local function byte(value)
    return value % 256
end

local function refusal(message)
    return { ok = false, error = message }
end

function ActiveAttack.stream_index(facing, holding_direction, special_attack)
    if facing < 0 or facing >= ActiveAttack.FACING_COUNT then
        return -1
    end
    local holding_base = special_attack and ActiveAttack.SPECIAL_HOLDING_STREAM_BASE
        or ActiveAttack.NORMAL_HOLDING_STREAM_BASE
    local standing_base = special_attack and ActiveAttack.SPECIAL_STANDING_STREAM_BASE
        or ActiveAttack.NORMAL_STANDING_STREAM_BASE
    return (holding_direction and holding_base or standing_base) + facing
end

function ActiveAttack.normal_stream_index(facing, holding_direction)
    return ActiveAttack.stream_index(facing, holding_direction, false)
end

function ActiveAttack.special_stream_index(facing, holding_direction)
    return ActiveAttack.stream_index(facing, holding_direction, true)
end

function ActiveAttack.new(slot)
    return setmetatable({
        slot = slot or 0,
        definition = nil,
        facing = 0,
        anchor_position = nil,
        current_position = nil,
        player_source = nil,
        current_record = nil,
        current_step = -1,
        speed_timer = 0,
        active = false,
        function_state = ActiveAttack.FUNCTION_NONE,
        runtime = nil,
        window_y = 128,
        sprite_direction = -1,
        placement_events = 0,
        tile_collision_calls = 0,
        gridless_calls = 0,
        sprite_calls = 0,
        unmapped = nil,
        records = nil,
        pending_follow_up_type = nil,
        last_error = nil,
    }, ActiveAttack)
end

-- The guest's object record: byte 0 is the metasprite selector the guest ORs into $7f when it
-- moves gridless, byte 2 the collision class, bytes 4/5 the source-pixel Y/X. $ff in byte 0 is the
-- inactive marker moveGridlessObject ($08d4) tests before touching anything.
function ActiveAttack.blank_runtime()
    return { selector = 0xFF, collision_flags = 0, source_y = 0, source_x = 0 }
end

-- `anchor_position` is the player's authored position, which places the slot in the room's voxel
-- space; `player_source` is the player object's unsigned source Y/X (getPlayerY/X at $5538/$5547),
-- which every record's destination is relative to.
function ActiveAttack:begin(frame_definition, attack_program, attack_facing, anchor_position, player_source)
    if not frame_definition or not frame_definition.ok
        or attack_facing < 0 or attack_facing >= ActiveAttack.FACING_COUNT
        or not AttackPlacement.is_source_position(player_source) then
        return false
    end
    if not self:_install(frame_definition, attack_program, ActiveAttack.FUNCTION_NORMAL) then
        return false
    end
    self.facing = attack_facing
    self.anchor_position = copy_position(anchor_position)
    self.player_source = { x = player_source.x, y = player_source.y }
    self.current_position = self:_position_for_record(self.current_record)
    if frame_definition.animation_type then
        for _, record in ipairs(self.records) do
            if math.floor(record.control / 8) % 2 == 1 then
                self.pending_follow_up_type = frame_definition.animation_type + 0x10
                break
            end
        end
    end
    return true
end

-- bank01 advanceAttackFrameAndCallFunction07 $5c9f: playerUseWeaponOrItem's launch with function $07 written at $5cb6. The
-- slot has no player anchor; its records are placed against the table's homing target.
function ActiveAttack:begin_effect(frame_definition, attack_program)
    if not frame_definition or not frame_definition.ok then
        return false
    end
    if not self:_install(frame_definition, attack_program, ActiveAttack.FUNCTION_EFFECT) then
        return false
    end
    self.facing = 0
    self.anchor_position = nil
    self.current_position = nil
    self.player_source = nil
    -- $5bac: the launch primes the timer to 1, so the immediate call at $5cbb applies record 0.
    self.speed_timer = 1
    return true
end

function ActiveAttack:_install(frame_definition, attack_program, function_state)
    local records = attack_program and attack_program.records
    if type(records) ~= "table" or #records == 0 or frame_definition.speed_ticks <= 0 then
        return false
    end
    self.definition = frame_definition
    self.current_step = 0
    self.records = records
    self.current_record = records[1]
    self.speed_timer = frame_definition.speed_ticks
    self.function_state = function_state
    self.active = true
    self.unmapped = nil
    self.last_error = nil
    self.sprite_direction = -1
    self.placement_events = 0
    self.tile_collision_calls = 0
    self.gridless_calls = 0
    self.sprite_calls = 0
    self.pending_follow_up_type = nil
    if self.runtime == nil then
        self.runtime = ActiveAttack.blank_runtime()
    end
    self.runtime.selector = 8
    self.runtime.collision_flags = frame_definition.collision_flags
    self.runtime.source_y = 0
    self.runtime.source_x = 248
    return true
end

-- The guest has two retirement paths and they differ in whether the program step survives.
--
-- bank01 playerAttackObjectInit ($59d0) clears exactly one byte of wAttackFrameFunctions -- the slot
-- indexed by BC -- and never touches wAttackFrameSteps.
--
-- bank01 .remove_attack_object ($54ac) and jp_01_5592 call it AND write wAttackFrameSteps[slot] = 0,
-- so a slot retired by a record application reports step 0.
--
-- bank01 .jr_01_59ca ($59ca) -- the state-04/05/08 exit -- calls playerAttackObjectInit ONLY. A slot
-- that leaves the steering state keeps the step it had, which is what the guest's differential
-- reports for the blocked-move, window-edge and x >= $a1 retirements.
--
-- bank01 playerAttackDestroy ($5d82) is the third form: it calls playerAttackObjectInit for every
-- nonzero function byte and writes no step at all, so the whole-table teardown preserves every slot's
-- step. That is the form the expired special attack budget reaches at $4ea0.
function ActiveAttack:retire()
    self:_release(true)
end

function ActiveAttack:retire_preserving_step()
    self:_release(false)
end

function ActiveAttack:retire_steering()
    self:_release(false)
end

function ActiveAttack:_release(clear_program_step)
    self.function_state = ActiveAttack.FUNCTION_NONE
    self.active = false
    self.current_record = nil
    if clear_program_step then
        self.current_step = 0
    end
    if self.runtime then
        self.runtime.collision_flags = 0x40
        self.runtime.selector = 8
        self.runtime.source_y = 0
        self.runtime.source_x = 248
    end
end

-- One dispatcher pass. Returns ok=false with a named reason for a control byte this port does not
-- model, so a case the guest ran refuses instead of silently taking the normal path. `host` is the
-- owning table, which only state 07 calls back into.
function ActiveAttack:tick(input_direction, placement, host)
    self.last_error = nil
    if not self.active then
        return { ok = true, survivors = 0 }
    end
    if placement == nil then
        return refusal("attack object tick requires a placement callback")
    end
    if self.function_state == ActiveAttack.FUNCTION_NORMAL then
        return self:_function_normal(input_direction, placement)
    elseif self.function_state == ActiveAttack.FUNCTION_WRAPPING then
        return self:_function_wrapping(input_direction, placement)
    elseif self.function_state == ActiveAttack.FUNCTION_STEERING then
        return self:_function_steering(input_direction, placement)
    elseif self.function_state == ActiveAttack.FUNCTION_EFFECT then
        return self:_function_effect(placement, host)
    end
    return refusal(string.format("attack object function state %s is not modelled",
        tostring(self.function_state)))
end

-- bank01 attackObjectFunctionNormal $54d5: one record per speed tick, then the control byte's low
-- three bits convert the slot into its next function state.
function ActiveAttack:_function_normal(input_direction, placement)
    if not self:_speed_tick() then
        return { ok = true, survivors = 1 }
    end
    local record = self.records[self.current_step + 1]
    if record == nil then
        self:retire()
        return { ok = true, survivors = 0 }
    end
    local applied, refusal_message = self:_apply_record(record, placement)
    if refusal_message then
        return refusal(refusal_message)
    end
    if not applied then
        return { ok = true, survivors = 0 }
    end
    local kind = record.control % 8
    if math.floor(record.control / 8) % 2 == 1 and self.definition.animation_type then
        -- The guest's follow-up is the same program stream re-entered as animation type +$10, and
        -- the slot keeps its position and facing across it.
        self.pending_follow_up_type = self.definition.animation_type + 0x10
    end
    if kind == 1 then
        self.function_state = ActiveAttack.FUNCTION_WRAPPING
        self.converted_main_game_state = 5
    elseif kind == 2 then
        self.function_state = 4
    elseif kind == 3 then
        self.function_state = ActiveAttack.FUNCTION_STEERING
    elseif kind == 5 then
        return refusal("attack control kind 5 (the flying sword) is not modelled")
    end
    if math.floor(record.control / 4) % 2 == 1 then
        return refusal("attack control bit 2 (the state-02 conversion) is not modelled")
    end
    return { ok = true, survivors = 1 }
end

-- bank01 attackObjectFunction03 $53bd: the same record advance, but a zero sprite byte restarts the
-- program at getAttackFrameTypePointer ($5391) instead of retiring the slot. That is the standing
-- full-Will sword's eight-record, thirty-two-tick loop.
function ActiveAttack:_function_wrapping(input_direction, placement)
    if not self:_speed_tick() then
        return { ok = true, survivors = 1 }
    end
    local record = self.records[self.current_step + 1]
    if record == nil or record.sprite_selector == 0 then
        self.current_step = 0
        record = self.records[1]
    end
    local applied, refusal_message = self:_apply_record(record, placement)
    if refusal_message then
        return refusal(refusal_message)
    end
    if not applied then
        return { ok = true, survivors = 0 }
    end
    if math.floor(record.control / 4) % 2 == 1 then
        return refusal("attack control bit 2 (the state-02 conversion) is not modelled")
    end
    return { ok = true, survivors = 1 }
end

-- bank01 attackObjectFunction08 $52e0: no record. The facing comes from the tick's input, falling
-- back to the slot's own direction byte, and the slot moves along the table's fixed vector. $5383
-- pops the facing AF that $52f5 pushed, so the direction byte takes the FACING CODE the table was
-- indexed with -- not the sprite selector the same routine loaded.
function ActiveAttack:_function_steering(input_direction, placement)
    if not self:_speed_tick() then
        return { ok = true, survivors = 1 }
    end
    local facing = (input_direction or 0) % 16
    if facing == 0 then
        facing = self.runtime.selector % 16
    end
    local vector = ActiveAttack.STEER_VECTORS[facing] or ActiveAttack.STEER_DEFAULT
    local moved, refusal_message = self:_move_gridless(vector.selector, vector.delta_y,
        vector.delta_x, placement)
    if refusal_message then
        return refusal(refusal_message)
    end
    if not moved then
        self:retire_steering()
        return { ok = true, survivors = 0 }
    end
    if byte(self.window_y + 8) < self.runtime.source_y
        or self.runtime.source_x >= ActiveAttack.STEER_EDGE_X then
        self:retire_steering()
        return { ok = true, survivors = 0 }
    end
    self.sprite_calls = self.sprite_calls + 1
    self.sprite_direction = vector.selector
    self.runtime.selector = facing
    return { ok = true, survivors = 1 }
end

-- bank01 attackObjectFunction07 $5bf1. Only control bit 3 is read ($5c1b); the move's verdict is
-- discarded ($5c5c), so a blocked record still advances the step and keeps the slot live.
function ActiveAttack:_function_effect(placement, host)
    if type(host) ~= "table" then
        return refusal("attack object function 07 requires its owning table")
    end
    if not self:_speed_tick() then
        return { ok = true, survivors = 1 }
    end
    local record = self.records[self.current_step + 1]
    if record == nil then
        -- $5c78: the terminator damages the homing target and runs playerAttackDestroy.
        local ended = host:end_effect(self)
        if not ended.ok then
            return refusal(ended.error)
        end
        self.current_step = 0
        return { ok = true, survivors = 0 }
    end
    if math.floor(record.control / 8) % 2 == 1 then
        local launched = host:launch_follow_up(self)
        if not launched.ok then
            return refusal(launched.error)
        end
    end
    -- $5c22-$5c4b: the destination is the anchor object's Y/X plus the record's offsets.
    local candidate = AttackPlacement.candidate(host:effect_anchor(), record)
    if not candidate then
        return refusal("attack object function 07 has no unsigned-byte anchor")
    end
    local delta_y = byte(candidate.y - self.runtime.source_y)
    local delta_x = byte(candidate.x - self.runtime.source_x)
    local _, refusal_message = self:_move_gridless(record.sprite_selector, delta_y, delta_x,
        placement, candidate)
    if refusal_message then
        return refusal(refusal_message)
    end
    self.current_step = byte(self.current_step + 1)
    self.sprite_calls = self.sprite_calls + 1
    self.sprite_direction = record.sprite_selector
    return { ok = true, survivors = 1 }
end

function ActiveAttack:_apply_record(record, placement)
    if record.sprite_selector == 0 then
        self:retire()
        return false, nil
    end
    local candidate = AttackPlacement.candidate(self.player_source, record)
    local delta_y = byte(candidate.y - self.runtime.source_y)
    local delta_x = byte(candidate.x - self.runtime.source_x)
    local moved, refusal_message = self:_move_gridless(record.sprite_selector, delta_y, delta_x,
        placement, candidate)
    if refusal_message then
        return nil, refusal_message
    end
    if not moved then
        self:retire()
        return false, nil
    end
    self.current_step = byte(self.current_step + 1)
    self.sprite_calls = self.sprite_calls + 1
    self.sprite_direction = record.sprite_selector
    return true, nil
end

-- bank00 moveGridlessObject $08d4 with the tile seam at $0938. The selector is stored before the
-- verdict, so a blocked move still re-presents the slot; only the position depends on the verdict.
-- This is the single seam the collision query runs through, which is why it fires exactly once per
-- record application and not once per tick.
function ActiveAttack:_move_gridless(selector, delta_y, delta_x, placement, candidate)
    if self.runtime.selector == 0xFF then
        return false, nil
    end
    self.runtime.selector = selector % 0x80
    self.gridless_calls = self.gridless_calls + 1
    self.tile_collision_calls = self.tile_collision_calls + 1
    self.placement_events = self.placement_events + 1
    local verdict = placement(self, candidate)
    if type(verdict) ~= "table" or type(verdict.allowed) ~= "boolean" then
        return nil, "attack placement callback did not return a boolean verdict"
    end
    if not verdict.allowed then
        return false, nil
    end
    self.runtime.source_y = byte(self.runtime.source_y + delta_y)
    self.runtime.source_x = byte(self.runtime.source_x + delta_x)
    return true, nil
end

function ActiveAttack:_speed_tick()
    local remaining = byte(self.speed_timer - 1)
    self.speed_timer = remaining
    if remaining ~= 0 then
        return false
    end
    self.speed_timer = self.definition.speed_ticks
    return true
end

function ActiveAttack:follow_up_type()
    return self.pending_follow_up_type
end

function ActiveAttack:begin_follow_up(frame_definition, attack_program)
    if not self.anchor_position or not frame_definition or not attack_program then return false end
    return self:begin(frame_definition, attack_program, self.facing, self.anchor_position, self.player_source)
end

function ActiveAttack:attack_probe()
    if not self.active then
        return nil
    end
    return {
        object_id = self.definition.object_id,
        collision_flags = self.definition.collision_flags,
        range_pixels = self.definition.range_pixels,
        position = copy_position(self.current_position),
        direction = ActiveAttack.FACING_DIRECTION_MASKS[self.facing + 1],
    }
end

-- The state the guest's differential samples: everything the bank01 functions and the bank00
-- object seam write, so a comparator never has to reach into this module's internals.
function ActiveAttack:sample()
    return {
        active = self.active,
        function_state = self.function_state,
        speed_timer = self.speed_timer,
        direction = self.runtime and self.runtime.selector or 0,
        x = self.runtime and self.runtime.source_x or 0,
        y = self.runtime and self.runtime.source_y or 0,
        collision_flags = self.runtime and self.runtime.collision_flags or 0,
        sprite_direction = self.sprite_direction,
        sprite_calls = self.sprite_calls,
        tile_collision_calls = self.tile_collision_calls,
        gridless_calls = self.gridless_calls,
        program_step = self.current_step,
    }
end

function ActiveAttack:reset_call_counts()
    self.sprite_calls = 0
    self.tile_collision_calls = 0
    self.gridless_calls = 0
end

function ActiveAttack:_position_for_record(record)
    return AttackPlacement.position(self.anchor_position, record)
end

return ActiveAttack