local MapAssets = require("love.assets.map00_collision")
local MapCollision = require("love.game.map00_tile_collision")
local AttackCollision = require("love.game.attack_object_tile_collision")

local Selftest = {}

local function fixture_rom(attribute)
    local bytes = {}
    for index = 1, 0x40000 do bytes[index] = string.char(0) end
    local function put(offset, value)
        bytes[offset + 1] = string.char(value)
    end
    local function put_u16(offset, value)
        put(offset, value % 256)
        put(offset + 1, math.floor(value / 256))
    end
    local header = 0x20000
    put_u16(header + 3, 0x4100)
    put(header + 5, 1)
    put(header + 6, 9)
    put_u16(header + 7, 0x4200)
    local metatiles = 0x20100
    put(metatiles + 4, attribute % 256)
    put(metatiles + 5, math.floor(attribute / 256))
    local rooms = 0x24200
    put(rooms, 0)
    put(rooms + 1, 2)
    put(rooms + 2, 16)
    put(rooms + 3, 16)
    for room = 0, 255 do put_u16(rooms + 4 + room * 4 + 2, 0x4700) end
    for index = 0, 39 do put(0x24700 + index, 0x80) end
    return table.concat(bytes)
end

function Selftest.run()
    local decoded, decode_error = MapAssets.decode(fixture_rom(0x0100))
    assert(decoded, decode_error)
    assert(#decoded.rooms == 256 and #decoded.rooms[1] == 80)
    local collision = MapCollision.new(decoded, 7, 5)
    local allowed = collision:projectile_allows(0x4A, { x = 6, y = 7 })
    assert(allowed.ok and allowed.allowed and allowed.reason == "mode_2")

    local floor_calls = 0
    local attack_collision = AttackCollision.new(decoded,
        function() return { x = 7, z = 5 } end,
        function(_, probe) floor_calls = floor_calls + 1; return probe.y == 3 and 3 or nil end)
    local placed = attack_collision:preflight(0x4A, { x = 48, y = 64 }, { x = 72, y = 3, z = 43 })
    assert(placed.ok and placed.allowed and placed.source_tile.x == 6 and placed.source_tile.y == 7
        and placed.authored_probe.x == 73.5 and placed.authored_probe.z == 43.5)

    local blocked_collision, blocked_error = MapAssets.decode(fixture_rom(0))
    assert(blocked_collision, blocked_error)
    local blocked = AttackCollision.new(blocked_collision,
        function() return { x = 7, z = 5 } end,
        function() error("source-blocked attack must not query authored floor") end)
    local source_blocked = blocked:preflight(0x4A, { x = 48, y = 64 }, { x = 72, y = 3, z = 43 })
    assert(source_blocked.ok and not source_blocked.allowed and source_blocked.reason == "mode_2")
    return true
end

return Selftest
