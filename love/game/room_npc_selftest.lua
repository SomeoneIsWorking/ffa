local Scripts = require("love.assets.map00_room_scripts")
local Spawn = require("love.assets.npc_spawn")
local Context = require("love.game.room_npc_context")
local Transaction = require("love.game.room_spawn_transaction")
local Coordinates = require("love.game.room_spawn_coordinates")
local MapCollision = require("love.game.map00_tile_collision")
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
    local map = Scripts.MAP_FILE_OFFSET + 4
    for room = 0, 255 do put_u16(bytes, map + room * 4, 0x5000) end
    put_u16(bytes, Scripts.MAP_BANK * 0x4000 + 0x1000, 0)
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
    put(bytes, header + 6, 4)
    put(bytes, header + 7, 5)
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
    local placement = Placement.new({ object_allows = function()
        return { ok = true, allowed = true }
    end }, { [0x10] = { collision_byte = 2 } }, { x = 7, z = 5 })
    local near = placement:allow(0x10, { x = 13, y = 7 }, player_tile)
    local far = placement:allow(0x10, { x = 17, y = 7 }, player_tile)
    assert(near.ok and not near.allowed and near.reason == "player_proximity")
    assert(far.ok and far.allowed)
    local rom = decoder_rom()
    local scripts, script_error = Scripts.decode(rom)
    assert(scripts, script_error)
    assert(Scripts.validate(scripts).ok and #scripts.rooms == 256)
    local room = scripts.rooms[88]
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
    local collision_rooms = {}
    for index = 1, 256 do
        collision_rooms[index] = {}
        for tile = 1, 80 do collision_rooms[index][tile] = 0 end
    end
    local collision = MapCollision.new({ metatile_attributes = { 0x0100 }, rooms = collision_rooms }, 7, 5)
    local object_allowed = collision:object_allows(2, 0x10, { x = 4, y = 5 })
    assert(object_allowed.ok and object_allowed.allowed and object_allowed.reason == "mode_2"
        and object_allowed.attributes == 0x0100)
    return true
end

return Selftest
