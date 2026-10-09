local AttackAssets = {}

AttackAssets.FRAME_FIXED_BYTES = 10
AttackAssets.DIRECTIONAL_STREAM_COUNT = 16
AttackAssets.FRAME_BYTES = AttackAssets.FRAME_FIXED_BYTES + AttackAssets.DIRECTIONAL_STREAM_COUNT * 2
AttackAssets.PROGRAM_RECORD_BYTES = 4
AttackAssets.SWORD_FRAME_OFFSET = 0x60FF
-- attackFrames[1] points at the sword frame; weaponAnimations 01:5DCD gives the starting weapon type $01.
AttackAssets.SWORD_ANIMATION_TYPE = 0x01
AttackAssets.ITEM_ANIMATIONS_OFFSET = 0x5DDD
AttackAssets.ITEM_ANIMATION_TABLE_BYTES = 64
AttackAssets.PUBLIC_ITEM_OR_SPELL_COUNT = 65
AttackAssets.ATTACK_FRAME_TABLE_OFFSET = 0x5E1D
AttackAssets.ATTACK_FRAME_TYPE_COUNT = 96
AttackAssets.FIRE_HOMING_PATTERN_TABLE_OFFSET = 0x5EDD
AttackAssets.FIRE_HOMING_PATTERN_COUNT = 16
AttackAssets.FIRE_HOMING_MAX_PATTERN_STEPS = 64
AttackAssets.CONTROL_SPAWNS_FOLLOW_UP_FRAME = 0x08
AttackAssets.FOLLOW_UP_FRAME_DELTA = 0x10
AttackAssets.FIRE_AUTO_TARGET_ANIMATION_TYPE = 0x1C
AttackAssets.MAX_PROGRAM_RECORDS = 128

local function failure(message)
    return nil, message
end

local function read_byte(rom, offset)
    return rom:byte(offset + 1)
end

local function signed_byte(value)
    return value >= 0x80 and value - 0x100 or value
end

function AttackAssets.decode_frame(rom, offset)
    if type(rom) ~= "string" or offset < 0 or offset + AttackAssets.FRAME_BYTES > #rom then
        return failure(string.format("ROM has %d bytes; attack frame needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, offset, offset + AttackAssets.FRAME_BYTES - 1))
    end
    local stream_offsets = {}
    for stream_index = 0, AttackAssets.DIRECTIONAL_STREAM_COUNT - 1 do
        local pointer = offset + AttackAssets.FRAME_FIXED_BYTES + stream_index * 2
        stream_offsets[#stream_offsets + 1] = read_byte(rom, pointer) + read_byte(rom, pointer + 1) * 0x100
    end
    return {
        ok = true,
        rom_offset = offset,
        speed_ticks = read_byte(rom, offset),
        collision_flags = read_byte(rom, offset + 1),
        metasprite_row = read_byte(rom, offset + 2),
        object_id = read_byte(rom, offset + 3),
        range_pixels = read_byte(rom, offset + 4),
        reserved = read_byte(rom, offset + 5),
        graphics_pointer = read_byte(rom, offset + 6) + read_byte(rom, offset + 7) * 0x100,
        tile_mapping_pointer = read_byte(rom, offset + 8) + read_byte(rom, offset + 9) * 0x100,
        stream_offsets = stream_offsets,
    }
end

function AttackAssets.decode_program(rom, sprite_offset, max_records)
    max_records = max_records or AttackAssets.MAX_PROGRAM_RECORDS
    if type(rom) ~= "string" or sprite_offset < 2 or sprite_offset >= #rom then
        return failure(string.format("ROM has %d bytes; attack program sprite byte $%x is outside the image",
            type(rom) == "string" and #rom or 0, sprite_offset))
    end
    if max_records <= 0 then
        return failure("attack program record limit must be positive")
    end
    local records = {}
    local cursor = sprite_offset
    for _ = 1, max_records do
        if cursor + 2 >= #rom then
            return failure(string.format("ROM has %d bytes; attack program record at $%x is truncated",
                #rom, cursor - 1))
        end
        local sprite_selector = read_byte(rom, cursor)
        if sprite_selector == 0 then
            return {
                ok = true,
                sprite_offset = sprite_offset,
                -- bank01 playerUseWeaponOrItem $5be5-$5be9: the launch sound is two bytes before the stream.
                launch_sfx = read_byte(rom, sprite_offset - 2),
                records = records,
                terminator_offset = cursor,
                terminator_control = read_byte(rom, cursor - 1),
            }
        end
        records[#records + 1] = {
            control = read_byte(rom, cursor - 1),
            sprite_selector = sprite_selector,
            source_y_offset = signed_byte(read_byte(rom, cursor + 1)),
            source_x_offset = signed_byte(read_byte(rom, cursor + 2)),
        }
        cursor = cursor + AttackAssets.PROGRAM_RECORD_BYTES
    end
    return failure(string.format("attack program at $%x exceeded the %d-record limit",
        sprite_offset, max_records))
end

function AttackAssets.decode_sword_frame(rom)
    local frame, frame_error = AttackAssets.decode_animation_frame_at(rom, AttackAssets.SWORD_FRAME_OFFSET)
    if not frame then
        return nil, frame_error
    end
    frame.animation_type = AttackAssets.SWORD_ANIMATION_TYPE
    return frame
end

function AttackAssets.decode_animation_frame_at(rom, offset)
    local frame, frame_error = AttackAssets.decode_frame(rom, offset)
    if not frame then return nil, frame_error end
    frame.programs = {}
    for stream_index, stream_offset in ipairs(frame.stream_offsets) do
        local program, program_error = AttackAssets.decode_program(rom, stream_offset)
        if not program then
            return failure(string.format("attack program %d: %s", stream_index - 1, program_error))
        end
        frame.programs[stream_index] = program
    end
    return frame
end

function AttackAssets.decode_animation_frame(rom, animation_type)
    if type(rom) ~= "string" then
        return failure("attack frame table requires ROM bytes")
    end
    if type(animation_type) ~= "number" or animation_type ~= math.floor(animation_type) then
        return failure("attack frame type must be an integer")
    end
    if animation_type < 0 or animation_type >= AttackAssets.ATTACK_FRAME_TYPE_COUNT then
        return failure(string.format("attack frame type $%02x is outside the %d-entry source table",
            animation_type, AttackAssets.ATTACK_FRAME_TYPE_COUNT))
    end
    local pointer_offset = AttackAssets.ATTACK_FRAME_TABLE_OFFSET + animation_type * 2
    if pointer_offset + 2 > #rom then
        return failure(string.format("ROM has %d bytes; attack frame pointer $%02x is truncated",
            #rom, animation_type))
    end
    local offset = read_byte(rom, pointer_offset) + read_byte(rom, pointer_offset + 1) * 0x100
    if offset < 0x4000 or offset >= 0x8000 then
        return failure(string.format("attack frame type $%02x points outside bank 01: $%04x",
            animation_type, offset))
    end
    local frame, frame_error = AttackAssets.decode_animation_frame_at(rom, offset)
    if not frame then return failure(string.format("attack frame type $%02x: %s", animation_type, frame_error)) end
    frame.animation_type, frame.source_cpu_address = animation_type, offset
    return frame
end

function AttackAssets.decode_item_animation_set(rom)
    local selection_bytes = math.max(AttackAssets.ITEM_ANIMATION_TABLE_BYTES,
        AttackAssets.PUBLIC_ITEM_OR_SPELL_COUNT)
    local selection_end = AttackAssets.ITEM_ANIMATIONS_OFFSET + selection_bytes
    if type(rom) ~= "string" or selection_end > #rom then
        return failure(string.format("ROM has %d bytes; item/spell animation selection needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, AttackAssets.ITEM_ANIMATIONS_OFFSET, selection_end - 1))
    end
    local animation_types, frames, pending = {}, {}, {}
    for index = 0, AttackAssets.PUBLIC_ITEM_OR_SPELL_COUNT - 1 do
        local public_id = index + 1
        local animation_type = read_byte(rom, AttackAssets.ITEM_ANIMATIONS_OFFSET + index)
        animation_types[public_id] = animation_type
        if animation_type ~= 0 then pending[#pending + 1] = animation_type end
    end
    while #pending > 0 do
        local animation_type = table.remove(pending)
        if not frames[animation_type] then
            local frame, frame_error = AttackAssets.decode_animation_frame(rom, animation_type)
            if not frame then return failure(frame_error) end
            frames[animation_type] = frame
            if animation_type == AttackAssets.FIRE_AUTO_TARGET_ANIMATION_TYPE then
                pending[#pending + 1] = animation_type + AttackAssets.FOLLOW_UP_FRAME_DELTA
            end
            for _, program in ipairs(frame.programs) do
                for _, record in ipairs(program.records) do
                    if math.floor(record.control / AttackAssets.CONTROL_SPAWNS_FOLLOW_UP_FRAME) % 2 == 1 then
                        local follow_up = animation_type + AttackAssets.FOLLOW_UP_FRAME_DELTA
                        if follow_up >= AttackAssets.ATTACK_FRAME_TYPE_COUNT then
                            return failure(string.format("attack frame type $%02x requests out-of-range follow-up $%02x",
                                animation_type, follow_up))
                        end
                        pending[#pending + 1] = follow_up
                    end
                end
            end
        end
    end
    return { ok = true, animation_types = animation_types, frames = frames }
end

function AttackAssets.decode_fire_homing_patterns(rom)
    local table_end = AttackAssets.FIRE_HOMING_PATTERN_TABLE_OFFSET + AttackAssets.FIRE_HOMING_PATTERN_COUNT * 2
    if type(rom) ~= "string" or table_end > #rom then
        return failure(string.format("ROM has %d bytes; Fire homing pointer table needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, AttackAssets.FIRE_HOMING_PATTERN_TABLE_OFFSET, table_end - 1))
    end
    local patterns = {}
    for pattern_index = 0, AttackAssets.FIRE_HOMING_PATTERN_COUNT - 1 do
        local pointer = AttackAssets.FIRE_HOMING_PATTERN_TABLE_OFFSET + pattern_index * 2
        local offset = read_byte(rom, pointer) + read_byte(rom, pointer + 1) * 0x100
        if offset < 0x4000 or offset >= 0x8000 then
            return failure(string.format("Fire homing pattern %d points outside bank 01: $%04x",
                pattern_index, offset))
        end
        local steps, cursor = {}, offset
        local terminated = false
        for _ = 1, AttackAssets.FIRE_HOMING_MAX_PATTERN_STEPS do
            if cursor + 1 >= #rom then return failure("Fire homing pattern is truncated") end
            local e, d = read_byte(rom, cursor), read_byte(rom, cursor + 1)
            cursor = cursor + 2
            if e == 0 and d == 0 then terminated = true; break end
            steps[#steps + 1] = { e = e, d = d }
        end
        if not terminated or #steps == 0 then
            return failure(string.format("Fire homing pattern %d has no bounded terminator", pattern_index))
        end
        patterns[#patterns + 1] = { source_cpu_address = offset, steps = steps }
    end
    return { ok = true, patterns = patterns }
end

return AttackAssets
