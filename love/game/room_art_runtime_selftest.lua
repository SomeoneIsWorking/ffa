local RoomArtRuntime = require("love.game.room_art_runtime")

local Selftest = {}

function Selftest.run()
    local art = { metatiles = { {}, {} }, metatile_count = 2, rooms = {}, map = 0x00, width = 16, height = 16 }
    for room_index = 1, 256 do
        art.rooms[room_index] = {}
        for tile = 1, 80 do art.rooms[room_index][tile] = 0 end
    end
    local runtime = assert(RoomArtRuntime.new(art))
    local changed = assert(runtime:set_tile(2, 3, 4, 5, 1))
    assert(changed.mutation.previous == 0 and changed.mutation.metatile == 1)
    assert(changed.mutation.version == 1 and runtime:current() == changed.art)
    assert(changed.art.rooms[3 * 16 + 2 + 1][5 * 10 + 4 + 1] == 1)
    assert(art.rooms[3 * 16 + 2 + 1][5 * 10 + 4 + 1] == 0)
    assert(not runtime:set_tile(2, 3, 10, 0, 1).ok)
    assert(not runtime:set_tile(2, 3, 0, 0, 2).ok)
    return true
end

return Selftest
