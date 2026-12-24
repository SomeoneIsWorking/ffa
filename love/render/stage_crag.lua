-- Mountain rock: an area with `growth=crags` rises in peaks, light on their western flank and dark on the eastern as FFA draws
-- its slopes, one with `growth=snowcrags` in peaks with snow on their heads, and one with `growth=rubble` lies strewn with low
-- broken blocks, moss and tufts between them.
local StageModels = require("love.render.stage_models")
local Stage = require("love.world.stage")

local StageCrag = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local SIDES = 7
local SNOW = 0x25

-- One peak: a broad foot, a shoulder and a tip that leans. Every side is one flat of rock.
local function peak(builder, x, y, z, radius, high, salt, snowed)
    local light = builder:light(x, y + high * 0.7, z + 0.2)
    local turn, lean = chance(x, z, salt) * math.pi, 0.25 * radius * (chance(x, z, salt + 1) - 0.5)
    local function at(step, out, up)
        local angle = turn + (step % SIDES) * 2 * math.pi / SIDES
        local reach = radius * out * (0.8 + 0.4 * chance(x + step % SIDES, z + up, salt + 2))
        return { x + lean * up + math.cos(angle) * reach, y + high * (up + (up > 0 and 0.14 * (chance(x, z + step % SIDES, salt + 3) - 0.5) or -0.02)), z + math.sin(angle) * reach * 0.85 }
    end
    local tip = { x + lean * 1.3, y + high, z - 0.1 * radius }
    local bright, plain, dark = builder.atlas.light_slots[PICTURES.rock], PICTURES.rock, PICTURES.rock_shade
    for step = 0, SIDES - 1 do
        local angle = turn + (step + 0.5) * 2 * math.pi / SIDES
        local west, south = -math.cos(angle), math.sin(angle)
        if south > -0.75 then
            local id = west > 0.35 and bright or west > -0.45 and plain or dark
            local a, b, c, d = at(step, 1, 0), at(step + 1, 1, 0), at(step + 1, 0.55, 0.55), at(step, 0.55, 0.55)
            local u = (step % 3) / 3
            local function skin(point, along, up) return { point[1], point[2], point[3], u + along / 3, up } end
            polygon(builder, id, light, { skin(a, 0, 1), skin(b, 1, 1), skin(c, 0.8, 0.45), skin(d, 0.2, 0.45) })
            if snowed then painted(builder, SNOW, 0, scaled(light, west > -0.45 and 1.08 or 0.85), { d, c, tip })
            else polygon(builder, id, scaled(light, 1.06), { skin(d, 0.2, 0.45), skin(c, 0.8, 0.45), skin(tip, 0.5, 0) }) end
        end
    end
end

local function moss(builder, x, z, level, salt)
    local at_x, at_z, light = x + 0.25 + 0.5 * chance(x, z, salt), z + 0.3 + 0.5 * chance(x, z, salt + 1), builder:light(x + 0.5, level + 0.1, z + 0.5)
    local points = {}
    for step = 0, 7 do
        local angle, reach = step * math.pi / 4, 0.1 + 0.17 * chance(x + step, z, salt + 2)
        points[#points + 1] = { math.max(x, math.min(x + 1, at_x + math.cos(angle) * reach * 1.3)), level + 0.008, math.max(z, math.min(z + 1, at_z - math.sin(angle) * reach)) }
    end
    painted(builder, PICTURES.bush, 2, light, points)
    for tuft = 0, 4 do
        local tx, tz = at_x + 0.4 * (chance(x + tuft, z, salt + 3) - 0.5), at_z + 0.3 * (chance(x, z + tuft, salt + 4) - 0.5)
        painted(builder, PICTURES.tree, tuft % 2 + 1, light, { { tx - 0.03, level, tz }, { tx + 0.03, level, tz }, { tx + 0.05 * (tuft - 2), level + 0.2, tz, 0.2 } })
    end
end

-- How high a peak on rock at `level` may rise here before it hides ground the player walks on behind it, beside its own column too.
local LEAST_PEAK = 0.15
local function clear(builder, x, z, level)
    local high = math.huge
    for back = 1, 6 do
        for column = x - 1, x + 1 do
            local cell = builder.stage.cells[Stage.key(column, z - back)]
            if cell and cell.area.kind == "walk" and cell.area.level <= level then
                high = math.min(high, cell.area.level + (back - 0.35) / 0.62 - level)
            end
        end
    end
    return math.max(LEAST_PEAK, high)
end

-- Whether a path or stairs run right beside a cell: no peak leans over them.
local function beside_way(builder, x, z)
    for _, side in ipairs({ x - 1, x + 1 }) do
        local cell = builder.stage.cells[Stage.key(side, z)]
        if cell and cell.area.kind == "walk" or builder:stairs_at(side, z) or builder:stairs_at(side, z - 1) then return true end
    end
    return false
end

-- Whether a great peak's foot would spread over ground the player walks on.
local function crowds_way(builder, x, z)
    for row = z - 1, z + 1 do
        for column = x - 1, x + 1 do
            if beside_way(builder, column, row) then return true end
        end
    end
    return false
end

-- Loose stones along a brink, so that rough rock never ends in a ruled line.
local function brink(builder, x, z, level)
    local stage = builder.stage
    for side, way in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
        local beyond = stage:half(x + way[1], z + way[2], way[1] * -0.5, way[2] * -0.5)
        if beyond and level - beyond.level > 0.5 and beyond.kind ~= "water" then
            for stone = 0, 2 do
                local salt = 440 + side * 12 + stone * 3
                if chance(x, z, salt) > 0.2 then
                    local along, radius = (stone + 0.2 + 0.6 * chance(x, z, salt + 1)) / 3, 0.13 + 0.12 * chance(x, z, salt + 2)
                    local out = 0.5 + 0.44 * (way[1] + way[2])
                    peak(builder, x + (way[1] == 0 and along or out), level, z + (way[2] == 0 and along or out), radius, radius * 0.9, salt)
                end
            end
        end
    end
end

local function crags(builder, x, z, level, snowed)
    brink(builder, x, z, level)
    -- A great peak to every few cells, lesser ones crowding round it.
    local great = chance(x, z, 391) > 0.74 and not crowds_way(builder, x, z)
    local radius, high = great and 1.05 or 0.5 + 0.14 * chance(x, z, 392), great and 1.9 + 1.2 * chance(x, z, 394) or 0.5 + 0.7 * chance(x, z, 394)
    high = math.min(high, clear(builder, x, z, level))
    if beside_way(builder, x, z) then radius = 0.4 end
    peak(builder, x + 0.3 + 0.4 * chance(x, z, 390), level, z + 0.3 + 0.3 * chance(x, z, 393), radius, high, 395, snowed)
    if not great and chance(x, z, 396) > 0.55 then
        peak(builder, x + chance(x, z, 397), level, z + 0.75, 0.32, math.min(high, 0.3 + 0.45 * chance(x, z, 398)), 399, snowed)
    end
end

local function rubble(builder, x, z, level)
    brink(builder, x, z, level)
    for block = 0, 1 do
        if chance(x, z, 411 + block) > 0.3 then
            peak(builder, x + 0.2 + 0.6 * chance(x, z, 413 + block), level, z + 0.25 + 0.45 * block, 0.24 + 0.2 * chance(x, z, 415 + block), 0.2 + 0.4 * chance(x, z, 417 + block), 419 + block)
        end
    end
    if chance(x, z, 421) > 0.5 then moss(builder, x, z, level, 423) end
end

-- A shelf of rock standing out of a cliff's face, turf on top, its broken underside drawing back into the wall.
function StageCrag.perch(builder, perch)
    local x0, x1, y, z = perch.x - 0.2, perch.x1 + 1.2, perch.y, perch.z
    local parts, rim = (perch.x1 - perch.x + 1) * 3, {}
    for part = 0, parts do
        local along = part / parts
        local end_ = math.min(along, 1 - along) * parts
        rim[part] = { x0 + (x1 - x0) * along, z + perch.deep * (end_ < 0.5 and 0.35 or 0.94 + 0.16 * chance(part, perch.row, 431)) }
    end
    for part = 0, parts - 1 do
        local a, b = rim[part], rim[part + 1]
        local middle = (a[1] + b[1]) / 2
        local light = builder:light(middle, y + 0.2, z + 0.6)
        local function turf(x, at_z) return { x, y, at_z, x - math.floor(middle), (at_z - z) % 1 } end
        polygon(builder, PICTURES.grass, light, { turf(a[1], a[2]), turf(b[1], b[2]), turf(b[1], z - 0.02), turf(a[1], z - 0.02) })
        -- Two courses of rock, the lower one farther back and darker.
        local deep = 0.75 + 0.5 * chance(part, perch.row, 432)
        local function under(point, out) return z + (point[2] - z) * out end
        local lit = (a[1] < b[1] and a[2] < b[2]) and 1.08 or 0.92
        polygon(builder, builder.atlas.light_slots[PICTURES.rock], scaled(light, lit), { { a[1], y - 0.4, under(a, 0.85), 0, 0.5 }, { b[1], y - 0.4, under(b, 0.85), 0.5, 0.5 }, { b[1], y, b[2], 0.5, 0 }, { a[1], y, a[2], 0, 0 } })
        polygon(builder, PICTURES.rock_shade, scaled(light, 0.8), { { a[1] * 0.8 + middle * 0.2, y - 0.4 - deep, under(a, 0.12), 0, 1 }, { b[1] * 0.8 + middle * 0.2, y - 0.4 - deep, under(b, 0.12), 0.5, 1 },
            { b[1], y - 0.4, under(b, 0.85), 0.5, 0.4 }, { a[1], y - 0.4, under(a, 0.85), 0, 0.4 } })
        -- The turf hangs over the edge in short tufts.
        for tuft = 0, 2 do
            local at = (tuft + 0.5) / 3
            local tx, tz = a[1] + (b[1] - a[1]) * at, a[2] + (b[2] - a[2]) * at + 0.02
            painted(builder, PICTURES.tree, tuft % 2 + 1, light, { { tx - 0.07, y + 0.01, tz }, { tx + 0.07, y + 0.01, tz }, { tx + 0.02, y - 0.14 - 0.1 * chance(part, tuft, 433), tz + 0.02 } })
        end
    end
end

StageCrag.GROWTHS = { crags = function(builder, x, z, level) crags(builder, x, z, level) end, rubble = rubble,
    snowcrags = function(builder, x, z, level) crags(builder, x, z, level, true) end }

return StageCrag
