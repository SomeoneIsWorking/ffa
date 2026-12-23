-- What the stories of map $01 do to its hand-designed places: every room the game's `$F4` loads there has ground to land on, and
-- every tile a script puts down opens or shuts its cell and is drawn by the model made for it.
local Activation = require("love.app.room_story_activation_selftest")
local RoomLoad = require("love.app.room_load")
local StageArt = require("love.render.stage_art")
local StageGeometry = require("love.render.stage_geometry")
local TileMutation = require("love.game.room_tile_mutation")

local Selftest = {}

local MAP = 0x01
-- The rooms and tiles of the scripts' loads whose ground lies at an edge of FFA's picture: a stair, a wall the hero is thrown off
-- (script_02c4), and both sides of the castle's gate.
local LANDINGS = { { 0, 0, 16, 2 }, { 0, 1, 16, 12 }, { 0, 7, 2, 2 }, { 3, 6, 14, 254 }, { 4, 0, 14, 1 }, { 4, 5, 7, 12 }, { 4, 6, 7, 8 }, { 7, 5, 12, 12 } }
-- Picture cell, the tile a script puts there, and whether it shuts the cell. `flat` ones are drawn as the picture itself.
local TILES = {
    { 8, 1, 0x59, false, flat = true }, { 2, 41, 0x59, false, flat = true }, { 18, 39, 0x2F, true }, { 43, 51, 0x1F, true }, { 44, 51, 0x1F, true },
    { 44, 56, 0x6A, false, seal = true }, { 45, 56, 0x6A, false, seal = true }, { 44, 57, 0x6A, false, seal = true }, { 45, 57, 0x6A, false, seal = true },
    { 49, 61, 0x6C, true }, { 18, 58, 0x4C, false, seal = true },
}
-- A picture lying flat on the ground is two triangles.
local FLAT = 6

local function stage_of(entry, x, row)
    for _, stage in ipairs(entry.world.stages) do
        if stage:has_room(math.floor(x / 10), math.floor(row / 8)) then return stage end
    end
    error(string.format("nobody designed picture cell %d,%d", x, row))
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    for _, landing in ipairs(LANDINGS) do
        local placed = RoomLoad.place(app, { map = MAP, room_x = landing[1], room_y = landing[2], tile_x = landing[3], tile_y = landing[4] })
        assert(placed.ok, placed.error)
    end
    local entry, outdoor = app.world_maps:entry(MAP), app.world_maps:entry(0x00).room_art_runtime:current()
    local live = entry.room_art_runtime
    for _, change in ipairs(TILES) do
        local x, row, tile, shut = change[1], change[2], change[3], change[4]
        local stage, where = stage_of(entry, x, row), string.format("picture $%02x at %d,%d", tile, x, row)
        local field = StageGeometry.field(stage, StageArt.of(stage, live:current(), outdoor))
        local chunks = StageGeometry.chunks(field)
        local function vertices()
            local count = 0
            for _, chunk in ipairs(chunks) do count = count + #chunk:dressing(live:current()) end
            return count
        end
        local before = vertices()
        local changed = TileMutation.apply(live, entry.collision.metatile_attributes, entry.world, { x = math.floor(x / 10), z = math.floor(row / 8) },
            { x = x % 10, y = row % 8, tile = tile })
        assert(changed.ok, changed.error)
        assert(changed.closed == shut, where .. (shut and " leaves its cell open" or " leaves its cell shut"))
        local more = vertices() - before
        if change.seal then assert(more <= 0, where .. " leaves standing what sealed its cell")
        elseif change.flat then assert(more == FLAT, where .. " is not drawn on its ground")
        else assert(more > FLAT, where .. " has no model") end
    end
    print(string.format("map $01's stories: %d landings and %d changed tiles hold on its designed ground", #LANDINGS, #TILES))
    return true
end

return Selftest
