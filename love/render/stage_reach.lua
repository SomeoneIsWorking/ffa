-- How far up the ground of a hand-designed stage reaches round a cell, and which cells are alike all over: what lies in the open has
-- one light and one distance to the bank, and needs few triangles. Part of love/render/stage_geometry.lua's builder.
local Stage = require("love.world.stage")

local Builder = {}

-- The most the ground reaches in a cell; math.huge where something is built on it, whose height `Builder:height` knows. `bank` leaves
-- out what hangs over the water.
local function reaches(self, x, z, bank)
    local at = Stage.key(x, z)
    local cell = self.stage.cells[at]
    if not cell or bank and cell.area.growth == "hull" then return -math.huge end
    if self.huts[at] or self.castles[at] or self.masses[at] then return math.huge end
    local bend, most = self:bend(x, z), cell.area.level
    if cell.cut then most = math.max(most, cell.cut.level) end
    if bend then most = math.max(most, bend.cut.level) end
    if cell.rises then
        local rise = 0
        for _, corners in pairs(cell.rises) do rise = math.max(rise, corners[1], corners[2], corners[3], corners[4]) end
        most = most + rise
    end
    return most
end

function Builder:peak(x, z, bank)
    local known, at = bank and self.banks or self.peaks, Stage.key(x, z)
    local most = known[at]
    if not most then
        most = reaches(self, x, z, bank)
        known[at] = most
    end
    return most
end

-- The most it reaches in a cell and the eight round it: what lies as high in the open need not look round itself.
function Builder:summit(x, z, bank)
    local known, at = bank and self.shores or self.summits, Stage.key(x, z)
    local most = known[at]
    if not most then
        most = -math.huge
        for dz = -1, 1 do
            for dx = -1, 1 do most = math.max(most, self:peak(x + dx, z + dz, bank)) end
        end
        known[at] = most
    end
    return most
end

-- The one height a cell has all over, false where it has several.
function Builder:even(x, z)
    local at = Stage.key(x, z)
    local known = self.evens[at]
    if known == nil then
        local cell = self.stage.cells[at]
        known = cell ~= nil and not cell.corner and not cell.rises and not self:bend(x, z) and not self.huts[at] and not self.castles[at]
            and not self.masses[at] and cell.area.level
        self.evens[at] = known
    end
    return known
end

-- Whether a cell is level, square ground or water in the open, alike in every point of it.
function Builder:plain(x, z)
    local at = Stage.key(x, z)
    local known = self.plains[at]
    if known == nil then
        local stage, cell = self.stage, self.stage.cells[at]
        known = cell ~= nil and not stage.indoors and not stage.gloom and not cell.corner and not cell.rises and not self:bend(x, z)
            and self:summit(x, z) <= cell.area.level
        self.plains[at] = known
    end
    return known
end

-- The top of a plain cell as polygons in cell fractions: as few as leave every corner of the cells beside it a corner of its own, so
-- that no gap shows between them. `evenly(x, z)` tells whether the cell there is drawn so too, on the same ground.
function Builder:plain_polygons(x, z, squares, evenly)
    local north, east, south, west = evenly(x, z - 1), evenly(x + 1, z), evenly(x, z + 1), evenly(x - 1, z)
    if north and east and south and west then return { { { 0, 0 }, { 1, 0 }, { 1, 1 } }, { { 0, 0 }, { 1, 1 }, { 0, 1 } } } end
    local polygons = {}
    local function side(whole, x0, z0, x1, z1)
        local parts = whole and 1 or squares
        for part = 0, parts - 1 do
            local a, b = part / parts, (part + 1) / parts
            polygons[#polygons + 1] = { { x0 + (x1 - x0) * a, z0 + (z1 - z0) * a }, { x0 + (x1 - x0) * b, z0 + (z1 - z0) * b }, { 0.5, 0.5 } }
        end
    end
    side(north, 0, 0, 1, 0)
    side(east, 1, 0, 1, 1)
    side(south, 1, 1, 0, 1)
    side(west, 0, 1, 0, 0)
    return polygons
end

return Builder
