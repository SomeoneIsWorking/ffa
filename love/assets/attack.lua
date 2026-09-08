local AttackAssets = {}

AttackAssets.FRAME_FIXED_BYTES = 10
AttackAssets.DIRECTIONAL_STREAM_COUNT = 16
AttackAssets.FRAME_BYTES = AttackAssets.FRAME_FIXED_BYTES + AttackAssets.DIRECTIONAL_STREAM_COUNT * 2
AttackAssets.PROGRAM_RECORD_BYTES = 4
AttackAssets.SWORD_FRAME_OFFSET = 0x60FF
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
    if type(rom) ~= "string" or sprite_offset < 1 or sprite_offset >= #rom then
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
    local frame, frame_error = AttackAssets.decode_frame(rom, AttackAssets.SWORD_FRAME_OFFSET)
    if not frame then
        return nil, frame_error
    end
    frame.programs = {}
    for stream_index, stream_offset in ipairs(frame.stream_offsets) do
        local program, program_error = AttackAssets.decode_program(rom, stream_offset)
        if not program then
            return failure(string.format("sword attack program %d: %s", stream_index - 1, program_error))
        end
        frame.programs[stream_index] = program
    end
    return frame
end

return AttackAssets
