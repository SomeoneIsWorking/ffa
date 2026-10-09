-- Which FFA picture each terrain surface shows, by AoM's class of the surface (the terrain's top and
-- face rows, tools/aom_surfaces.py) and of each picture (love/render/picture_classes.lua). FFA's camera
-- sees a point at source row z - y, so:
-- * a surface shows the picture FFA drew where it sees the surface when that picture is of the
--   surface's class; a top at level L of cell (x, z) is seen at (x, z - L), a side band at height y
--   at (x, front - y) where front is the side's south edge;
-- * otherwise the picture of the class nearest that place (an upright one first for a side, a flat
--   one first for a top), its room first; otherwise the cell's own picture;
-- * a top's class is its cell's AoM top, a tree's being the ground nearest it; a side's is its cell's
--   AoM face, else its top; a side down to the diorama base is the base.
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local PictureClasses = require("love.render.picture_classes")
local SurfaceModels = require("love.render.surface_models")

local TerrainPictures = {}
TerrainPictures.__index = TerrainPictures

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
local FACE = "-face"
-- Trees stand as models; the ground under them is painted.
local MODEL_CLASS = SurfaceModels.CLASS

local function key(x, z)
    return x * 65536 + z
end

local function room_key(x, z)
    return key(math.floor(x / ROOM_WIDTH), math.floor(z / ROOM_HEIGHT))
end

local function add(lists, list_key, entry)
    lists[list_key] = lists[list_key] or {}
    local list = lists[list_key]
    list[#list + 1] = entry
end

-- `classes` is love/render/picture_classes.lua's class per picture.
function TerrainPictures.new(world, art, classes)
    local pictures = setmetatable({ classes = classes, ids = {}, map_class = {}, room_class = {}, room_tops = {},
        tops = {} }, TerrainPictures)
    for _, cell in ipairs(world.cells) do
        local entry = { x = cell.x, z = cell.z, id = TerrainArtGeometry.source_metatile(art, cell.x, cell.z) }
        pictures.ids[key(cell.x, cell.z)] = entry.id
        local class = classes[entry.id]
        if class then
            add(pictures.map_class, class, entry)
            add(pictures.room_class, room_key(cell.x, cell.z) .. class, entry)
        end
        if cell.top and cell.top ~= MODEL_CLASS then
            add(pictures.room_tops, room_key(cell.x, cell.z), cell)
        end
    end
    return pictures
end

local function nearest(list, x, z)
    local best, best_rank
    for _, entry in ipairs(list or {}) do
        local distance = math.abs(entry.x - x) + math.abs(entry.z - z)
        if not best or distance < best_rank or (distance == best_rank
            and (entry.z < best.z or (entry.z == best.z and entry.x < best.x))) then
            best, best_rank = entry, distance
        end
    end
    return best
end

-- The picture of `class` nearest (x, z): the room of (x, z) first, then the map.
function TerrainPictures:_nearest(class, x, z)
    local found = nearest(self.room_class[room_key(x, z) .. class], x, z) or nearest(self.map_class[class], x, z)
    return found and found.id
end

-- The picture FFA draws at source cell (x, z) when it is of `class`, upright or not.
function TerrainPictures:_seen_at(class, x, z)
    local id = self.ids[key(x, z)]
    local own = id and self.classes[id]
    if own and PictureClasses.base(own) == class then return id end
    return nil
end

-- A top's class: its AoM top, or for a tree the nearest ground's in its room.
function TerrainPictures:_top_class(cell)
    if cell.top ~= MODEL_CLASS then return cell.top end
    local ground = nearest(self.room_tops[room_key(cell.x, cell.z)], cell.x, cell.z)
    return ground and ground.top
end

-- The picture a cell's top shows.
function TerrainPictures:top(cell)
    local at = key(cell.x, cell.z)
    local top = self.tops[at]
    if not top then
        local class = self:_top_class(cell)
        local seen_z = cell.z - math.floor(cell.level + 0.5)
        top = class and (self:_seen_at(class, cell.x, seen_z) or self:_nearest(class, cell.x, seen_z)
            or self:_nearest(class .. FACE, cell.x, seen_z)) or self.ids[at]
        self.tops[at] = top
    end
    return top
end

-- The bands a side shows, top edge first: { id, y0, y1, v0, v1 } with v the picture rows shown.
-- `base` is the diorama base slot.
function TerrainPictures:side(surface, base)
    local y0, y1 = surface.y0, surface.y1
    if surface.edge then return { { id = base, y0 = y0, y1 = y1, v0 = 0, v1 = 1 } } end
    local cell = surface.cell
    local class = cell.face or self:_top_class(cell)
    local front = surface.facing == "north" and cell.z or cell.z + 1
    local bands = {}
    -- Source rows run down the picture as height falls: row r covers heights front - r - 1 .. front - r.
    local source = front - y1
    while source < front - y0 do
        local row = math.floor(source)
        local next_source = math.min(row + 1, front - y0)
        local id = class and (self:_seen_at(class, cell.x, row) or self:_nearest(class .. FACE, cell.x, row)
            or self:_nearest(class, cell.x, row)) or self:top(cell)
        bands[#bands + 1] = { id = id, y0 = front - next_source, y1 = front - source,
            v0 = source - row, v1 = next_source - row }
        source = next_source
    end
    return bands
end

return TerrainPictures
