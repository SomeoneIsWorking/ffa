-- One hand of love/render/stage_workshop.lua: a thread that builds chunks of hand-designed stages from the game's files and the
-- player's ROM, as the orders come in.
local orders, results, rom, order_of_maps = ...
require("love.data")
require("love.filesystem")

local Dungeon = require("love.world.dungeon")
local GameFiles = require("love.app.game_files")
local MapArt = require("love.assets.map_art")
local MapCollision = require("love.assets.map_collision")
local Stage = require("love.world.stage")
local StageBuild = require("love.render.stage_build")
local WorldMaps = require("love.world.world_maps")

-- The places used last, newest first: only so many keep what is worked out about them.
local KEPT = 6
local files, maps, places, dungeons = GameFiles.new(), {}, {}, nil

local function map_of(number)
    if not maps[number] then
        dungeons = dungeons or Dungeon.all(files, WorldMaps.DUNGEON_PATH)
        local stages, by_name = Stage.from_filesystem(files, WorldMaps.STAGE_PATH, number), {}
        for _, stage in ipairs(Dungeon.stages(dungeons, number, stages)) do stages[#stages + 1] = stage end
        for _, stage in ipairs(stages) do
            assert(not by_name[stage.name], "two places are called " .. stage.name)
            by_name[stage.name] = stage
        end
        maps[number] = { stages = by_name, art = assert(MapArt.decode(rom, assert(MapCollision.decode(rom, number)))) }
    end
    return maps[number]
end

local function place_of(number, name)
    for index, place in ipairs(places) do
        if place.map == number and place.name == name then
            table.insert(places, 1, table.remove(places, index))
            return place
        end
    end
    local map = map_of(number)
    local place = { map = number, name = name }
    place.field, place.chunks = StageBuild.open(assert(map.stages[name], "no place is called " .. name), map.art, map_of(WorldMaps.START_MAP).art)
    table.insert(places, 1, place)
    places[KEPT + 1] = nil
    return place
end

-- With nothing ordered it reads the maps the player may come to.
local function next_order()
    while order_of_maps[1] do
        local order = orders:pop()
        if order then return order end
        map_of(table.remove(order_of_maps, 1))
    end
    return orders:demand()
end

for order in next_order do
    if order.stop then break end
    local place = place_of(order.map, order.name)
    StageBuild.choose(place.field, order.choices)
    local chunk, answer = place.chunks[order.chunk], { id = order.id }
    if order.ground then
        answer.ground = {}
        for part, vertices in pairs(StageBuild.ground(chunk, order.ground)) do answer.ground[part] = StageBuild.pack(part, vertices) end
        answer.box = { x0 = chunk.x0, x1 = chunk.x1, z0 = chunk.z0, z1 = chunk.z1, low = chunk.low, high = chunk.high }
    end
    if order.plants then answer.plants = { plant_mesh = StageBuild.pack("plant_mesh", StageBuild.plants(chunk, order.plants)) } end
    results:push(answer)
end
