-- The authored world, keyed by guest map. A map is authored when data/diorama/terrain holds one of its
-- <map>-<x>-<y>.terrain rooms or data/diorama/stages one of its places; its props are data/diorama/props/<map>.props when that file exists. Adding
-- a map is data only: this registry discovers it, and the ROM side (art, collision, room scripts) is
-- decoded per map by love/app/presentation_assets.lua. The registry also holds the voxel tree that stands
-- where AoM has trees (love/render/surface_models.lua).
local Props = require("love.world.props")
local Dungeon = require("love.world.dungeon")
local PropCollision = require("love.world.prop_collision")
local Stage = require("love.world.stage")
local Terrain = require("love.world.terrain")

local WorldMaps = {}
WorldMaps.__index = WorldMaps

WorldMaps.TERRAIN_PATH = "data/diorama/terrain"
WorldMaps.STAGE_PATH = "data/diorama/stages"
WorldMaps.DUNGEON_PATH = "data/diorama/dungeons"
WorldMaps.PROPS_PATH = "data/diorama/props"
WorldMaps.VOXEL_PATH = "data/diorama/voxels"
WorldMaps.START_PATH = "data/diorama/native-start.txt"
WorldMaps.TREE = "conifer"
-- The New Game ends on the overworld: script_0536 closes the opening with $F3 to map $00 room (5,6).
WorldMaps.START_MAP = 0x00

local function fields(line)
    local result = {}
    for value in line:gmatch("%S+") do result[#result + 1] = value end
    return result
end

-- The New Game spawn data/diorama/native-start.txt names, on START_MAP.
function WorldMaps.read_spawn(fs)
    local path, text = WorldMaps.START_PATH, fs:read(WorldMaps.START_PATH)
    local spawn
    for raw in text:gmatch("[^\r\n]+") do
        local row = fields(raw:gsub("#.*", ""))
        if #row > 0 then
            assert(row[1] == "spawn" and #row == 4 and not spawn, string.format("%s accepts one spawn", path))
            spawn = { map = WorldMaps.START_MAP, x = tonumber(row[2]), z = tonumber(row[3]), y = tonumber(row[4]) }
            assert(spawn.x and spawn.z and spawn.y, path .. " contains a non-numeric value")
        end
    end
    assert(spawn, "authored terrain does not define a native spawn")
    return spawn
end

function WorldMaps.props_path(map)
    return string.format("%s/%02x.props", WorldMaps.PROPS_PATH, map)
end

-- Every authored map's terrain and props, the voxel tree, and the New Game spawn. Refuses a spawn on an
-- unauthored map.
function WorldMaps.from_filesystem(fs)
    local tree_path = WorldMaps.VOXEL_PATH .. "/" .. WorldMaps.TREE .. ".vox"
    local registry = setmetatable({ maps = {}, order = {}, tree = assert(Props.parse_vox(fs:read(tree_path), tree_path)) },
        WorldMaps)
    local dungeons = Dungeon.all(fs, WorldMaps.DUNGEON_PATH)
    local maps, known = Terrain.authored_maps(fs, WorldMaps.TERRAIN_PATH, WorldMaps.STAGE_PATH), {}
    for _, map in ipairs(maps) do known[map] = true end
    for _, dungeon in ipairs(dungeons) do
        for _, room in ipairs(dungeon.rooms) do
            if not known[room.map] then maps[#maps + 1], known[room.map] = room.map, true end
        end
    end
    table.sort(maps)
    for _, map in ipairs(maps) do
        local stages = Stage.from_filesystem(fs, WorldMaps.STAGE_PATH, map)
        for _, stage in ipairs(Dungeon.stages(dungeons, map, stages)) do stages[#stages + 1] = stage end
        local props = { entries = {} }
        local props_path = WorldMaps.props_path(map)
        if fs:exists(props_path) then
            props = assert(Props.from_filesystem(fs, props_path, WorldMaps.VOXEL_PATH))
        end
        registry.maps[map] = { map = map, world = Terrain.from_filesystem(fs, WorldMaps.TERRAIN_PATH, map, stages),
            props = props, prop_collision = PropCollision.new(props) }
        registry.order[#registry.order + 1] = map
    end
    assert(#registry.order > 0, "authored terrain does not define traversable cells")
    registry.spawn = WorldMaps.read_spawn(fs)
    assert(registry.maps[registry.spawn.map], string.format("the native spawn's map $%02x has no authored terrain",
        registry.spawn.map))
    return registry
end

-- The guest maps, those of the open land and the castle where the game begins first.
function WorldMaps:in_order()
    local maps, first = {}, { [0x00] = 1, [0x01] = 2, [0x0F] = 3, [0x0E] = 4 }
    for index, map in ipairs(self.order) do maps[index] = map end
    table.sort(maps, function(one, other) return (first[one] or 5 + one) < (first[other] or 5 + other) end)
    return maps
end

-- The authored entry for a guest map, or nil.
function WorldMaps:entry(map)
    return self.maps[map]
end

-- Whether a guest location { map, room } stands in authored terrain.
function WorldMaps:authors(location)
    local entry = self.maps[location.map]
    return entry ~= nil and entry.world:has_room(location.map, location.room)
end

return WorldMaps
