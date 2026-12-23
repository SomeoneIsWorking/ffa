local Scripts = require("love.assets.room_scripts")
local MapHeader = require("love.assets.map_header")
local Spawn = require("love.assets.npc_spawn")
local Context = require("love.game.room_npc_context")
local Transaction = require("love.game.room_spawn_transaction")
local Coordinates = require("love.game.room_spawn_coordinates")
local RoomRoster = require("love.game.room_npc_roster")
local Placement = require("love.game.room_spawn_placement")
local Terrain = require("love.world.terrain")

local Selftest = {}

local function put(bytes, offset, value)
    bytes[offset + 1] = string.char(value)
end

local function put_u16(bytes, offset, value)
    put(bytes, offset, value % 256)
    put(bytes, offset + 1, math.floor(value / 256))
end

local function decoder_rom()
    local bytes = {}
    for index = 1, 0x40000 do bytes[index] = "\0" end
    -- Map $00's header names a 16x16 RLE room table at 05:4000 whose rooms all run script 0.
    local map_header = MapHeader.bank_offset(MapHeader.BANK, MapHeader.ADDRESS)
    put_u16(bytes, map_header, 0x4000)
    put_u16(bytes, map_header + 3, 0x4100)
    put(bytes, map_header + 5, 1)
    put(bytes, map_header + 6, 0x05)
    put_u16(bytes, map_header + 7, 0x4000)
    local room_table = MapHeader.bank_offset(0x05, 0x4000)
    for index, value in ipairs({ MapHeader.ENCODING_RLE, 3, 16, 16 }) do put(bytes, room_table + index - 1, value) end
    for room = 0, 255 do
        put_u16(bytes, room_table + 4 + room * 4, 0x5000)
        put_u16(bytes, room_table + 6 + room * 4, 0x5003)
    end
    -- Script table: SCRIPT_IDX 0, then an empty touch-trigger list.
    put_u16(bytes, MapHeader.bank_offset(0x05, 0x5000), 0)
    put(bytes, MapHeader.bank_offset(0x05, 0x5002), 0xFF)
    local pointers = require("love.assets.script_pointers")
    for index = 0, pointers.COUNT - 1 do put_u16(bytes, pointers.FILE_OFFSET + index * 2, 0x03DF) end
    local script = 0x0D * 0x4000 + 0x03DF
    for index, value in ipairs({ 0x08, 0x87, 0x00, 0x06, 0xFC, 0x00, 0xFD, 0x00, 0xFD, 0x01, 0x00 }) do
        put(bytes, script + index - 1, value)
    end
    local spawn = Spawn.FILE_OFFSET
    local header = 0x03 * 0x4000 + 0x3440
    for row = 0, Spawn.ROW_COUNT - 1 do
        for column = 0, 2 do put_u16(bytes, spawn + (row * 3 + column) * 2, 0x7440) end
    end
    put(bytes, header, 1)
    put(bytes, header + 1, 1)
    for index = 0, 3 do put(bytes, header + 2 + index, 0x10 + index) end
    -- spawnNpcsFromTable 03:4533 loads E (tile X) and then D (tile Y).
    put(bytes, header + 6, 5)
    put(bytes, header + 7, 4)
    return table.concat(bytes)
end

function Selftest.run()
    local player_tile, projection_error = RoomRoster.player_tile(Terrain.new(),
        { x = 77, z = 44.5 })
    assert(player_tile, projection_error)
    assert(player_tile.x == 13 and player_tile.y == 7,
        "room placement must use room-local source pixels and source nearest-tile offsets")
    local adjacent_tile = assert(RoomRoster.player_tile(Terrain.new(), { x = 87, z = 44.5 }))
    assert(adjacent_tile.x == player_tile.x and adjacent_tile.y == player_tile.y,
        "the same room-local player offset must yield the same source tile in another room")
    local invalid_tile, invalid_error = RoomRoster.player_tile(Terrain.new(), { x = -1, z = 44.5 })
    assert(invalid_tile == nil and invalid_error == "room NPC player position has no source projection")
    local placement = Placement.new({ ground_at = function() return 0 end }, nil,
        { [0x10] = { collision_byte = 2 } }, { x = 7, z = 5 })
    local near = placement:allow(0x10, { x = 13, y = 7 }, player_tile)
    local far = placement:allow(0x10, { x = 17, y = 7 }, player_tile)
    assert(near.ok and not near.allowed and near.reason == "player_proximity")
    assert(far.ok and far.allowed)
    local rom = decoder_rom()
    local scripts, script_error = Scripts.decode(rom, 0x00)
    assert(scripts, script_error)
    assert(Scripts.validate(scripts).ok and #scripts.rooms == 256)
    local room = Scripts.record(scripts, { x = 7, z = 5 })
    assert(room.room.x == 7 and room.room.z == 5 and room.script_index == 0
        and room.setup_program and #room.setup_program.instructions == 5
        and room.setup_program.instructions[1].op == "if_flags"
        and room.setup_program.instructions[1].conditions[1] == 0x87)
    local spawn, spawn_error = Spawn.decode(rom)
    assert(spawn, spawn_error)
    assert(Spawn.validate(spawn).ok and spawn.rows[1][1].choices[1] == 0x10
        and spawn.rows[1][1].locations[1].x == 5 and spawn.rows[1][1].locations[1].y == 4)

    local progression = { get_script_flag = function(_, index) return { ok = true, set = index == 7 } end }
    local random = { next_byte = function() return 0 end }
    local context = Context.new(scripts, spawn, progression, random)
    local inactive = assert(context:activate({ x = 7, z = 5 }))
    assert(inactive.ok and inactive.active == false)
    local active_progression = { get_script_flag = function() return { ok = true, set = false } end }
    local active_context = Context.new(scripts, spawn, active_progression, random)
    local activation = assert(active_context:activate({ x = 7, z = 5 }))
    assert(activation.ok and activation.active and activation.spawn_types[1] == 0x10)

    local coordinate = Coordinates.to_authored({ x = 7, z = 5 }, { x = 4, y = 5 })
    assert(coordinate.ok and coordinate.position_xz.x == 72.5 and coordinate.position_xz.z == 43.5)
    local transaction = Transaction.new(spawn, random)
    local created = 0
    local result = transaction:execute(activation, { x = 0, y = 0 },
        function() return { ok = true, allowed = true } end,
        function(request) created = created + 1; assert(request.npc_type == 0x10); return { ok = true } end)
    assert(result.ok and created == 2 and #result.requests == 2)
    -- A beach with one free tile left still gets its actor, however late the draw comes; none at all is refused.
    local draws, column = 0, { locations = {}, random_location = true }
    local patient = Transaction.new(spawn, { next_byte = function() return 3 end })
    local found = patient:_tile_for_spawn(0x10, column, 0, { x = 0, y = 0 }, function()
        draws = draws + 1
        return { ok = true, allowed = draws == 2000 }
    end)
    assert(found.ok and draws == 2000)
    assert(not patient:_tile_for_spawn(0x10, column, 0, { x = 0, y = 0 },
        function() return { ok = true, allowed = false } end).ok)
    return true
end

return Selftest
