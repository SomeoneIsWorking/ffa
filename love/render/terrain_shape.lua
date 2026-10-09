-- The terrain's presented shape, the level each part of the world is drawn at. Presentation only:
-- walking keeps the world's own cell levels.
-- * A stone block (connected blocked cells on one level band that are neither water nor objects) is
--   merged into the plateau beside it: it rises to the lowest walkable neighbour above it and shows
--   that neighbour's ground. A block with no plateau above it keeps its level and shows the top most
--   of its cells have, so AoM ground authored into a cliff mass shows as that mass.
-- * A cell AoM cuts along a diagonal (its `corner`) becomes STEPS x STEPS voxel columns: those in the
--   corner's triangle, diagonal included, stand at the high side's level (the highest of the cell
--   and its two neighbours touching that corner), the rest at the low side's (the lowest of the cell
--   and its other two neighbours), so the diagonal is a voxel staircase.
-- A piece is { cell, picture, x0, x1, z0, z1, level }: the cell it belongs to, the cell whose top
-- picture it shows, its extent and its level.
local TerrainShape = {}
TerrainShape.__index = TerrainShape

TerrainShape.STEPS = 8
-- Tops that are not a stone block's.
local NOT_STONE = { water = true, tree = true, bush = true, boulder = true, house = true, fixture = true }
local BAND = 0.5
-- The neighbours touching each corner, then the two across the cell from it.
local CORNER_SIDES = {
    nw = { high = { { 0, -1 }, { -1, 0 } }, low = { { 0, 1 }, { 1, 0 } } },
    ne = { high = { { 0, -1 }, { 1, 0 } }, low = { { 0, 1 }, { -1, 0 } } },
    sw = { high = { { 0, 1 }, { -1, 0 } }, low = { { 0, -1 }, { 1, 0 } } },
    se = { high = { { 0, 1 }, { 1, 0 } }, low = { { 0, -1 }, { -1, 0 } } },
}
local NEIGHBORS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

local function key(x, z)
    return x * 65536 + z
end

local function stone(cell)
    return not cell.walkable and not NOT_STONE[cell.top]
end

-- { [key] = { level, picture } } for every cell of a merged stone block.
local function merged_blocks(world, cells)
    local merged, seen = {}, {}
    for _, start in ipairs(world.cells) do
        if stone(start) and not seen[key(start.x, start.z)] then
            local block, stack, high = {}, { start }, start.level
            seen[key(start.x, start.z)] = true
            while #stack > 0 do
                local cell = table.remove(stack)
                block[#block + 1] = cell
                high = math.max(high, cell.level)
                for _, step in ipairs(NEIGHBORS) do
                    local other = cells[key(cell.x + step[1], cell.z + step[2])]
                    if other and stone(other) and not seen[key(other.x, other.z)]
                        and math.abs(other.level - cell.level) <= BAND then
                        seen[key(other.x, other.z)] = true
                        stack[#stack + 1] = other
                    end
                end
            end
            local plateau
            for _, cell in ipairs(block) do
                for _, step in ipairs(NEIGHBORS) do
                    local other = cells[key(cell.x + step[1], cell.z + step[2])]
                    if other and other.walkable and other.level > high and (not plateau or other.level < plateau.level
                        or (other.level == plateau.level and (other.z < plateau.z
                            or (other.z == plateau.z and other.x < plateau.x)))) then
                        plateau = other
                    end
                end
            end
            local picture = plateau
            if not plateau then
                local counts = {}
                for _, cell in ipairs(block) do
                    if cell.top then
                        counts[cell.top] = (counts[cell.top] or 0) + 1
                        if not picture or counts[cell.top] > counts[picture.top] then picture = cell end
                    end
                end
            end
            for _, cell in ipairs(block) do
                if picture then
                    merged[key(cell.x, cell.z)] = { level = plateau and plateau.level or cell.level, picture = picture }
                end
            end
        end
    end
    return merged
end

function TerrainShape.new(world, steps)
    local shape = setmetatable({ steps = steps or TerrainShape.STEPS, cells = {}, levels = {}, pictures = {},
        splits = {}, pieces = {} }, TerrainShape)
    for _, cell in ipairs(world.cells) do shape.cells[key(cell.x, cell.z)] = cell end
    local merged = merged_blocks(world, shape.cells)
    for _, cell in ipairs(world.cells) do
        local at = key(cell.x, cell.z)
        local block = merged[at]
        shape.levels[at] = block and block.level or cell.level
        shape.pictures[at] = block and block.picture or cell
    end
    for _, cell in ipairs(world.cells) do shape:_add_cell(cell) end
    return shape
end

-- The extreme-level cell among `cell` and its neighbours at `offsets`, by presented level.
function TerrainShape:_extreme(cell, offsets, higher)
    local best, best_level = cell, self.levels[key(cell.x, cell.z)]
    for _, offset in ipairs(offsets) do
        local at = key(cell.x + offset[1], cell.z + offset[2])
        local level = self.levels[at]
        if level and ((higher and level > best_level) or (not higher and level < best_level)) then
            best, best_level = self.cells[at], level
        end
    end
    return best, best_level
end

-- Whether voxel column (i, j) of a split cell lies in its corner's triangle.
local function in_corner(corner, i, j, steps)
    local u = corner:sub(2, 2) == "w" and i or steps - 1 - i
    local v = corner:sub(1, 1) == "n" and j or steps - 1 - j
    return u + v <= steps - 1
end

function TerrainShape:_add_cell(cell)
    local at = key(cell.x, cell.z)
    local sides = cell.corner and CORNER_SIDES[cell.corner]
    if sides then
        local high, high_level = self:_extreme(cell, sides.high, true)
        local low, low_level = self:_extreme(cell, sides.low, false)
        if high_level > low_level then
            self.splits[at] = { corner = cell.corner, high = high_level, low = low_level }
            local size = 1 / self.steps
            for j = 0, self.steps - 1 do
                local i = 0
                while i < self.steps do
                    local up = in_corner(cell.corner, i, j, self.steps)
                    local run = i
                    while run + 1 < self.steps and in_corner(cell.corner, run + 1, j, self.steps) == up do run = run + 1 end
                    local source = up and high or low
                    self.pieces[#self.pieces + 1] = { cell = cell, picture = self.pictures[key(source.x, source.z)],
                        x0 = cell.x + i * size, x1 = cell.x + (run + 1) * size, z0 = cell.z + j * size,
                        z1 = cell.z + (j + 1) * size, level = up and high_level or low_level }
                    i = run + 1
                end
            end
            return
        end
    end
    self.pieces[#self.pieces + 1] = { cell = cell, picture = self.pictures[at], x0 = cell.x, x1 = cell.x + 1,
        z0 = cell.z, z1 = cell.z + 1, level = self.levels[at] }
end

-- The presented level at a point inside a cell, nil outside the world.
function TerrainShape:height_at(x, z)
    local cell_x, cell_z = math.floor(x), math.floor(z)
    local at = key(cell_x, cell_z)
    local split = self.splits[at]
    if not split then return self.levels[at] end
    local i = math.min(self.steps - 1, math.floor((x - cell_x) * self.steps))
    local j = math.min(self.steps - 1, math.floor((z - cell_z) * self.steps))
    return in_corner(split.corner, i, j, self.steps) and split.high or split.low
end

-- Whether a cell is drawn as voxel columns.
function TerrainShape:split(x, z)
    return self.splits[key(x, z)] ~= nil
end

return TerrainShape
