-- Lists FFA's room loads for tools/aom_correspondence.py through the shipping decoders: every used
-- room of every guest map, and every `$F3`/`$F4` a room's touch, entry, exit, all-defeated or door
-- story reaches, with the 8 px landing turned into room cells by RoomLoad.player_source.
--
-- stdin: the ROM path on the first line. stdout, one line each:
--   map MM W H
--   room MM X Y
--   load MM X Y KIND CX CY TM TX TY LX LZ    (CX CY: the touch cell, -1 -1 for other kinds)
--   error MM TEXT                           (a map the decoders refuse)
package.path = "./?.lua;./?/init.lua;" .. package.path
local MapHeader = require("love.assets.map_header")
local RoomScripts = require("love.assets.room_scripts")
local RoomLoad = require("love.app.room_load")

local MAP_COUNT = 16
local CELL_PIXELS = 16

local path = io.read("*l")
local file = assert(io.open(path, "rb"))
local rom = file:read("*a")
file:close()

local function loads_of(programs, emit)
    if type(programs) ~= "table" then return end
    local offsets = {}
    for offset in pairs(programs) do offsets[#offsets + 1] = offset end
    table.sort(offsets)
    for _, offset in ipairs(offsets) do
        for _, instruction in ipairs(programs[offset].instructions or {}) do
            if instruction.op == "load_room" or instruction.op == "load_room_instant" then
                emit(instruction)
            end
        end
    end
end

for map = 0, MAP_COUNT - 1 do
    local header = MapHeader.decode(rom, map)
    local decoded, decode_error = RoomScripts.decode(rom, map)
    if not header or not decoded then
        io.write(string.format("error %02x %s\n", map, tostring(decode_error)))
        goto next_map
    end
    io.write(string.format("map %02x %d %d\n", map, header.width, header.height))
    for _, record in ipairs(decoded.rooms) do
        if record.unused then goto next_room end
        local room = record.room
        io.write(string.format("room %02x %d %d\n", map, room.x, room.z))
        local function emitter(kind, cell_x, cell_y)
            return function(instruction)
                local source = RoomLoad.player_source(instruction.tile_x, instruction.tile_y)
                io.write(string.format("load %02x %d %d %s %d %d %02x %d %d %g %g\n", map, room.x, room.z, kind,
                    cell_x, cell_y, instruction.map, instruction.room_x, instruction.room_y,
                    source.x / CELL_PIXELS, source.y / CELL_PIXELS))
            end
        end
        for _, touch in ipairs(record.touch_scripts or {}) do
            if touch.story then loads_of(touch.story.programs, emitter("touch", touch.x, touch.y)) end
        end
        loads_of(record.story_programs, emitter("entry", -1, -1))
        loads_of(record.exit_story and record.exit_story.programs, emitter("exit", -1, -1))
        loads_of(record.all_enemies_defeated_story and record.all_enemies_defeated_story.programs,
            emitter("defeated", -1, -1))
        if record.doors then
            for _, story in pairs(record.doors.stories) do loads_of(story.programs, emitter("door", -1, -1)) end
        end
        ::next_room::
    end
    ::next_map::
end
