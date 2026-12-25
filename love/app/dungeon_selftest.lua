-- The dungeons against FFA: every room of maps $02-$06 and $08-$0D that FFA uses is one dungeon's or a stage of its own, the kit
-- models every tile it shows, one walks exactly where FFA lets one walk, and what a file adds to a room is in nobody's way.
local Activation = require("love.app.room_story_activation_selftest")
local Dungeon = require("love.world.dungeon")
local Kit = require("love.render.kit")
local KitTiles = require("love.world.kit_tiles")
local MapHeader = require("love.assets.map_header")
local RoomScripts = require("love.assets.room_scripts")
local StageArt = require("love.render.stage_art")
local StageGeometry = require("love.render.stage_geometry")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local TileMutation = require("love.game.room_tile_mutation")
local WorldMapInstall = require("love.app.world_map_install")

local Selftest = {}

local MAPS = { 0x02, 0x03, 0x04, 0x05, 0x06, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D }
-- Things on the floor where nothing may lie over them.
local BARE = { floor = true, open = true, carpet = false }

-- What a room's file says of it that its tiles contradict.
function Selftest.dressing_faults(chunk, stage)
    local faults = {}
    for _, thing in ipairs(stage.kit.dressing) do
        for x = thing.x, thing.x + thing.width - 1 do
            local kind, below = chunk:kind(x, thing.z), chunk:kind(x, 1)
            local clear
            if Dungeon.BROAD[thing.kind] then clear = thing.x >= 1 and thing.x + thing.width <= 9 and thing.z >= 1 and thing.z + thing.depth <= 7
            elseif thing.z == 0 then clear = kind == "wall" and x >= 1 and x <= 8 and below ~= "wall" and below ~= "stairs_up"
            else clear = BARE[kind] == true end
            if not clear then faults[#faults + 1] = string.format("%s: the %s at %d,%d is where FFA has %s", stage.name, thing.kind, x, thing.z, thing.z == 0 and below or kind) end
        end
    end
    return faults
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    local faults, rooms, vertices, slowest = {}, 0, 0, 0
    for _, map in ipairs(MAPS) do
        local scripts = assert(RoomScripts.decode(rom, map))
        local entry = assert(app.world_maps:entry(map), string.format("map $%02x has no designed room", map))
        WorldMapInstall.install(app, entry)
        local art, words = entry.room_art_runtime:current(), entry.collision.metatile_attributes
        for z = 0, scripts.height - 1 do
            for x = 0, scripts.width - 1 do
                if RoomScripts.record(scripts, { x = x, z = z }) then
                    local stage = entry.world:stage_at({ x = x * 10, z = z * 8 })
                    if not stage then faults[#faults + 1] = string.format("room %02x %d,%d is nobody's", map, x, z)
                    elseif stage.kit then
                        rooms = rooms + 1
                        local chunk = Kit.chunk(StageGeometry.field(stage, StageArt.of(stage, art)))
                        local started = os.clock()
                        Kit.build(chunk, Kit.key(chunk, art))
                        slowest = math.max(slowest, os.clock() - started)
                        vertices = math.max(vertices, #chunk.solid)
                        for _, fault in ipairs(Selftest.dressing_faults(chunk, stage)) do faults[#faults + 1] = fault end
                        for row = 0, 7 do
                            for column = 0, 9 do
                                local cell_x, cell_z = x * 10 + column, z * 8 + row
                                local tile = TerrainArtGeometry.source_metatile(art, cell_x, cell_z)
                                local open = TileMutation.open_land(words[tile + 1]) or KitTiles.passage(stage.kit.tiles, tile)
                                local here = entry.world:ground_at({ x = cell_x + 0.5, z = cell_z + 0.5 }) ~= nil
                                if not stage.kit.tiles[tile] then faults[#faults + 1] = string.format("%s: the kit does not know picture $%02x", stage.name, tile) end
                                if open ~= here then faults[#faults + 1] = string.format("%s: cell %d,%d ($%02x) is %s in FFA", stage.name, column, row, tile, open and "open" or "solid") end
                            end
                        end
                    end
                end
            end
        end
    end
    for index = 1, math.min(#faults, 60) do print(faults[index]) end
    assert(#faults == 0, string.format("the dungeons have %d faults", #faults))
    print(string.format("%d dungeon rooms are modelled and walk as FFA's do; the largest has %d vertices, the slowest took %.0f ms to build", rooms, vertices, slowest * 1000))
    return true
end

return Selftest
