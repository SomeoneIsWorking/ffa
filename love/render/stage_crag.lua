-- Mountain rock: an area with `growth=crags` rises in peaks, light on their western flank and dark on the eastern as FFA draws
-- its slopes, and one with `growth=rubble` lies strewn with low broken blocks, moss and tufts between them.
local StageModels = require("love.render.stage_models")

local StageCrag = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local SIDES = 7

-- One peak: a broad foot, a shoulder and a tip that leans. Every side is one flat of rock.
local function peak(builder, x, y, z, radius, high, salt)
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
            polygon(builder, id, scaled(light, 1.06), { skin(d, 0.2, 0.45), skin(c, 0.8, 0.45), skin(tip, 0.5, 0) })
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

local function crags(builder, x, z, level)
    -- A great peak to every few cells, lesser ones crowding round it.
    local great = chance(x, z, 391) > 0.74
    local radius, high = great and 1.05 or 0.5 + 0.14 * chance(x, z, 392), great and 1.9 + 1.2 * chance(x, z, 394) or 0.5 + 0.7 * chance(x, z, 394)
    peak(builder, x + 0.3 + 0.4 * chance(x, z, 390), level, z + 0.3 + 0.3 * chance(x, z, 393), radius, high, 395)
    if not great and chance(x, z, 396) > 0.55 then
        peak(builder, x + chance(x, z, 397), level, z + 0.75, 0.32, 0.3 + 0.45 * chance(x, z, 398), 399)
    end
end

local function rubble(builder, x, z, level)
    for block = 0, 1 do
        if chance(x, z, 411 + block) > 0.3 then
            peak(builder, x + 0.2 + 0.6 * chance(x, z, 413 + block), level, z + 0.25 + 0.45 * block, 0.24 + 0.2 * chance(x, z, 415 + block), 0.2 + 0.4 * chance(x, z, 417 + block), 419 + block)
        end
    end
    if chance(x, z, 421) > 0.5 then moss(builder, x, z, level, 423) end
end

StageCrag.GROWTHS = { crags = crags, rubble = rubble }

return StageCrag
