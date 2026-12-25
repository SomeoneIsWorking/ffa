-- The records of the high places (love/render/stage_heights.lua): battlements, masonry doors and drains, stairwells,
-- torches, giant trees and what a story opens later. Each reads one record, as love/world/stage_records.lua does.
local Heights = {}

local function cell_key(x, z) return tonumber(z) * 65536 + tonumber(x) end

local function ground(stage, x, z, where, what)
    return assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": " .. what .. " is off the plan")
end

local function options(row, first, known, where)
    local result = {}
    for index = first, #row do
        local name, value = row[index]:match("^(%l+)=(%S+)$")
        assert(name and known[name], where .. ": unknown option " .. row[index])
        result[name] = tonumber(value) or value
    end
    return result
end

local function add(stage, thing)
    stage.heights[#stage.heights + 1] = thing
    return thing
end

-- Battlements along a run of unwalked cells: x0 z0 x1 z1 and the side of the cells they stand on (s, n, e or w), any
-- number of runs to a line.
function Heights.parapet(stage, row, where)
    assert(#row % 5 == 1, where .. ": parapets are x0 z0 x1 z1 side")
    for index = 2, #row, 5 do
        local run = { kind = "parapet", x = tonumber(row[index]), z = tonumber(row[index + 1]), x1 = tonumber(row[index + 2]),
            z1 = tonumber(row[index + 3]), side = row[index + 4] }
        assert(run.side:match("^[snew]$"), where .. ": unknown side " .. run.side)
        for x = run.x, run.x1 do
            for z = run.z, run.z1 do
                assert(ground(stage, x, z, where, "parapet").kind ~= "walk", where .. ": the parapet stands where the player walks at " .. x .. "," .. z)
            end
        end
        run.y = stage:area_at(run.x, run.z).level
        run.y1 = run.y + 2
        add(stage, run)
    end
end

-- An opening in the south face of masonry: x z KIND, `door` (FFA's round-topped door), `dark` (an open way in), `bars` (a
-- drain behind a grate) or `sky` (an arch seen through). `width` and `high` are its size; `sill=1` puts a low balustrade across it.
function Heights.portal(stage, row, where)
    local portal = options(row, 5, { width = true, high = true, sill = true, foot = true }, where)
    portal.kind, portal.x, portal.z, portal.style, portal.width = "portal", tonumber(row[2]), tonumber(row[3]), row[4], portal.width or 1
    assert(({ door = true, dark = true, bars = true, sky = true })[portal.style], where .. ": unknown portal " .. row[4])
    local wall, before = ground(stage, portal.x, portal.z, where, "portal"), ground(stage, portal.x, portal.z + 1, where, "portal's foot")
    portal.y = portal.foot or before.level
    portal.high = portal.high or 1.9
    assert(wall.level - portal.y >= portal.high, where .. ": the wall is too low for its door")
    portal.x1 = portal.x + portal.width - 1
    portal.y1 = portal.y + portal.high
    add(stage, portal)
end

-- Water pouring out of a dark mouth in the south face of a wall: x z and how high the mouth's sill is over the water before it.
-- The sheet falls clear of the wall, `mouth` cells south of the wall cell's north edge.
function Heights.outfall(stage, row, where)
    assert(#row == 4, where .. ": outfall is x z height")
    local x, z = tonumber(row[2]), tonumber(row[3])
    local wall, water = ground(stage, x, z, where, "outfall"), ground(stage, x, z + 1, where, "outfall's foot")
    assert(water.kind == "water", where .. ": an outfall pours into water")
    local mouth = add(stage, { kind = "outfall", x = x, x1 = x, z = z, y = water.level, sill = water.level + tonumber(row[4]), y1 = wall.level, mouth = 1.42 })
    assert(wall.level - mouth.sill >= 1.2, where .. ": the wall is too low for the outfall's mouth")
    stage.falls[#stage.falls + 1] = { x0 = x, x1 = x, z = z, bottom = water, mouth = mouth.mouth }
end

-- Steps in the floor: x z `down` (a dark well with steps going down) or `up` (steps rising to the east wall).
function Heights.stairwell(stage, row, where)
    assert(row[4] == "down" or row[4] == "up", where .. ": a stairwell goes up or down")
    local x, z = tonumber(row[2]), tonumber(row[3])
    add(stage, { kind = "stairwell", x = x, z = z, up = row[4] == "up", y = ground(stage, x, z, where, "stairwell").level })
end

-- Torches on the south faces of the cells x z, over the ground before them.
function Heights.torch(stage, row, where)
    assert(#row % 2 == 1, where .. ": torches are x z pairs")
    for index = 2, #row, 2 do
        local x, z = tonumber(row[index]), tonumber(row[index + 1])
        local torch = add(stage, { kind = "torch", x = x, z = z, y = ground(stage, x, z + 1, where, "torch").level + 1.5 })
        stage.torches[#stage.torches + 1] = torch
    end
end

-- Banners hung on the south faces of the cells x z: how far under the wall's top.
function Heights.banner(stage, row, where)
    assert(#row % 2 == 1, where .. ": banners are x z pairs")
    for index = 2, #row, 2 do
        local x, z = tonumber(row[index]), tonumber(row[index + 1])
        add(stage, { kind = "banner", x = x, z = z, y = ground(stage, x, z, where, "banner").level })
    end
end

-- Ivy the player climbs about in, up, down and sideways: the rock's cell z, the height FFA's picture row 0 would have on it, and
-- runs of x and first and last picture row. Walked ground before the rock, at the height of its own row, is a ledge in it.
function Heights.creeper(stage, row, where)
    assert(#row >= 6 and #row % 3 == 0, where .. ": a creeper is z height and runs of x first last")
    local creeper = { z = tonumber(row[2]), high = tonumber(row[3]), runs = {}, perches = {} }
    creeper.base = creeper.high
    for index = 4, #row, 3 do
        local run = { x = tonumber(row[index]), first = tonumber(row[index + 1]), last = tonumber(row[index + 2]) }
        local top, foot = creeper.high - run.first, creeper.high - run.last - 1
        assert(ground(stage, run.x, creeper.z, where, "ivy").level >= top and ground(stage, run.x, creeper.z + 1, where, "ivy").level <= foot,
            where .. ": the ivy hangs on no rock at " .. run.x)
        creeper.runs[#creeper.runs + 1], creeper.base = run, math.min(creeper.base, foot)
        stage.highland[#stage.highland + 1] = { kind = "ivy", x = run.x, z = creeper.z, top = { level = top }, bottom = { level = foot } }
    end
    stage.creepers[#stage.creepers + 1] = creeper
end

-- A shelf of rock standing out of that ivy's face with turf on it, over whatever ground is below: x0 x1 and its picture row.
-- It belongs to the creeper before it.
function Heights.perch(stage, row, where)
    local creeper = assert(stage.creepers[#stage.creepers], where .. ": a perch follows its creeper")
    local perch = add(stage, { kind = "perch", x = tonumber(row[2]), x1 = tonumber(row[3]), row = tonumber(row[4]), z = creeper.z + 1, deep = 0.9 })
    perch.y = creeper.high - perch.row
    perch.y1 = perch.y + 1
    creeper.base = math.min(creeper.base, perch.y)
    creeper.perches[#creeper.perches + 1] = perch
end

-- A giant tree: x z of its middle, its trunk's radius and height; `crown=R` for how wide its leaves
-- are (more than 5: the Mana Tree's own great crown). It stands on unwalked ground; its roots reach over it.
function Heights.giant(stage, row, where)
    local giant = options(row, 6, { crown = true, turn = true }, where)
    giant.kind, giant.x, giant.z, giant.radius, giant.high = "giant", tonumber(row[2]), tonumber(row[3]), tonumber(row[4]), tonumber(row[5])
    assert(giant.crown, where .. ": a giant tree needs crown=R")
    giant.y = ground(stage, giant.x, giant.z, where, "giant tree").level
    giant.x1, giant.y1 = math.floor(giant.x + giant.crown), giant.y + giant.high + giant.crown
    add(stage, giant)
end

-- A fallen trunk from west to east which the player crosses: x0 x1 z and the ground at both ends.
function Heights.fallen(stage, row, where)
    local log = { kind = "fallen", x = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]), area = assert(stage.areas[row[5]], where) }
    for _, x in ipairs({ log.x - 1, log.x1 + 1 }) do
        local bank = stage:area_at(x, log.z)
        assert(bank and bank.level == log.area.level and bank.row == log.area.row, where .. ": the trunk ends on other ground")
    end
    log.y, log.y1 = log.area.level, log.area.level + 1
    for x = log.x, log.x1 do
        stage.raised[cell_key(x, log.z)] = 0.1
        -- It is walked like a bridge.
        assert(stage:area_at(x, log.z).kind ~= "walk", where .. ": the trunk lies on ground that is walked")
    end
    stage.footbridges[#stage.footbridges + 1] = { x0 = log.x, x1 = log.x1, z = log.z, area = log.area, deck = 0.1, unseen = true }
    add(stage, log)
end

-- What a story changes. `plug x z $xx` stands a block of wall on a walked cell while the room shows picture $xx there, and
-- `planks x0 x1 z LETTER $xx` lays a landing over water, at the level of LETTER, once the room shows $xx.
local function changing(stage, kind, x, z, area, tile, where)
    stage.plants[#stage.plants + 1] = { kind = kind, x = x, z = z, y = area.level, row = z - area.row,
        tile = assert(tonumber(tile:match("^%$(%x%x)$") or "", 16), where .. ": a picture is $xx") }
end

function Heights.plug(stage, row, where)
    assert(#row == 4, where .. ": plug is x z $xx")
    local x, z = tonumber(row[2]), tonumber(row[3])
    local area = ground(stage, x, z, where, "plug")
    assert(area.kind == "walk", where .. ": a plug closes walked ground")
    changing(stage, "plug", x, z, area, row[4], where)
end

function Heights.planks(stage, row, where)
    local x0, x1, z, area = tonumber(row[2]), tonumber(row[3]), tonumber(row[4]), assert(stage.areas[row[5]], where)
    for x = x0, x1 do
        assert(ground(stage, x, z, where, "planks").kind == "water", where .. ": planks lie over water")
        stage.raised[cell_key(x, z)] = 0.14
        changing(stage, "planks", x, z, area, row[6], where)
    end
    stage.footbridges[#stage.footbridges + 1] = { x0 = x0, x1 = x1, z = z, area = area, deck = 0.14, unseen = true }
end

return Heights
