-- Slopes: where walked grounds of one place lie half a level apart or less, no step is seen. Their corners meet at one height and each
-- cell is drawn as an even slope between its corners. The walk still counts in levels; only what is seen lies on the slope.
-- FFA's own stairs are climbs and stay stairs.
local StageSlopes = {}

local STEP = 0.5
-- The most a corner lies under its ground's level: a rock face behind a slope reaches that much lower.
StageSlopes.MOST = 0.5
local CORNERS = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }

-- The walked grounds of a cell that touch one of its corners.
local function grounds(stage, x, z, right, down)
    local found = {}
    local function add(area) if area and area.kind == "walk" then found[area] = true end end
    local cell = stage:cell_beyond(x, z)
    if not cell or stage.blocked[stage.key(x, z)] then return found end
    if not cell.corner then add(cell.area) return found end
    local corner = stage.CORNERS[cell.corner]
    local side = (right * 2 - 1) * corner[1] + (down * 2 - 1) * corner[2]
    if side <= 0 then add(cell.area) end
    if side >= 0 then add(cell.cut) end
    return found
end

-- How far a ground is raised at a corner of the grid to meet its neighbours there: those a walker reaches from it by half steps.
local function raised(stage, area, corner_x, corner_z)
    local levels = {}
    for _, at in ipairs(CORNERS) do
        for other in pairs(grounds(stage, corner_x - at[1], corner_z - at[2], at[1], at[2])) do levels[#levels + 1] = other.level end
    end
    table.sort(levels)
    local sum, count, holds = 0, 0, false
    for index, level in ipairs(levels) do
        if index > 1 and level - levels[index - 1] > STEP then
            if holds then break end
            sum, count = 0, 0
        end
        sum, count, holds = sum + level, count + 1, holds or level == area.level
    end
    return holds and sum / count - area.level or 0
end

-- Gives every cell that lies on a slope its `rises`: by area, how far each of its corners is raised.
function StageSlopes.lay(stage)
    if stage.indoors then return end
    for z = stage.z0, stage.z1 - 1 do
        for x = stage.x0, stage.x1 - 1 do
            local cell = stage.cells[stage.key(x, z)]
            for _, area in ipairs(cell and { cell.area, cell.cut } or {}) do
                if area.kind == "walk" then
                    local rise, any = {}, false
                    for index, at in ipairs(CORNERS) do
                        rise[index] = raised(stage, area, x + at[1], z + at[2])
                        any = any or rise[index] ~= 0
                    end
                    if any then
                        cell.rises = cell.rises or {}
                        cell.rises[area] = rise
                    end
                end
            end
        end
    end
end

-- How far the ground `area` of a cell is raised at a place of it, given as fractions of the cell.
function StageSlopes.rise(cell, area, along, down)
    local rise = cell and cell.rises and cell.rises[area]
    if not rise then return 0 end
    along, down = math.max(0, math.min(1, along)), math.max(0, math.min(1, down))
    return (rise[1] * (1 - along) + rise[2] * along) * (1 - down) + (rise[3] * (1 - along) + rise[4] * along) * down
end

-- Whether two grounds that touch are one slope, with no face between them.
function StageSlopes.joined(own, other)
    return other ~= nil and own.kind == "walk" and other.kind == "walk" and math.abs(own.level - other.level) <= STEP
end

return StageSlopes
