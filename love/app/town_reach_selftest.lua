-- The census-proven rooms drafted from AoM (docs/aom-correspondence.md) through the App: each route
-- places the player where FFA's own `$F4` lands it and walks the authored ground from there.
local Activation = require("love.app.room_story_activation_selftest")
local Reach = require("love.game.navigation_reach")
local RoomLoad = require("love.app.room_load")

local Selftest = {}

-- `from` is the touch whose load lands at `cell` (tools/aom_correspondence_probe.lua); `rooms` must
-- all be walked into from the landing.
local ROUTES = {
    { name = "Wendel", from = "00(13,12) touch (4,4)", map = 0x0E, room = { 1, 7 }, cell = { 6, 7 },
        rooms = { { 0, 6 }, { 1, 6 }, { 2, 6 }, { 0, 7 }, { 1, 7 }, { 2, 7 } } },
    { name = "Jadd", from = "00(1,8) touch (4,3)", map = 0x0E, room = { 1, 5 }, cell = { 4, 7 },
        rooms = { { 0, 3 }, { 1, 3 }, { 2, 3 }, { 0, 4 }, { 1, 4 }, { 2, 4 }, { 0, 5 }, { 1, 5 }, { 2, 5 } } },
    { name = "the Kraken arena", from = "00(0,14) touch (7,2)", map = 0x01, room = { 1, 7 }, cell = { 8.5, 3.5 },
        rooms = { { 1, 7 } } },
    { name = "the Kraken arena's cave mouth", from = "0B(3,2) touch (8,1)", map = 0x01, room = { 0, 7 },
        cell = { 1.5, 2 }, rooms = { { 0, 7 } } },
}

local function label(map, room)
    return string.format("$%02X(%d,%d)", map, room[1], room[2])
end

-- RoomLoad.player_source's inverse: the `$F3`/`$F4` tile whose landing is `cell`.
local function tile_of(cell)
    return cell[1] * 2 - 1, cell[2] * 2 - 2
end

local function walk(app, route)
    local tile_x, tile_y = tile_of(route.cell)
    local placed = RoomLoad.place(app, { map = route.map, room_x = route.room[1], room_y = route.room[2],
        tile_x = tile_x, tile_y = tile_y })
    assert(placed.ok and not placed.offstage, string.format("%s's load from %s must land on authored ground: %s",
        route.name, route.from, tostring(placed.error)))
    local reached = {}
    for _, node in pairs(Reach.search(app.world, app.prop_collision, app.simulation.position)) do
        local room = app.world:room_position(node.position)
        reached[room.x .. "," .. room.z] = true
    end
    for _, room in ipairs(route.rooms) do
        assert(reached[room[1] .. "," .. room[2]], string.format("%s: the landing from %s does not walk into %s",
            route.name, route.from, label(route.map, room)))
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
