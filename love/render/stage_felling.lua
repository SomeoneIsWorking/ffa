-- A felled tree on its way: it shivers under the axe, topples, lies a moment and goes in a puff of leaves (love/game/tree_felling.lua
-- says when). It is the very tree that stood there. And the stump it leaves: low and broad on its roots, the cut pale with a ring.
-- The marsh's big leaves part under the sickle: each leaf of the plant flies off, lies and withers, and short stalks stay.
local StageMarsh = require("love.render.stage_marsh")
local StageModels = require("love.render.stage_models")
local TreeFelling = require("love.game.tree_felling")

local StageFelling = {}

local PICTURES = StageModels.PICTURES
local painted, chance, scaled = StageModels.painted, StageModels.chance, StageModels.scaled
-- FFA's stump, and the wood of its planks.
StageFelling.STUMP = 0x01
local WOOD = PICTURES.bridge
local FELLED = { tree = "tree", fellable = "tree", marshleaf = "leaves" }
-- What FFA draws where each was, once it is cut.
local LEFT = { tree = StageFelling.STUMP, leaves = 0x00 }
StageFelling.LEAF_COUNT = StageMarsh.LEAF_COUNT
local LYING, LEAVES, CHIPS, SHREDS, LENGTH = math.pi / 2 - 0.12, 44, 11, 22, 1.9
-- A picture's pixel.
local PIXEL = 1 / 16

-- The plant the stage has at a cell when FFA shows there what is left of it.
function StageFelling.stump_of(stage, x, z, tile)
    local plant = stage.plant_cells[z * 65536 + x]
    return plant and FELLED[plant.kind] and LEFT[FELLED[plant.kind]] == tile and plant or nil
end

-- Stalks cut off a hand above the ground, their cuts pale.
local function stubble(builder, plant, vertices)
    local x, z, y = plant.x + 0.5, plant.z + 0.56, plant.y
    local light, turn = builder:light(x, y + 0.3, z + 0.3), chance(plant.x, plant.z, 142) * math.pi
    for stalk = 0, 8 do
        local angle, out = turn + stalk * 2.4, 0.05 + 0.028 * stalk
        local at_x, at_z = x + math.cos(angle) * out, z + math.sin(angle) * out * 0.8
        local high, thick = 0.1 + 0.07 * chance(plant.x + stalk, plant.z, 503), 0.042
        local lean = math.cos(angle) * 0.04
        painted(builder, PICTURES.marshleaf, 1 + stalk % 2, light, { { at_x - thick, y, at_z }, { at_x + thick, y, at_z },
            { at_x + thick + lean, y + high, at_z }, { at_x - thick + lean, y + high, at_z } }, vertices)
        painted(builder, PICTURES.marshleaf, 0, scaled(light, 1.1), { { at_x - thick + lean, y + high, at_z + 0.02 }, { at_x + thick + lean, y + high, at_z + 0.02 },
            { at_x + thick + lean, y + high + 0.012, at_z - 0.04 }, { at_x - thick + lean, y + high + 0.012, at_z - 0.04 } }, vertices)
    end
end

function StageFelling.stump(builder, plant, vertices)
    if FELLED[plant.kind] == "leaves" then return stubble(builder, plant, vertices) end
    return StageFelling.trunk(builder, plant, vertices)
end

function StageFelling.trunk(builder, plant, vertices)
    local x, z, y = plant.x + 0.5, plant.z + 0.58, plant.y
    local light, turn = builder:light(x, y + 0.3, z + 0.3), chance(plant.x, plant.z, 501) * math.pi
    local sides, high = 10, 0.2
    local function rim(index, out, up)
        local angle = turn + index * 2 * math.pi / sides
        -- Every third corner runs out into a root.
        local reach = out * (up == 0 and (index % 3 == 0 and 1.5 or 1.12) or 1)
        return { x + math.cos(angle) * reach, y + up, z + math.sin(angle) * reach * 0.85 }
    end
    for side = 0, sides - 1 do
        local middle = turn + (side + 0.5) * 2 * math.pi / sides
        if math.sin(middle) > -0.3 then
            painted(builder, WOOD, math.cos(middle) > 0.35 and 3 or 2, light, { rim(side, 0.3, 0), rim(side + 1, 0.3, 0), rim(side + 1, 0.27, high), rim(side, 0.27, high) }, vertices)
        end
        for ring, part in ipairs({ { 0.27, 2 }, { 0.225, 0 }, { 0.13, 2 }, { 0.095, 0 } }) do
            local up = high + ring * 0.004
            painted(builder, WOOD, part[2], scaled(light, 1.1), { rim(side, part[1], up), rim(side + 1, part[1], up), { x, y + up, z } }, vertices)
        end
    end
end

-- The plant of a chunk that is falling.
function StageFelling.plant(chunk, tree)
    for _, plant in ipairs(chunk.plants) do
        if plant.x == tree.x and plant.row == tree.row and FELLED[plant.kind] then return plant end
    end
end

-- How far it has gone over, in radians, and how much of it is left.
local function posture(age)
    if age < TreeFelling.STROKE then return 0.05 * math.sin(age * 2.2) * (1 - age / TreeFelling.STROKE), 1 end
    if age < TreeFelling.LANDED then
        local part = (age - TreeFelling.STROKE) / (TreeFelling.LANDED - TreeFelling.STROKE)
        return LYING * part ^ 2.4, 1
    end
    local since = age - TreeFelling.LANDED
    local over = LYING - 0.13 * math.abs(math.sin(since * 0.38)) * math.exp(-since * 0.16)
    local left = age < TreeFelling.GOING and 1 or 1 - ((age - TreeFelling.GOING) / (TreeFelling.GONE - TreeFelling.GOING)) ^ 2
    return over, left
end

-- The way it falls: from the axe, a little to one side, so that it is seen to fall when it goes straight from the camera.
local function way_of(tree)
    local aside = (chance(tree.x, tree.row, 502) > 0.5 and 1 or -1) * (tree.way_x == 0 and 0.62 or 0.18)
    local x, z = tree.way_x - tree.way_z * aside, tree.way_z + tree.way_x * aside
    local long = math.sqrt(x * x + z * z)
    return x / long, z / long
end

-- A projection of things turned about the tree's foot by its fall.
function StageFelling.projection(projection, tree, plant)
    local over, left = posture(tree.age)
    local way_x, way_z = way_of(tree)
    local foot_x, foot_y, foot_z = plant.x + 0.5, plant.y + 0.1, plant.z + 0.58
    local sin, cos = math.sin(over), math.cos(over)
    -- Along the way and up turn into each other; across it nothing moves.
    local turn = {
        { 1 + (cos - 1) * way_x * way_x, sin * way_x, (cos - 1) * way_x * way_z },
        { -sin * way_x, cos, -sin * way_z },
        { (cos - 1) * way_x * way_z, sin * way_z, 1 + (cos - 1) * way_z * way_z },
    }
    local foot, moved = { foot_x, foot_y, foot_z }, {}
    for row = 1, 3 do
        local rest = foot[row]
        for column = 1, 3 do
            turn[row][column] = turn[row][column] * left
            rest = rest - turn[row][column] * foot[column]
        end
        turn[row][4] = rest
    end
    for index, row in ipairs(projection.matrix) do
        local out = { 0, 0, 0, row[4] }
        for column = 1, 4 do
            for axis = 1, 3 do out[column] = out[column] + row[axis] * turn[axis][column] end
        end
        moved[index] = out
    end
    return { matrix = moved }
end

local function speck(builder, id, number, light, x, y, z, size, vertices)
    painted(builder, id, number, light, { { x - size, y - size, z }, { x + size, y - size, z }, { x + size, y + size, z }, { x - size, y + size, z } }, vertices)
end

-- A cut plant's leaves, each on its way: up and outward from the blade, turning, then flat on the ground, then gone.
function StageFelling.leaves(standing, cut, plant)
    local moved, leaf_size = {}, #standing / StageFelling.LEAF_COUNT
    local root_x, root_z, ground = plant.x + 0.5, plant.z + 0.56, plant.y
    for leaf = 0, StageFelling.LEAF_COUNT - 1 do
        local first, last = leaf * leaf_size + 1, (leaf + 1) * leaf_size
        local middle = { 0, 0, 0 }
        for index = first, last do
            for axis = 1, 3 do middle[axis] = middle[axis] + standing[index][axis] / leaf_size end
        end
        local lively = 0.6 + 0.4 * chance(plant.x + leaf, plant.z, 521)
        -- The blade reaches one side before the other.
        local age = math.max(0, cut.age - leaf % 5)
        local gone = 1 - math.exp(-age * 0.075)
        local rise = middle[2] - ground + 0.135 * lively * age - 0.0052 * age * age
        local down = math.max(0, math.min(1, (age - 8) / 18))
        local high = math.max(0.05 + leaf * 0.004, rise)
        local to_x = middle[1] + ((middle[1] - root_x) * 2.1 + cut.way_x * 0.6 * lively) * gone
        local to_z = middle[3] + ((middle[3] - root_z) * 1.6 + cut.way_z * 0.5 * lively) * gone
        local turn = (leaf % 2 == 0 and 1 or -1) * 2.6 * lively * gone
        local cos, sin, flat = math.cos(turn), math.sin(turn), 1 - 0.75 * down
        local left = math.max(0, math.min(1, (TreeFelling.CLEARED - cut.age - leaf % 6) / (TreeFelling.CLEARED - TreeFelling.SETTLED)))
        for index = first, last do
            local from, to = standing[index], {}
            for field, value in ipairs(from) do to[field] = value end
            local x, y, z = (from[1] - middle[1]) * left, (from[2] - middle[2]) * left * flat, (from[3] - middle[3]) * left
            to[1], to[2], to[3] = to_x + x * cos - z * sin, ground + high + y, to_z + x * sin + z * cos
            to[2] = math.max(ground + 0.02 + leaf * 0.002, to[2])
            moved[index] = to
        end
    end
    return moved
end

-- Shreds of leaf in the air behind the blade.
function StageFelling.shreds(builder, cut, plant)
    local vertices, x, ground, z = {}, plant.x + 0.5, plant.y, plant.z + 0.56
    local light = builder:light(x, ground + 0.8, z + 0.3)
    for shred = 1, SHREDS do
        local angle, age = chance(cut.x, shred, 522) * 2 * math.pi, cut.age - shred % 4
        local left = math.min(1, (TreeFelling.SETTLED - cut.age) / 10)
        if age >= 0 and left > 0 then
            local out = (0.35 + 0.75 * chance(cut.row, shred, 523)) * (1 - math.exp(-age * 0.1))
            local high = math.max(0.04, 0.3 + (0.08 + 0.07 * chance(shred, cut.x, 524)) * age - 0.0042 * age * age)
            speck(builder, PICTURES.marshleaf, shred % 3, light, x + math.cos(angle) * out + cut.way_x * 0.4 * out + 0.05 * math.sin(age * 0.4 + shred),
                ground + high, z + math.sin(angle) * out * 0.7 + cut.way_z * 0.4 * out, PIXEL * (0.7 + 0.5 * chance(shred, 5, 525)) * left, vertices)
        end
    end
    return vertices
end

-- Chips fly from the axe, and leaves from the boughs when they hit the ground and as the tree goes.
function StageFelling.litter(builder, tree, plant)
    local vertices, foot_x, ground, foot_z = {}, plant.x + 0.5, plant.y, plant.z + 0.58
    local light = builder:light(foot_x, ground + 0.8, foot_z + 0.3)
    local function thrown(age, salt, x, y, z, push, rise, fall)
        local angle = chance(tree.x, salt, 511) * 2 * math.pi
        local out = push * (0.4 + 0.6 * chance(tree.row, salt, 512)) * (1 - math.exp(-age * 0.09)) * 5
        local high = y + rise * (0.5 + 0.5 * chance(salt, tree.x, 513)) * age - fall * age * age
        return x + math.cos(angle) * out, math.max(ground + 0.05, high), z + math.sin(angle) * out * 0.7
    end
    for chip = 1, CHIPS do
        local age = tree.age - 1
        if age >= 0 and age < 26 then
            local x, y, z = thrown(age, chip, foot_x - tree.way_x * 0.15, ground + 0.35, foot_z - tree.way_z * 0.15 + 0.1, 0.22, 0.11, 0.0046)
            speck(builder, WOOD, chip % 3 == 0 and 2 or 0, light, x, y, z, PIXEL * 0.8, vertices)
        end
    end
    local way_x, way_z = way_of(tree)
    for leaf = 1, LEAVES do
        local born = leaf % 2 == 0 and TreeFelling.LANDED - 1 or TreeFelling.GOING - 4 + leaf % 7
        local age = tree.age - born
        if age >= 0 then
            local along = LENGTH * (0.25 + 0.75 * chance(leaf, tree.x, 514))
            local x, y, z = thrown(age, leaf + 40, foot_x + way_x * along, ground + 0.25, foot_z + way_z * along, 0.2, 0.075, 0.0019)
            -- They rock from side to side on their way down.
            x = x + 0.07 * math.sin(age * 0.33 + leaf)
            local size = PIXEL * (0.9 + 0.6 * chance(leaf, 3, 515)) * math.max(0, math.min(1, (TreeFelling.GONE - tree.age) / 8))
            speck(builder, PICTURES.tree, 1 + leaf % 2, scaled(light, 0.85 + 0.15 * (leaf % 3)), x, y, z, size, vertices)
        end
    end
    return vertices
end

return StageFelling
