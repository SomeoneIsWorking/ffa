local ActiveAttack = {}
ActiveAttack.__index = ActiveAttack
local AttackPlacement = require("love.game.attack_record_placement")

ActiveAttack.FACING_COUNT = 4
ActiveAttack.FACING_DIRECTION_MASKS = { 0x01, 0x02, 0x04, 0x08 }
ActiveAttack.NORMAL_HOLDING_STREAM_BASE = 0
ActiveAttack.NORMAL_STANDING_STREAM_BASE = 4
ActiveAttack.SPECIAL_HOLDING_STREAM_BASE = 8
ActiveAttack.SPECIAL_STANDING_STREAM_BASE = 12

local function copy_position(position)
    return { x = position.x, y = position.y, z = position.z }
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

function ActiveAttack.new()
    return setmetatable({
        definition = nil,
        facing = 0,
        source_position = nil,
        current_source_position = nil,
        current_record = nil,
        current_step = -1,
        speed_timer = 0,
        active = false,
    }, ActiveAttack)
end

function ActiveAttack:begin(frame_definition, attack_program, attack_facing, attack_source_position)
    if not frame_definition or not frame_definition.ok
        or attack_facing < 0 or attack_facing >= ActiveAttack.FACING_COUNT then
        return false
    end
    local records = attack_program and attack_program.records
    if type(records) ~= "table" or #records == 0 or frame_definition.speed_ticks <= 0 then
        return false
    end
    self.definition = frame_definition
    self.facing = attack_facing
    self.source_position = copy_position(attack_source_position)
    self.current_step = 0
    self.current_record = records[1]
    self.current_source_position = self:_position_for_record(self.current_record)
    self.speed_timer = frame_definition.speed_ticks
    self.records = records
    self.pending_follow_up_type = nil
    if frame_definition.animation_type then
        for _, record in ipairs(records) do
            if math.floor(record.control / 8) % 2 == 1 then
                self.pending_follow_up_type = frame_definition.animation_type + 0x10
                break
            end
        end
    end
    self.active = true
    return true
end

function ActiveAttack:tick()
    if not self.active then
        return false
    end
    self.speed_timer = self.speed_timer - 1
    if self.speed_timer > 0 then
        return false
    end
    self.current_step = self.current_step + 1
    if self.current_step >= #self.records then
        self.active = false
        self.current_record = nil
        return true
    end
    self.current_record = self.records[self.current_step + 1]
    self.current_source_position = self:_position_for_record(self.current_record)
    self.speed_timer = self.definition.speed_ticks
    return true
end

function ActiveAttack:follow_up_type()
    return self.pending_follow_up_type
end

function ActiveAttack:begin_follow_up(frame_definition, attack_program)
    if not self.source_position or not frame_definition or not attack_program then return false end
    return self:begin(frame_definition, attack_program, self.facing, self.source_position)
end

function ActiveAttack:attack_probe()
    if not self.active then
        return nil
    end
    return {
        object_id = self.definition.object_id,
        collision_flags = self.definition.collision_flags,
        range_pixels = self.definition.range_pixels,
        position = copy_position(self.current_source_position),
        direction = ActiveAttack.FACING_DIRECTION_MASKS[self.facing + 1],
    }
end

function ActiveAttack:_position_for_record(record)
    return AttackPlacement.position(self.source_position, record)
end

return ActiveAttack
