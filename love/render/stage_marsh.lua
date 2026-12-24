-- Wet and wild ground in a hand-designed stage: the marsh's sedge, pools and cattails, its big-leaved plant ($45), the
-- long grass of a neglected garden, and the scree before a cave. Shapes are designed here; FFA's pictures ($24, $45)
-- give their colours. An area's `growth=` names one of `StageMarsh.GROWTHS`.
local StageModels = require("love.render.stage_models")

local StageMarsh = {}

local PICTURES = StageModels.PICTURES
local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance

local SEDGE = 0x24
local SWAY = 0.3
-- A pool lies just over the marsh's ground, in a rim of wet mud this much wider than its water.
local WATER_LIFT, MUD_LIFT, MUD = 1 / 64, 1 / 128, 0.1
local POOL_SIDES, POOL_RINGS = 28, { 0, 0.45, 0.75, 0.9, 1 }

-- How far a pool reaches at an angle, as a part of its size: no pool is an ellipse.
local function outline(pool, angle)
    local salt = pool.x * 1.7 + pool.z * 2.3
    return 0.86 + 0.1 * math.sin(2 * angle + salt) + 0.07 * math.sin(3 * angle + salt * 1.9) + 0.03 * math.sin(7 * angle + salt)
end

local function rim(pool, angle, part)
    local reach = outline(pool, angle) * part
    return pool.x + math.cos(angle) * pool.width * reach, pool.z + math.sin(angle) * pool.length * reach
end

-- Whether a point lies in one of the stage's pools, or within `margin` of it.
local function wet(stage, x, z, margin)
    for _, pool in ipairs(stage.pools) do
        local dx, dz = (x - pool.x) / (pool.width + margin), (z - pool.z) / (pool.length + margin)
        local away = dx * dx + dz * dz
        if away < 1 and math.sqrt(away) < outline(pool, math.atan2(dz, dx)) then return true end
    end
    return false
end

-- One blade of grass, bent at its middle.
local function blade(builder, light, id, number, x, y, z, high, lean, thick)
    painted(builder, id, number, light, { { x - thick, y, z }, { x + thick, y, z }, { x + lean * 0.4 + thick * 0.7, y + high * 0.6, z, SWAY * 0.3 },
        { x + lean, y + high, z, SWAY }, { x + lean * 0.4 - thick * 0.7, y + high * 0.6, z, SWAY * 0.3 } })
end

local function tuft(builder, light, x, y, z, high, blades, salt)
    for index = 0, blades - 1 do
        local spread = blades == 1 and 0 or index / (blades - 1) * 2 - 1
        local tall = high * (1 - 0.35 * math.abs(spread)) * (0.8 + 0.4 * chance(x + index, z, salt))
        local id, number = SEDGE, index % 3 == 0 and 0 or 1
        if index % 3 == 1 then id, number = PICTURES.tree, 2 end
        blade(builder, light, id, number, x + spread * 0.07, y, z + 0.02 * (index % 2), tall, spread * 0.2, 0.028)
    end
end

-- Tussocks of sedge with bare wet ground between them; none in the pools.
local function sedge(builder, x, z, level)
    for index = 0, 3 do
        local at_x = x + (index % 2) * 0.5 + 0.08 + 0.34 * chance(x, z, 71 + index)
        local at_z = z + math.floor(index / 2) * 0.5 + 0.08 + 0.36 * chance(x, z, 75 + index)
        if chance(x, z, 79 + index) > 0.5 and not wet(builder.stage, at_x, at_z, 0.05) then
            tuft(builder, builder:light(at_x, level + 0.2, at_z), at_x, level, at_z, 0.3 + 0.2 * chance(x, z, 83 + index), 5, 87)
        end
    end
end

-- Long grass nobody has mown for years, thick enough to wade through.
local function rank(builder, x, z, level)
    for row = 0, 2 do
        for column = 0, 2 do
            local at_x = x + (column + 0.2 + 0.6 * chance(x + column, z + row, 91)) / 3
            local at_z = z + (row + 0.2 + 0.6 * chance(x + column, z + row, 92)) / 3
            tuft(builder, builder:light(at_x, level + 0.2, at_z), at_x, level, at_z, 0.36 + 0.3 * chance(x + column, z + row, 93), 5, 94)
        end
    end
end

-- Broken stone fallen from the cliff.
local function scree(builder, x, z, level)
    for index = 0, 6 do
        local at_x, at_z = x + 0.12 + 0.76 * chance(x, z, 101 + index), z + 0.15 + 0.75 * chance(x, z, 151 + index)
        local wide = 0.05 + 0.09 * chance(x, z, 111 + index)
        local high, light = wide * 1.2, builder:light(at_x, level + 0.1, at_z)
        painted(builder, PICTURES.rock, 2, light, { { at_x - wide, level, at_z }, { at_x + wide, level, at_z }, { at_x + wide * 0.7, level + high, at_z - wide * 0.4 },
            { at_x - wide * 0.8, level + high * 0.8, at_z - wide * 0.4 } })
        painted(builder, PICTURES.rock, 0, light, { { at_x - wide * 0.8, level + high * 0.8, at_z - wide * 0.4 }, { at_x + wide * 0.7, level + high, at_z - wide * 0.4 },
            { at_x + wide * 0.3, level + high * 1.05, at_z - wide * 1.3 }, { at_x - wide * 0.6, level + high, at_z - wide * 1.2 } })
    end
end

StageMarsh.GROWTHS = { sedge = sedge, rank = rank, scree = scree }

local function cattail(builder, light, x, y, z, salt)
    local high, lean = 0.75 + 0.35 * chance(x, z, salt), 0.16 * (chance(x, z, salt + 1) - 0.5)
    painted(builder, PICTURES.tree, 2, light, { { x - 0.018, y, z }, { x + 0.018, y, z }, { x + lean + 0.014, y + high, z, SWAY }, { x + lean - 0.014, y + high, z, SWAY } })
    local head = y + high * 0.78
    for side, number in ipairs({ 3, 2 }) do
        local wide = 0.05 - (side - 1) * 0.02
        painted(builder, PICTURES.wall, number, light, { { x + lean - wide, head, z + side / 200, SWAY }, { x + lean + wide, head, z + side / 200, SWAY },
            { x + lean + wide, head + 0.2, z + side / 200, SWAY }, { x + lean - wide, head + 0.2, z + side / 200, SWAY } })
    end
    for side = -1, 1, 2 do blade(builder, light, PICTURES.tree, side < 0 and 1 or 2, x + side * 0.03, y, z - 0.02, high * 0.85, side * 0.2, 0.03) end
end

-- A round leaf lying on the water, notched, and here and there a flower on it.
local function lily(builder, light, x, y, z, size, salt)
    local points, turn = { { x, y, z } }, chance(x, z, salt) * 6
    for step = 0, 8 do
        local angle = turn + 0.35 + step * (2 * math.pi - 0.7) / 8
        points[#points + 1] = { x + math.cos(angle) * size, y, z - math.sin(angle) * size * 0.9 }
    end
    painted(builder, PICTURES.marshleaf, 1, light, points)
    painted(builder, PICTURES.marshleaf, 2, light, { { x + math.cos(turn + 2.6) * size, y + 0.003, z - math.sin(turn + 2.6) * size * 0.9 },
        { x + 0.02, y + 0.003, z + 0.02 }, { x, y + 0.003, z - 0.02 } })
    if chance(x, z, salt + 1) > 0.62 then
        for petal = 0, 4 do
            local angle = petal * 2 * math.pi / 5
            local out_x, out_z = math.cos(angle), math.sin(angle)
            painted(builder, PICTURES.marshleaf, 0, scaled(light, 1.2), { { x - out_z * 0.03, y + 0.02, z + out_x * 0.03 }, { x + out_x * 0.1, y + 0.09, z + out_z * 0.09 },
                { x + out_z * 0.03, y + 0.02, z - out_x * 0.03 } })
        end
    end
end

-- Standing water the player wades through: `builder.pools_wet` takes its surface for love/render/stage_water.lua.
function StageMarsh.pool(builder, pool)
    local level = pool.y
    for step = 0, POOL_SIDES - 1 do
        local a, b = step * 2 * math.pi / POOL_SIDES, (step + 1) * 2 * math.pi / POOL_SIDES
        local ax, az = rim(pool, a, 1)
        local bx, bz = rim(pool, b, 1)
        local light = builder:light((ax + bx) / 2, level, (az + bz) / 2)
        local function mudded(x, z, angle) return { x + math.cos(angle) * MUD, level + MUD_LIFT, z + math.sin(angle) * MUD } end
        painted(builder, PICTURES.wall, 2, light, { { bx, level + MUD_LIFT, bz }, mudded(bx, bz, b), mudded(ax, az, a), { ax, level + MUD_LIFT, az } })
        for ring = 1, #POOL_RINGS - 1 do
            local inner, outer = POOL_RINGS[ring], POOL_RINGS[ring + 1]
            local function point(angle, part)
                local x, z = rim(pool, angle, part)
                return { x, z, (1 - part) * math.min(pool.width, pool.length), builder:light(x, level, z)[2] }
            end
            local p, q, r, s = point(a, inner), point(a, outer), point(b, outer), point(b, inner)
            for _, corner in ipairs({ p, q, r, p, r, s }) do builder.pools_wet[#builder.pools_wet + 1] = { corner[1], level + WATER_LIFT, corner[2], corner[3], corner[4] } end
        end
    end
    -- Cattails stand behind and beside the water, never before it.
    local clumps = math.floor(3 + pool.width * 2)
    for clump = 0, clumps do
        local angle = math.pi * (0.95 + 1.1 * clump / clumps)
        local x, z = rim(pool, angle, 1.02)
        for stem = 0, chance(x, z, 121) > 0.45 and 2 or -1 do
            local at_x, at_z = x + (stem - 1) * 0.13, z + 0.1 * (chance(x + stem, z, 122) - 0.5)
            local area = builder.stage:area_at(math.floor(at_x), math.floor(at_z))
            if area and area.level == level and area.kind == "walk" then cattail(builder, builder:light(at_x, level + 0.4, at_z), at_x, level, at_z, 123 + stem) end
        end
    end
    for leaf = 0, math.floor(pool.width * pool.length * 2.2) do
        local x, z = rim(pool, chance(pool.x + leaf, pool.z, 131) * 2 * math.pi, 0.25 + 0.55 * chance(pool.x, pool.z + leaf, 132))
        lily(builder, builder:light(x, level, z), x, level + WATER_LIFT + 0.006 + leaf / 4000, z, 0.09 + 0.07 * chance(x, z, 133), 134)
    end
end

-- FFA's big plant of the marsh: broad leaves curling up and over from one root, the outer ones lying on the ground, the
-- inner ones rolled round the heart, each with a pale edge and a dark rib.
local LEAVES = { { 7, 0.6, 0.24, 0.25, 0.1 }, { 5, 0.42, 0.52, 0.23, 0.5 }, { 3, 0.2, 0.74, 0.18, 0.2 } }
StageMarsh.LEAF_COUNT = 0
for _, ring in ipairs(LEAVES) do StageMarsh.LEAF_COUNT = StageMarsh.LEAF_COUNT + ring[1] end
-- Along a leaf: { part of its reach, part of its height, part of its half width }.
local SPINE = { { 0.06, 0, 0.25 }, { 0.38, 0.72, 0.85 }, { 0.75, 1, 1 }, { 1, 0.7, 0.62 }, { 1.06, 0.42, 0.08 } }

function StageMarsh.marshleaf(builder, plant, vertices)
    local size, id = 0.92 + 0.2 * chance(plant.x, plant.z, 141), PICTURES.marshleaf
    local x, z, ground = plant.x + 0.5, plant.z + 0.56, plant.y
    local light = builder:light(x, ground + 0.7, plant.z + 0.9)
    local turn = chance(plant.x, plant.z, 142) * math.pi
    for ring, leaves in ipairs(LEAVES) do
        for leaf = 0, leaves[1] - 1 do
            local angle = turn + leaves[5] + leaf * 2 * math.pi / leaves[1]
            local out_x, out_z = math.cos(angle), math.sin(angle)
            local long, high, wide = leaves[2] * size, leaves[3] * size * (0.85 + 0.3 * chance(plant.x + leaf, plant.z, 143)), leaves[4] * size
            local function at(point, side, lift)
                local along, across = SPINE[point][1] * long, SPINE[point][3] * wide * side
                -- The edges stand higher than the rib: the leaf is a trough.
                return { x + out_x * along - out_z * across, ground + 0.03 + SPINE[point][2] * high + 0.1 * math.abs(side) * SPINE[point][3] * size + (lift or 0),
                    z + (out_z * along + out_x * across) * 0.92, 0.1 * SPINE[point][2] }
            end
            for point = 1, #SPINE - 1 do
                for side = -1, 1, 2 do
                    local sunny = -out_z * side * -0.66 + out_x * side * 0.32 + (ring - 2) * 0.12 > 0
                    -- Both halves turn their upper side to the light.
                    local function strip(number, bright, from, to)
                        if side < 0 then from, to = to, from end
                        painted(builder, id, number, scaled(light, bright), { at(point, from), at(point, to), at(point + 1, to), at(point + 1, from) }, vertices)
                    end
                    strip(sunny and 1 or 2, sunny and 1.1 or 1, 0, side * 0.84)
                    strip(sunny and 0 or 1, 1, side * 0.84, side)
                end
                painted(builder, PICTURES.tree, 3, light, { at(point, -0.06, 0.008), at(point, 0.06, 0.008), at(point + 1, 0.06, 0.008), at(point + 1, -0.06, 0.008) }, vertices)
            end
        end
    end
end

return StageMarsh
