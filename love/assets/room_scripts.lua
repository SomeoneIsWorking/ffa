-- One guest map's room script records: each room entry's first word points at its script table, whose
-- first word is SCRIPT_IDX (the entry script N; exit N+1 and all-enemies-defeated N+2 follow) and whose
-- touch-trigger list follows it, found through the map's own room table (love/assets/map_header.lua).
local MapHeader = require("love.assets.map_header")
local ScriptPointers = require("love.assets.script_pointers")
local RoomSetupProgram = require("love.assets.room_setup_program")
local RoomStoryProgram = require("love.assets.room_story_program")

local Scripts = {}
Scripts.EXIT_SCRIPT_INDEX_OFFSET = 1
-- A room table entry whose SCRIPT_IDX is $ffff is a grid slot no load or scroll reaches.
Scripts.UNUSED_INDEX = 0xFFFF
Scripts.ALL_ENEMIES_DEFEATED_SCRIPT_INDEX_OFFSET = 2
-- tileScriptOrSpikeDamage 00:171E-1732: the list starts after SCRIPT_IDX and ends at a $ff position.
Scripts.TOUCH_LIST_OFFSET = 2
Scripts.TOUCH_LIST_END = 0xFF
Scripts.TOUCH_ENTRY_BYTES = 3
-- A room's 10x8 grid bounds a list with distinct positions.
Scripts.TOUCH_LIST_LIMIT = 80

local function failure(message)
    return nil, message
end

local function invalid(message)
    return { ok = false, error = message }
end

local function u16(rom, offset)
    local low, high = rom:byte(offset + 1, offset + 2)
    if not high then return nil end
    return low + high * 0x100
end

local function source(bank, cpu_address, rom_offset)
    return { bank = bank, cpu_address = cpu_address, rom_offset = rom_offset }
end

local function script_family(rom, entry_index)
    local exit_index = entry_index + Scripts.EXIT_SCRIPT_INDEX_OFFSET
    local defeated_index = entry_index + Scripts.ALL_ENEMIES_DEFEATED_SCRIPT_INDEX_OFFSET
    if defeated_index >= ScriptPointers.COUNT then
        return failure(string.format("room entry script index %d has no complete three-script family", entry_index))
    end
    local entry_source, entry_error = ScriptPointers.source_for_index(rom, entry_index)
    if not entry_source or not entry_source.ok then return failure(entry_error or entry_source.error) end
    local exit_source, exit_error = ScriptPointers.source_for_index(rom, exit_index)
    if not exit_source or not exit_source.ok then return failure(exit_error or exit_source.error) end
    local defeated_source, defeated_error = ScriptPointers.source_for_index(rom, defeated_index)
    if not defeated_source or not defeated_source.ok then return failure(defeated_error or defeated_source.error) end
    return { entry_index = entry_index, exit_index = exit_index, defeated_index = defeated_index,
        entry_source = entry_source, exit_source = exit_source, defeated_source = defeated_source }
end

-- The exit (N+1) and all-enemies-defeated (N+2) scripts are stories from their first byte.
local function decode_story(rom, story_source)
    local decoded = RoomStoryProgram.decode_set(rom, { story_source })
    if not decoded.ok then return failure(decoded.error) end
    return { source = story_source, programs = decoded.programs }
end

-- A script whose whole program is sEND changes nothing; any other runs, and an undecodable root
-- reaches the runner's own refusal.
function Scripts.runs_story(story)
    local root = story.programs[story.source.rom_offset]
    return not (root and not root.unsupported and #root.instructions == 1 and root.instructions[1].op == "end")
end

-- The entry story from the pc the setup prefix handed over, or nil when that pc runs nothing.
function Scripts.entry_story(record, pc)
    if pc == nil then return { ok = true } end
    for _, entry in ipairs(record.story_entries or {}) do
        if entry.rom_offset == pc then
            local story = { source = entry, programs = record.story_programs }
            return { ok = true, story = Scripts.runs_story(story) and story or nil }
        end
    end
    return invalid(string.format("room setup handed the story pc $%x, which is not one of its entries", pc))
end

-- The room's SCRIPT_AT_POS list: (pos, SCRIPT_IDX) triples with pos = (Y<<4)|X, each script a story
-- from its first byte. tileScriptOrSpikeDamage scans it in order and runs the first match.
local function decode_touch_scripts(rom, table_offset)
    local touches = {}
    for index = 0, Scripts.TOUCH_LIST_LIMIT do
        local offset = table_offset + Scripts.TOUCH_LIST_OFFSET + index * Scripts.TOUCH_ENTRY_BYTES
        local position = rom:byte(offset + 1)
        if position == nil then return failure("touch-trigger list runs outside the ROM") end
        if position == Scripts.TOUCH_LIST_END then return touches end
        local script_index = u16(rom, offset + 1)
        if not script_index then return failure("touch-trigger script index runs outside the ROM") end
        if script_index == Scripts.UNUSED_INDEX then
            touches[#touches + 1] = { position = position, x = position % 0x10, y = math.floor(position / 0x10),
                script_index = script_index, unused = true }
            goto continue
        end
        local script_source, source_error = ScriptPointers.source_for_index(rom, script_index)
        if not script_source or not script_source.ok then return failure(source_error or script_source.error) end
        local story, story_error = decode_story(rom, script_source)
        if not story then return failure(string.format("touch script %d: %s", script_index, story_error)) end
        touches[#touches + 1] = { position = position, x = position % 0x10, y = math.floor(position / 0x10),
            script_index = script_index, story = story }
        ::continue::
    end
    return failure(string.format("touch-trigger list has no $ff end within %d entries", Scripts.TOUCH_LIST_LIMIT))
end

local function validate_story(story, script_source)
    if type(story) ~= "table" or type(story.source) ~= "table" or type(story.programs) ~= "table"
        or story.source.rom_offset ~= script_source.rom_offset then
        return invalid("room exit or all-enemies-defeated story does not match its script source")
    end
    local root = story.programs[story.source.rom_offset]
    if root then return RoomStoryProgram.validate(root) end
    return { ok = true }
end

-- A templated room's door bytes (east, west, north, south), each the script a blocked move at that door
-- runs (runScriptAndStopKnockback 01:51BB), with the story of every distinct byte.
local function decode_doors(rom, header, entry)
    local bytes, bytes_error = MapHeader.door_bytes(rom, header, entry)
    if not bytes then return failure(bytes_error) end
    local stories = {}
    for _, index in ipairs(bytes) do
        if stories[index] == nil then
            local script_source, source_error = ScriptPointers.source_for_index(rom, index)
            if not script_source or not script_source.ok then return failure(source_error or script_source.error) end
            local story, story_error = decode_story(rom, script_source)
            if not story then return failure(string.format("door script %d: %s", index, story_error)) end
            stories[index] = story
        end
    end
    return { bytes = bytes, stories = stories }
end

function Scripts.decode(rom, map)
    if type(rom) ~= "string" then return failure("room scripts require the validated FFA ROM") end
    local header, header_error = MapHeader.decode(rom, map)
    if not header then return failure(header_error) end
    if ScriptPointers.FILE_OFFSET + ScriptPointers.COUNT * 2 > #rom then
        return failure(string.format("ROM has %d bytes; the script-pointer table is incomplete", #rom))
    end
    local rooms = {}
    for room_z = 0, header.height - 1 do
        for room_x = 0, header.width - 1 do
            local entry, entry_error = MapHeader.room_entry(rom, header, room_x, room_z)
            if not entry then return failure(entry_error) end
            local script_index = u16(rom, entry.script.rom_offset)
            if not script_index then
                return failure(string.format("%s room %d,%d script index is outside the ROM", header.name, room_x, room_z))
            end
            local where = string.format("%s room %d,%d", header.name, room_x, room_z)
            if script_index == Scripts.UNUSED_INDEX then
                rooms[MapHeader.room_index(header, room_x, room_z)] = { room = { x = room_x, z = room_z },
                    script_index = script_index, unused = true }
                goto continue
            end
            local family, family_error = script_family(rom, script_index)
            if not family then return failure(string.format("%s: %s", where, family_error)) end
            local decoded_program = RoomSetupProgram.decode(rom, family.entry_source.rom_offset)
            if not decoded_program.ok then return failure(string.format("%s script %d: %s",
                where, script_index, decoded_program.error)) end
            local story_entries, story_programs
            if decoded_program.unsupported then
                story_entries = {}
                for _, pc in ipairs(RoomSetupProgram.story_entries(decoded_program.program,
                    decoded_program.unsupported)) do
                    story_entries[#story_entries + 1] = ScriptPointers.source_for_file_offset(pc)
                end
                local decoded_story = RoomStoryProgram.decode_set(rom, story_entries)
                if not decoded_story.ok then return failure(string.format("%s story script %d: %s",
                    where, script_index, decoded_story.error)) end
                story_programs = decoded_story.programs
            end
            local exit_story, exit_error = decode_story(rom, family.exit_source)
            if not exit_story then return failure(string.format("%s exit script %d: %s",
                where, family.exit_index, exit_error)) end
            local defeated_story, defeated_error = decode_story(rom, family.defeated_source)
            if not defeated_story then return failure(string.format("%s all-enemies-defeated script %d: %s",
                where, family.defeated_index, defeated_error)) end
            local touch_scripts, touch_error = decode_touch_scripts(rom, entry.script.rom_offset)
            if not touch_scripts then return failure(string.format("%s: %s", where, touch_error)) end
            local doors
            if header.encoding == MapHeader.ENCODING_TEMPLATED then
                local doors_error
                doors, doors_error = decode_doors(rom, header, entry)
                if not doors then return failure(string.format("%s: %s", where, doors_error)) end
            end
            rooms[MapHeader.room_index(header, room_x, room_z)] = { room = { x = room_x, z = room_z },
                script_index = script_index,
                exit_script_index = family.exit_index, all_enemies_defeated_script_index = family.defeated_index,
                record_source = entry.entry, script_index_source = entry.script,
                script_source = family.entry_source, exit_script_source = family.exit_source,
                all_enemies_defeated_script_source = family.defeated_source,
                setup_program = decoded_program.program, unsupported = decoded_program.unsupported,
                story_entries = story_entries, story_programs = story_programs,
                exit_story = exit_story, all_enemies_defeated_story = defeated_story,
                touch_scripts = touch_scripts, doors = doors }
            ::continue::
        end
    end
    return { ok = true, map = map, header = header, width = header.width, height = header.height,
        source = header.room_table, script_pointer_source = source(ScriptPointers.BANK, ScriptPointers.CPU_ADDRESS,
            ScriptPointers.FILE_OFFSET), rooms = rooms }
end

-- The room's record, or nil outside the map's grid.
function Scripts.record(decoded, room)
    if type(room) ~= "table" or not MapHeader.contains(decoded.header, room.x, room.z) then return nil end
    local record = decoded.rooms[MapHeader.room_index(decoded.header, room.x, room.z)]
    return record and not record.unused and record or nil
end

function Scripts.validate(decoded)
    if type(decoded) ~= "table" or type(decoded.rooms) ~= "table" or type(decoded.header) ~= "table"
        or #decoded.rooms ~= decoded.header.width * decoded.header.height then
        return invalid("room-script count does not cover the map's room grid")
    end
    for index, room in ipairs(decoded.rooms) do
        if type(room) == "table" and room.unused and room.script_index == Scripts.UNUSED_INDEX then
            goto continue
        end
        if type(room) ~= "table" or type(room.room) ~= "table"
            or type(room.script_index) ~= "number" or type(room.exit_script_index) ~= "number"
            or type(room.all_enemies_defeated_script_index) ~= "number"
            or room.exit_script_index ~= room.script_index + Scripts.EXIT_SCRIPT_INDEX_OFFSET
            or room.all_enemies_defeated_script_index ~= room.script_index
                + Scripts.ALL_ENEMIES_DEFEATED_SCRIPT_INDEX_OFFSET
            or room.all_enemies_defeated_script_index >= ScriptPointers.COUNT
            or type(room.script_source) ~= "table" or type(room.exit_script_source) ~= "table"
            or type(room.all_enemies_defeated_script_source) ~= "table"
            or type(room.script_source.rom_offset) ~= "number"
            or type(room.exit_script_source.rom_offset) ~= "number"
            or type(room.all_enemies_defeated_script_source.rom_offset) ~= "number" then
            return invalid(string.format("%s room-script entry %d is malformed", decoded.header.name, index - 1))
        end
        local valid_exit = validate_story(room.exit_story, room.exit_script_source)
        if not valid_exit.ok then return valid_exit end
        local valid_defeated = validate_story(room.all_enemies_defeated_story, room.all_enemies_defeated_script_source)
        if not valid_defeated.ok then return valid_defeated end
        if room.setup_program then
            local valid_program = RoomSetupProgram.validate(room.setup_program)
            if not valid_program.ok then return invalid(valid_program.error) end
            if room.setup_program.start ~= room.script_source.rom_offset then
                return invalid("room setup program start disagrees with its script source")
            end
            local partial = room.setup_program.unsupported
            if (partial == nil) ~= (room.unsupported == nil)
                or partial and (partial.opcode ~= room.unsupported.opcode or partial.at ~= room.unsupported.at) then
                return invalid("room setup program and unsupported opcode disagree")
            end
        elseif room.unsupported == nil then
            return invalid("room script has neither a decoded setup program nor an unsupported opcode")
        end
        if room.unsupported then
            local expected = RoomSetupProgram.story_entries(room.setup_program, room.unsupported)
            if type(room.story_entries) ~= "table" or #room.story_entries ~= #expected
                or type(room.story_programs) ~= "table" then
                return invalid("room story entries do not follow the setup prefix's hand-off")
            end
            for index, entry in ipairs(room.story_entries) do
                if type(entry) ~= "table" or entry.rom_offset ~= expected[index] then
                    return invalid("room story entries do not follow the setup prefix's hand-off")
                end
                local story_program = room.story_programs[entry.rom_offset]
                if story_program then
                    local valid_story = RoomStoryProgram.validate(story_program)
                    if not valid_story.ok then return invalid(valid_story.error) end
                end
            end
        elseif room.story_entries ~= nil or room.story_programs ~= nil then
            return invalid("room without an unsupported setup opcode has story data")
        end
        if room.unsupported and (type(room.unsupported) ~= "table" or type(room.unsupported.opcode) ~= "number"
            or room.unsupported.opcode ~= math.floor(room.unsupported.opcode)
            or room.unsupported.opcode < 0 or room.unsupported.opcode > 0xFF
            or type(room.unsupported.at) ~= "number"
            or room.unsupported.at ~= math.floor(room.unsupported.at)
            or room.unsupported.at < room.script_source.rom_offset
            or room.unsupported.at - room.script_source.rom_offset >= RoomSetupProgram.MAX_BYTES) then
            return invalid("room script unsupported opcode is malformed")
        end
        ::continue::
    end
    return { ok = true }
end

return Scripts
