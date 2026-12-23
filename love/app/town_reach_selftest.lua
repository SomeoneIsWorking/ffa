-- The rooms of map $0E, and those drafted from AoM (docs/aom-correspondence.md), through the App: each route
-- places the player where FFA's own `$F4` lands it and walks the authored ground from there.
local Activation = require("love.app.room_story_activation_selftest")
local Reach = require("love.game.navigation_reach")
local RoomLoad = require("love.app.room_load")

local Selftest = {}

-- `from` is the touch whose load lands at `cell` (tools/aom_correspondence_probe.lua); `rooms` must
-- all be walked into from the landing. `tile` is the `$F4`'s own tile in place of the cell, and `exits` are picture cells of
-- the map whose touch leads on: the walk must come beside each.
local ROUTES = {
    { name = "Wendel", from = "00(13,12) touch (4,4)", map = 0x0E, room = { 1, 7 }, cell = { 6, 7 },
        rooms = { { 0, 6 }, { 1, 6 }, { 2, 6 }, { 0, 7 }, { 1, 7 }, { 2, 7 } } },
    { name = "Jadd", from = "00(1,8) touch (4,3)", map = 0x0E, room = { 1, 5 }, cell = { 4, 7 },
        rooms = { { 0, 3 }, { 1, 3 }, { 2, 3 }, { 0, 4 }, { 1, 4 }, { 2, 4 }, { 0, 5 }, { 1, 5 }, { 2, 5 } } },
    { name = "the Kraken arena", from = "00(0,14) touch (7,2)", map = 0x01, room = { 1, 7 }, cell = { 8.5, 3.5 },
        rooms = { { 1, 7 } } },
    { name = "the Kraken arena's cave mouth", from = "0B(3,2) touch (8,1)", map = 0x01, room = { 0, 7 },
        cell = { 1.5, 2 }, rooms = { { 0, 7 } } },
    { name = "Menos", from = "00(4,9) touch", map = 0x0E, room = { 5, 3 }, tile = { 13, 12 },
        rooms = { { 5, 3 }, { 6, 3 } }, exits = { { 53, 26 }, { 57, 28 }, { 65, 26 }, { 67, 28 }, { 56, 31 }, { 57, 31 } } },
    { name = "the airship by its chain", from = "00(6,9) touch", map = 0x0E, room = { 6, 2 }, tile = { 12, 12 },
        rooms = { { 5, 0 }, { 6, 0 }, { 7, 0 }, { 5, 1 }, { 6, 1 }, { 7, 1 }, { 6, 2 } }, exits = { { 54, 10 } } },
    -- Crates part her deck in FFA too: the bow is reached through the hold.
    { name = "the airship's bow", from = "02(0,2) touch", map = 0x0E, room = { 3, 1 }, tile = { 4, 2 },
        rooms = { { 2, 0 }, { 3, 0 }, { 4, 0 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 3, 2 }, { 4, 2 } }, exits = { { 32, 9 } } },
    { name = "Iflyte's hall", from = "0D(4,0) touch", map = 0x0E, room = { 1, 2 }, tile = { 10, 2 },
        rooms = { { 0, 2 }, { 1, 2 } }, exits = { { 15, 17 } } },
    { name = "the Lich's hollow", from = "0C(0,7) touch", map = 0x0E, room = { 3, 5 }, tile = { 16, 1 },
        rooms = { { 3, 4 }, { 3, 5 } }, exits = { { 38, 40 } } },
    { name = "the snow bridge", from = "0B(2,0) touch", map = 0x0E, room = { 4, 4 }, tile = { 4, 4 },
        rooms = { { 4, 4 }, { 5, 4 } }, exits = { { 42, 34 }, { 57, 33 } } },
    { name = "the cloud ledge", from = "0A(1,4) touch", map = 0x0E, room = { 4, 5 }, tile = { 2, 8 },
        rooms = { { 4, 5 }, { 5, 5 } }, exits = { { 41, 44 }, { 58, 42 } } },
    { name = "the chasm bridge", from = "08(6,2) touch", map = 0x0E, room = { 3, 6 }, tile = { 8, 5 },
        rooms = { { 3, 6 }, { 4, 6 }, { 5, 6 } }, exits = { { 34, 50 }, { 55, 48 } } },
    { name = "the buried court", from = "00(7,0) touch", map = 0x0E, room = { 7, 7 }, tile = { 14, 2 },
        rooms = { { 5, 7 }, { 6, 7 }, { 7, 7 } }, exits = { { 77, 56 }, { 51, 63 } } },
}

local function label(map, room)
    return string.format("$%02X(%d,%d)", map, room[1], room[2])
end

-- RoomLoad.player_source's inverse: the `$F3`/`$F4` tile whose landing is `cell`.
local function tile_of(cell)
    return cell[1] * 2 - 1, cell[2] * 2 - 2
end

local function walk(app, route)
    local tile_x, tile_y
    if route.tile then tile_x, tile_y = route.tile[1], route.tile[2] else tile_x, tile_y = tile_of(route.cell) end
    local placed = RoomLoad.place(app, { map = route.map, room_x = route.room[1], room_y = route.room[2],
        tile_x = tile_x, tile_y = tile_y })
    assert(placed.ok and not placed.offstage, string.format("%s's load from %s must land on authored ground: %s",
        route.name, route.from, tostring(placed.error)))
    local reached, beside = {}, {}
    for _, node in pairs(Reach.search(app.world, app.prop_collision, app.simulation.position)) do
        local room = app.world:room_position(node.position)
        reached[room.x .. "," .. room.z] = true
        for index, exit in ipairs(route.exits or {}) do
            local dx, dz = node.position.x - exit[1] - 0.5, node.position.z - exit[2] - 0.5
            if dx * dx + dz * dz <= 1.3 then beside[index] = true end
        end
    end
    for _, room in ipairs(route.rooms) do
        assert(reached[room[1] .. "," .. room[2]], string.format("%s: the landing from %s does not walk into %s",
            route.name, route.from, label(route.map, room)))
    end
    for index, exit in ipairs(route.exits or {}) do
        assert(beside[index], string.format("%s: the landing from %s does not walk to the way out at %d,%d", route.name, route.from, exit[1], exit[2]))
    end
    return #route.rooms
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    local walked = {}
    for _, route in ipairs(ROUTES) do
        walked[#walked + 1] = string.format("%s %d", route.name, walk(app, route))
    end
    print("town reach: the census-proven rooms walk from FFA's own landings (rooms reached: "
        .. table.concat(walked, ", ") .. ")")
    return true
end

return Selftest
