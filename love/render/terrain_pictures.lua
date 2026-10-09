-- Which FFA picture each terrain surface shows, by the role love/world/metatile_kinds.lua gives the
-- cell's metatile. No picture is copied down a face:
-- * a top shows its cell's picture, unless that picture stands up elsewhere (model, upright,
--   hanging); then it shows the nearest fill picture of its room, one at its own level first;
-- * a side shows an upright picture once, one unit tall at its foot: the lower cell's in front of a
--   south face, else the cell's own; a hanging picture covers the whole side from its top edge;
-- * the rest of a side is the material of the cell's top, one picture per unit from the top edge;
-- * a side down to the diorama base is the base.
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local TerrainPictures = {}
TerrainPictures.__index = TerrainPictures

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
local STANDS_ELSEWHERE = { model = true, upright = true, hanging = true }

local function key(x, z)
    return x * 65536 + z
end

function TerrainPictures.new(world, art, kinds)
    local pictures = setmetatable({ art = art, kinds = kinds, cells = {}, ids = {}, tops = {} }, TerrainPictures)
    for _, cell in ipairs(world.cells) do
        local at = key(cell.x, cell.z)
        pictures.cells[at] = cell
        pictures.ids[at] = TerrainArtGeometry.source_metatile(art, cell.x, cell.z)
    end
    return pictures
end

function TerrainPictures:role(id)
    return self.kinds:role(self.art.map, id, self.art.attributes[id + 1])
end

-- The nearest fill picture in the cell's room: same level first, then by distance, then row-major.
function TerrainPictures:_fill(cell)
    local room_x, room_z = math.floor(cell.x / ROOM_WIDTH), math.floor(cell.z / ROOM_HEIGHT)
    local best, best_rank
    for z = room_z * ROOM_HEIGHT, room_z * ROOM_HEIGHT + ROOM_HEIGHT - 1 do
        for x = room_x * ROOM_WIDTH, room_x * ROOM_WIDTH + ROOM_WIDTH - 1 do
            local at = key(x, z)
            local other, id = self.cells[at], self.ids[at]
            if other and self:role(id) == "fill" then
                local rank = (other.level == cell.level and 0 or 1000) + math.abs(x - cell.x) + math.abs(z - cell.z)
                if not best_rank or rank < best_rank then best, best_rank = id, rank end
            end
        end
    end
    return assert(best, string.format("map $%02x room (%d,%d) has no fill picture for cell (%d,%d)",
        self.art.map, room_x, room_z, cell.x, cell.z))
end

-- The picture a cell's top shows.
function TerrainPictures:top(cell)
    local at = key(cell.x, cell.z)
    local top = self.tops[at]
    if not top then
        local id = self.ids[at]
        top = STANDS_ELSEWHERE[self:role(id)] and self:_fill(cell) or id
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
    local own = self.ids[key(cell.x, cell.z)]
    local foot
    if surface.facing == "south" then
        local front = self.ids[key(cell.x, cell.z + 1)]
        if front and self:role(front) == "upright" then foot = front end
    end
    local own_role = self:role(own)
    if not foot and own_role == "upright" then foot = own end
    if not foot and own_role == "hanging" then
        return TerrainPictures._repeated(own, y0, y1)
    end
    local material_bottom = foot and math.min(y1, y0 + 1) or y0
    local bands = TerrainPictures._repeated(self:top(cell), material_bottom, y1)
    if foot then
        local height = material_bottom - y0
        bands[#bands + 1] = { id = foot, y0 = y0, y1 = material_bottom, v0 = 1 - height, v1 = 1 }
    end
    return bands
end

-- One picture per unit from y1 down to y0, its first row at each band's top.
function TerrainPictures._repeated(id, y0, y1)
    local bands = {}
    local top = y1
    while top > y0 do
        local bottom = math.max(y0, top - 1)
        bands[#bands + 1] = { id = id, y0 = bottom, y1 = top, v0 = 0, v1 = top - bottom }
        top = bottom
    end
    return bands
end

return TerrainPictures
