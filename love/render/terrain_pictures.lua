-- Which FFA picture each terrain surface shows. The world is AoM's shape; FFA's pixels are its
-- materials, chosen by the AoM class of the surface (the terrain's top and face rows), never by where
-- FFA's own map puts a picture, since the two layouts do not line up:
-- * a top shows the map's ground picture of its class; a cell an object stands on (tree, bush,
--   boulder, fixture) shows the ground picture of the land nearest it;
-- * a side shows the map's face picture of its class (face-row, else the top's), tiled once per
--   level from the top edge down; a house front shows once over the whole drop; a class with no
--   face picture takes the map's dominant face over a drop of a level or more and continues its top
--   down a shorter step;
-- * a side a steep climb's world path crosses shows the map's climb picture (the vine) over the climb's
--   levels;
-- * a cell without classes (a room with no AoM surfaces) shows FFA's own picture there;
-- * a side down to the diorama base is the base.
-- `classes`, `faces`, `grounds` and `climb` are love/render/picture_classes.lua's.
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local PictureClasses = require("love.render.picture_classes")

local TerrainPictures = {}
TerrainPictures.__index = TerrainPictures

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
local HOUSE = "house"

local function key(x, z)
    return x * 65536 + z
end

local function room_key(x, z)
    return key(math.floor(x / ROOM_WIDTH), math.floor(z / ROOM_HEIGHT))
end

-- An object stands on its cell; a house is its own ground (its roof).
local function standing(class)
    return PictureClasses.OBJECTS[class] and class ~= HOUSE
end

function TerrainPictures.new(world, art, classes, faces, grounds, climb)
    local pictures = setmetatable({ classes = classes, faces = faces or {}, grounds = grounds or {}, climb = climb,
        climbs = world.climbs or {}, ids = {}, room_ground = {}, tops = {} }, TerrainPictures)
    for _, cell in ipairs(world.cells) do
        pictures.ids[key(cell.x, cell.z)] = TerrainArtGeometry.source_metatile(art, cell.x, cell.z)
        if cell.top and not PictureClasses.OBJECTS[cell.top] and pictures.grounds[cell.top] then
            local room = room_key(cell.x, cell.z)
            pictures.room_ground[room] = pictures.room_ground[room] or {}
            local ground = pictures.room_ground[room]
            ground[#ground + 1] = cell
        end
    end
    return pictures
end

-- The land cell of an object's room nearest it, at the object's level first.
function TerrainPictures:_ground_near(cell)
    local best, best_rank
    for _, ground in ipairs(self.room_ground[room_key(cell.x, cell.z)] or {}) do
        local rank = math.abs(ground.x - cell.x) + math.abs(ground.z - cell.z)
            + (ground.level == cell.level and 0 or ROOM_WIDTH + ROOM_HEIGHT)
        if not best or rank < best_rank or (rank == best_rank
            and (ground.z < best.z or (ground.z == best.z and ground.x < best.x))) then
            best, best_rank = ground, rank
        end
    end
    return best
end

-- The class a cell's top is painted as.
function TerrainPictures:_ground_class(cell)
    if not standing(cell.top) then return cell.top end
    local ground = self:_ground_near(cell)
    return ground and ground.top
end

-- The picture a cell's top shows.
function TerrainPictures:top(cell)
    local at = key(cell.x, cell.z)
    local top = self.tops[at]
    if top then return top end
    local class = self:_ground_class(cell)
    top = class and (self.grounds[class] or self.faces[class]) or self.ids[at]
    self.tops[at] = top
    return top
end

-- Where a climb's world path crosses a side's edge line, along that edge; nil when it does not.
local function crossing(climb, surface)
    local vertical = surface.facing == "north" or surface.facing == "south"
    local edge = ({ north = surface.z0, south = surface.z1, west = surface.x0, east = surface.x1 })[surface.facing]
    local a0, a1, b0, b1 = climb.world_start_z, climb.world_end_z, climb.world_start_x, climb.world_end_x
    if not vertical then
        a0, a1, b0, b1 = climb.world_start_x, climb.world_end_x, climb.world_start_z, climb.world_end_z
    end
    if a0 == a1 or edge < math.min(a0, a1) or edge > math.max(a0, a1) then return nil end
    return b0 + (b1 - b0) * (edge - a0) / (a1 - a0), vertical
end

-- The steep climb whose world path crosses a side, if any.
function TerrainPictures:_climb_across(surface)
    for _, climb in ipairs(self.climbs) do
        local across, vertical = crossing(climb, surface)
        local lo, hi = surface.x0, surface.x1
        if not vertical then lo, hi = surface.z0, surface.z1 end
        if across and lo <= across and across <= hi and PictureClasses.steep(climb) then return climb end
    end
    return nil
end

-- The bands a side shows, top edge first: { id, y0, y1, v0, v1 } with v the picture rows shown.
-- `base` is the diorama base slot.
function TerrainPictures:side(surface, base)
    local y0, y1 = surface.y0, surface.y1
    if surface.edge then return { { id = base, y0 = y0, y1 = y1, v0 = 0, v1 = 1 } } end
    local cell = surface.cell
    local climb = self.climb and self:_climb_across(surface)
    local class = cell.face
    if not class or standing(class) then class = self:_ground_class(cell) end
    if class == HOUSE and self.faces[HOUSE] then
        return { { id = self.faces[HOUSE], y0 = y0, y1 = y1, v0 = 0, v1 = 1 } }
    end
    local id = class and self.faces[class]
    local vine_top, vine_bottom = -math.huge, -math.huge
    if climb then vine_top, vine_bottom = math.min(y1, climb.top), math.max(y0, climb.bottom) end
    if not id and y1 - y0 >= 1 then id = self.faces.dominant end
    id = id or self:top(cell)
    local bands = {}
    local top = y1
    while top > y0 do
        local bottom = math.max(y0, top - 1)
        local band_id = (top <= vine_top and bottom >= vine_bottom) and self.climb or id
        bands[#bands + 1] = { id = band_id, y0 = bottom, y1 = top, v0 = 0, v1 = top - bottom }
        top = bottom
    end
    return bands
end

return TerrainPictures
