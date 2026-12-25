-- Bends: where water meets land the bank curves. An angled cell's cut is drawn as an arc that runs on from the banks at both its
-- ends, and a square corner of natural land is rounded off. Only the picture bends: the plan and the walk stay in cells.
local Stage = require("love.world.stage")

local StageBends = {}

-- How far a square corner is rounded, in cells. At a half the middle of every side keeps its area.
local ROUNDED = 0.5
local OPPOSITE = { ne = "sw", sw = "ne", nw = "se", se = "nw" }
-- A cell with two such corners has the first of these rounded, whichever thread asks.
local ORDER = { "nw", "ne", "sw", "se" }
local HALF_ROOT = math.sqrt(0.5)
-- What a face of natural rock is made of. A quay of planks or dressed stone keeps its corners.
local ROCK_FACES = { [0x41] = true, [0x42] = true }

local function wet(area) return area ~= nil and area.kind == "water" end
local function shore(a, b) return a ~= nil and b ~= nil and wet(a) ~= wet(b) end
local function natural(area) return area.growth ~= "hull" and area.growth ~= "flood" and (area.face == nil or ROCK_FACES[area.face]) end

-- How the bank goes on beyond an end of an angled cell's cut: "v" up or down, "h" to a side, nil when it goes straight on. The cell
-- lies toward (qx, qz) from the end at (vx, vz).
local function going_on(stage, vx, vz, qx, qz)
    local function cell_at(dx, dz) return stage.cells[Stage.key(vx + (dx > 0 and 0 or -1), vz + (dz > 0 and 0 or -1))] end
    local function area_at(dx, dz, east, south)
        return stage:half(vx + (dx > 0 and 0 or -1), vz + (dz > 0 and 0 or -1), east - dx * 0.5, south - dz * 0.5)
    end
    local function angled(dx, dz)
        local cell = cell_at(dx, dz)
        local corner = cell and cell.corner and Stage.CORNERS[cell.corner]
        return corner ~= nil and corner[1] * dx + corner[2] * dz == 0 and shore(cell.area, cell.cut)
    end
    if angled(-qx, -qz) then return nil end
    if angled(qx, -qz) then return "v" end
    if angled(-qx, qz) then return "h" end
    local up = shore(area_at(qx, -qz, qx * 0.05, -qz * 0.2), area_at(-qx, -qz, qx * -0.05, -qz * 0.2))
    local aside = shore(area_at(-qx, qz, -qx * 0.2, qz * 0.05), area_at(-qx, -qz, -qx * 0.2, qz * -0.05))
    return up ~= aside and (up and "v" or "h") or nil
end

local function angled_bend(stage, x, z, cell)
    if not shore(cell.area, cell.cut) then return false end
    local corner = Stage.CORNERS[cell.corner]
    local cx, cz = corner[1], corner[2]
    local first = going_on(stage, x + (cx > 0 and 1 or 0), z + (cz > 0 and 0 or 1), -cx, cz)
    local last = going_on(stage, x + (cx > 0 and 0 or 1), z + (cz > 0 and 1 or 0), cx, -cz)
    if not first and not last then return false end
    return { corner = corner, size = 1, area = cell.area, cut = cell.cut, first = first == "v" and 1 or first == "h" and -1 or 0,
        last = last == "h" and 1 or last == "v" and -1 or 0 }
end

-- A cell of the plan; none where the round overworld goes on past its edge.
local function plain(stage, x, z)
    local cell = stage.cells[Stage.key(x, z)]
    return stage:cell_beyond(x, z) == cell and cell or nil
end

-- A square corner: the one cell of four that is not what the others are. The cell over the corner may be cut: at its far side, as in
-- the bend of a river, or at the corner itself, as where a cliff's foot meets the bank.
local function square_bend(field, x, z, cell)
    local stage = field.stage
    if not natural(cell.area) or field.works[Stage.key(x, z)] then return false end
    for _, name in ipairs(ORDER) do
        local corner = Stage.CORNERS[name]
        local cx, cz = corner[1], corner[2]
        local side, end_, over = plain(stage, x + cx, z), plain(stage, x, z + cz), plain(stage, x + cx, z + cz)
        local across = over and (over.corner == OPPOSITE[name] and over.cut or over.area)
        if side and end_ and over and not side.corner and not end_.corner
            and (not over.corner or over.corner == name or over.corner == OPPOSITE[name])
            and side.area.level == end_.area.level and across.level == side.area.level
            and wet(side.area) == wet(end_.area) and wet(across) == wet(side.area) and shore(cell.area, side.area) and natural(side.area)
            and natural(end_.area) then
            return { corner = corner, size = ROUNDED, area = cell.area, cut = side.area, first = 1, last = 1 }
        end
    end
    return false
end

-- The cells round what people built by the water, where no corner is rounded.
function StageBends.works(field)
    local stage, works = field.stage, {}
    local function mark(x0, x1, z0, z1)
        for z = math.floor(z0) - 1, math.ceil(z1) + 1 do
            for x = math.floor(x0) - 1, math.ceil(x1) + 1 do works[Stage.key(x, z)] = true end
        end
    end
    for _, list in ipairs({ stage.bridges, stage.footbridges, stage.works, stage.vaults, stage.moats, stage.climbs, stage.caves,
        stage.falls, stage.skulls, stage.town, stage.castles, stage.huts, stage.masonry }) do
        for _, thing in ipairs(list) do
            local x, z = thing.x or thing.x0, thing.z or thing.z0
            if x and z then mark(x, thing.x1 or x, z - (thing.depth or 0), math.max(z, thing.z1 or z)) end
        end
    end
    return works
end

function StageBends.at(field, x, z)
    local key = Stage.key(x, z)
    local bend = field.bends[key]
    if bend == nil then
        local stage, cell = field.stage, field.stage.cells[key]
        bend = false
        if cell and not stage.indoors and not stage.gloom then
            if cell.corner then bend = angled_bend(stage, x, z, cell) else bend = square_bend(field, x, z, cell) end
        end
        field.bends[key] = bend
    end
    return bend
end

-- How far the arc stands off its chord toward the corner it cuts, at a part of its way; both in lengths of the square's side.
local function bulge(bend, part)
    if bend.first == bend.last then
        local along = (part - 0.5) / HALF_ROOT
        return bend.first * (math.sqrt(math.max(0, 1 - along * along)) - HALF_ROOT)
    end
    return (bend.first * part * (1 - part) ^ 2 + bend.last * part ^ 2 * (1 - part)) / HALF_ROOT
end

-- A point of the cell seen from the corner that is cut, in lengths of the bend's square, and back.
local function inward(bend, x, z)
    return (bend.corner[1] < 0 and x or 1 - x) / bend.size, (bend.corner[2] < 0 and z or 1 - z) / bend.size
end
local function outward(bend, a, b)
    a, b = a * bend.size, b * bend.size
    return bend.corner[1] < 0 and a or 1 - a, bend.corner[2] < 0 and b or 1 - b
end

-- The area at a point of a cell, in cell fractions.
function StageBends.area(bend, x, z)
    local a, b = inward(bend, x, z)
    if a > 1 or b > 1 then return bend.area end
    return (1 - a - b) * HALF_ROOT > bulge(bend, (a - b + 1) / 2) and bend.cut or bend.area
end

-- The bank from west to east: a point of the world for a part of the way.
function StageBends.path(bend, x, z)
    return function(along)
        local part = bend.corner[1] < 0 and along or 1 - along
        local off = bulge(bend, part) * HALF_ROOT
        local at_x, at_z = outward(bend, part - off, 1 - part - off)
        return x + at_x, z + at_z
    end
end

-- Carries a point of a cell cut straight to where it lies in the bent one: the sides of the square stay, its chord becomes the arc.
local function bent(bend, x, z)
    local a, b = inward(bend, x, z)
    if a >= 1 or b >= 1 then return x, z end
    local part = (a - b + 1) / 2
    local reach = math.min(part, 1 - part) / HALF_ROOT
    if reach <= 0 then return x, z end
    local off = bulge(bend, part) * math.max(0, 1 - math.abs(1 - a - b) * HALF_ROOT / reach) * HALF_ROOT
    return outward(bend, a - off, b - off)
end

-- The squares and half squares of one cell's top that `area` holds, as polygons in cell fractions.
function StageBends.polygons(cell, area, squares, bend)
    local polygons = {}
    local corner, size, cut = cell.corner and Stage.CORNERS[cell.corner], 1, cell.cut
    if bend then corner, size, cut = bend.corner, bend.size, bend.cut end
    local function add(...)
        local polygon = { ... }
        if bend then
            for _, point in ipairs(polygon) do point[1], point[2] = bent(bend, point[1], point[2]) end
        end
        polygons[#polygons + 1] = polygon
    end
    for row = 0, squares - 1 do
        for column = 0, squares - 1 do
            local x0, x1, z0, z1 = column / squares, (column + 1) / squares, row / squares, (row + 1) / squares
            -- How far the square's middle lies past the cut, toward its corner.
            local side = corner and size - (corner[1] < 0 and (x0 + x1) / 2 or 1 - (x0 + x1) / 2)
                - (corner[2] < 0 and (z0 + z1) / 2 or 1 - (z0 + z1) / 2) or -1
            if side == 0 then
                -- The cut runs through this square; keep the triangle holding this area's corner.
                local want = area == cut and corner or { -corner[1], -corner[2] }
                local far_x, near_x = want[1] > 0 and x1 or x0, want[1] > 0 and x0 or x1
                local far_z, near_z = want[2] > 0 and z1 or z0, want[2] > 0 and z0 or z1
                add({ far_x, far_z }, { near_x, far_z }, { far_x, near_z })
            elseif (side > 0) == (corner ~= nil and area == cut) then
                add({ x0, z0 }, { x1, z0 }, { x1, z1 })
                add({ x0, z0 }, { x1, z1 }, { x0, z1 })
            end
        end
    end
    return polygons
end

-- Where to read the light of a polygon's corner: just inside the polygon, not on the wall that bounds it.
function StageBends.inside(polygon, point)
    local x, z = (polygon[1][1] + polygon[2][1] + polygon[3][1]) / 3, (polygon[1][2] + polygon[2][2] + polygon[3][2]) / 3
    return point[1] + (x - point[1]) * 0.1, point[2] + (z - point[2]) * 0.1
end

-- What part of a cell's side, from west or north, is left between rounded corners of the cells it parts.
function StageBends.side(field, x, z, side_x, side_z)
    local from, to = 0, 1
    local function clip(bend, sign)
        if not bend or bend.size == 1 then return end
        local across, along = bend.corner[side_x ~= 0 and 1 or 2], bend.corner[side_x ~= 0 and 2 or 1]
        if across ~= sign * (side_x + side_z) then return end
        if along < 0 then from = bend.size else to = 1 - bend.size end
    end
    clip(StageBends.at(field, x, z), 1)
    clip(StageBends.at(field, x + side_x, z + side_z), -1)
    return from, to
end

return StageBends
