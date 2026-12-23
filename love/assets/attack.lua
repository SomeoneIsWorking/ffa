local Tile2bpp = require("love.assets.tile_2bpp")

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
-- weaponAnimations 01:5DCD, by weapon ID.
AttackAssets.WEAPON_ANIMATIONS_OFFSET, AttackAssets.WEAPON_COUNT = 0x5DCD, 16
AttackAssets.PUBLIC_ITEM_OR_SPELL_COUNT = 65
AttackAssets.ATTACK_FRAME_TABLE_OFFSET = 0x5E1D
AttackAssets.ATTACK_FRAME_TYPE_COUNT = 96
AttackAssets.FIRE_HOMING_PATTERN_TABLE_OFFSET = 0x5EDD
AttackAssets.FIRE_HOMING_PATTERN_COUNT = 16
AttackAssets.FIRE_HOMING_MAX_PATTERN_STEPS = 64
AttackAssets.FOLLOW_UP_FRAME_DELTA = 0x10
AttackAssets.MAX_PROGRAM_RECORDS = 128
-- Control bit 2 (jr_01_55a9): the record's sprite byte is a speed, and three-byte records follow it.
AttackAssets.CONTROL_STARTS_FLIGHT = 0x04
AttackAssets.FLIGHT_RECORD_BYTES = 3
-- playerSpritesLoadAttackSpriteTiles 01:59EA draws from gfx bank 08; $FF in a tile order is a blank tile.
AttackAssets.GRAPHICS_BANK_OFFSET, AttackAssets.BLANK_TILE = 0x20000, 0xFF
-- playerAttackFirstMetaspriteTable 00:2E99: attributes and OAM tiles by facing, then by diagonal facing.
-- The second table names the same pictures four tiles on.
AttackAssets.METASPRITE_OFFSET, AttackAssets.METASPRITE_FIRST_TILE = 0x2E99, 0x08
AttackAssets.FACING_CODES = { 0x01, 0x02, 0x04, 0x08 }
AttackAssets.DIAGONAL = 0x80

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

-- The records of a thrown weapon: a selector and the offsets around the flight's own place, over and over.
local function decode_flight(rom, cursor)
    local records = {}
    for _ = 1, AttackAssets.MAX_PROGRAM_RECORDS do
        if cursor + 2 >= #rom then break end
        local selector = read_byte(rom, cursor)
        if selector == 0 and #records > 0 then return records end
        if selector == 0 then break end
        records[#records + 1] = { control = 0, sprite_selector = selector,
            source_y_offset = signed_byte(read_byte(rom, cursor + 1)),
            source_x_offset = signed_byte(read_byte(rom, cursor + 2)) }
        cursor = cursor + AttackAssets.FLIGHT_RECORD_BYTES
    end
    return failure("attack flight has no bounded terminator")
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
        local control = read_byte(rom, cursor - 1)
        if math.floor(control / AttackAssets.CONTROL_STARTS_FLIGHT) % 2 == 1 then
            local flight, flight_error = decode_flight(rom, cursor + 1)
            if not flight then return failure(flight_error) end
            records[#records + 1] = { control = control, sprite_selector = sprite_selector,
                source_y_offset = 0, source_x_offset = 0, flight = flight }
            return { ok = true, sprite_offset = sprite_offset, launch_sfx = read_byte(rom, sprite_offset - 2),
                records = records, terminator_offset = cursor, terminator_control = control }
        end
        records[#records + 1] = {
            control = control,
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

-- The frame's picture for each facing code, with bit 7 for the diagonal ones: { [selector] = { tiles, attr } }.
local function decode_poses(rom, frame)
    local function tile(index)
        if index == AttackAssets.BLANK_TILE then
            local blank = {}
            for pixel = 1, 64 do blank[pixel] = 0 end
            return blank
        end
        return Tile2bpp.decode(rom, AttackAssets.GRAPHICS_BANK_OFFSET + frame.graphics_pointer - 0x4000
            + index * Tile2bpp.TILE_BYTES)
    end
    local poses = {}
    for diagonal = 0, 1 do
        for facing, code in ipairs(AttackAssets.FACING_CODES) do
            -- 01:5A0D: the tile order's rows are diagonal, horizontal, vertical.
            local order = frame.tile_mapping_pointer + (diagonal == 1 and 0 or facing <= 2 and 4 or 8)
            local columns = {}
            for column = 0, 1 do
                local top = tile(read_byte(rom, order + column * 2))
                local bottom = tile(read_byte(rom, order + column * 2 + 1))
                if not top or not bottom then return failure("attack frame tiles are out of bounds") end
                columns[column] = Tile2bpp.stack(top, bottom)
            end
            local row = AttackAssets.METASPRITE_OFFSET + (diagonal * 4 + facing - 1) * 3
            local function oam_column(offset)
                return columns[(read_byte(rom, row + offset) - AttackAssets.METASPRITE_FIRST_TILE) / 2]
            end
            poses[code + diagonal * AttackAssets.DIAGONAL] = { tiles = { oam_column(1), oam_column(2) },
                attr = read_byte(rom, row) }
        end
    end
    return poses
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
    local poses, poses_error = decode_poses(rom, frame)
    if not poses then return failure(string.format("attack frame type $%02x: %s", animation_type, poses_error)) end
    frame.poses = poses
    return frame
end

-- Every frame attackFrames 01:5E1D points at, with the frame type of each weapon and of each item or spell.
function AttackAssets.decode_animation_set(rom)
    local selection_end = AttackAssets.ITEM_ANIMATIONS_OFFSET
        + math.max(AttackAssets.ITEM_ANIMATION_TABLE_BYTES, AttackAssets.PUBLIC_ITEM_OR_SPELL_COUNT)
    if type(rom) ~= "string" or selection_end > #rom then
        return failure(string.format("ROM has %d bytes; the attack animation selection needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, AttackAssets.WEAPON_ANIMATIONS_OFFSET, selection_end - 1))
    end
    local weapon_types, animation_types, frames = {}, {}, {}
    for id = 1, AttackAssets.WEAPON_COUNT do
        weapon_types[id] = read_byte(rom, AttackAssets.WEAPON_ANIMATIONS_OFFSET + id - 1)
    end
    for id = 1, AttackAssets.PUBLIC_ITEM_OR_SPELL_COUNT do
        animation_types[id] = read_byte(rom, AttackAssets.ITEM_ANIMATIONS_OFFSET + id - 1)
    end
    for animation_type = 0, AttackAssets.ATTACK_FRAME_TYPE_COUNT - 1 do
        local pointer = AttackAssets.ATTACK_FRAME_TABLE_OFFSET + animation_type * 2
        if read_byte(rom, pointer) + read_byte(rom, pointer + 1) ~= 0 then
            local frame, frame_error = AttackAssets.decode_animation_frame(rom, animation_type)
            if not frame then return failure(frame_error) end
            frames[animation_type] = frame
        end
    end
    local patterns, patterns_error = AttackAssets.decode_fire_homing_patterns(rom)
    if not patterns then return failure(patterns_error) end
    return { ok = true, weapon_types = weapon_types, animation_types = animation_types, frames = frames,
        homing_patterns = patterns.patterns }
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
