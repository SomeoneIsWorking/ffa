-- What lies about FFA's wilds and never grew there or no longer does: the desert's crystals ($46), the bones in the
-- western mountains ($48) and the bare dead stumps of the cold country ($35). FFA's pictures give the outline and the
-- colours, Adventures of Mana says what each thing is; the shapes are designed here.
local StageModels = require("love.render.stage_models")
local StageSnow = require("love.render.stage_snow")

local StageRemains = {}

local PICTURES = StageModels.PICTURES
local chance, painted, scaled = StageModels.chance, StageModels.painted, StageModels.scaled

local function mixed(a, b, part)
    return { a[1] + (b[1] - a[1]) * part, a[2] + (b[2] - a[2]) * part, a[3] + (b[3] - a[3]) * part }
end

-- A tapering limb of round section along a line of { x, y, z, radius }, light above, dark below, with FFA's dark outline.
-- `inks` are its colour numbers from the lit side to the shaded one.
local SIDES = 8

local function limb(builder, id, light, spine, inks, vertices)
    for index = 1, #spine - 1 do
        local a, b = spine[index], spine[index + 1]
        local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
        local length = math.sqrt(dx * dx + dy * dy + dz * dz)
        dx, dy, dz = dx / length, dy / length, dz / length
        -- Across the limb: one way level, the other square to both.
        local flat = math.sqrt(dx * dx + dz * dz)
        local sx, sz = 1, 0
        if flat > 0.05 then sx, sz = dz / flat, -dx / flat end
        local ux, uy, uz = dy * sz, dz * sx - dx * sz, -dy * sx
        local function at(point, step)
            local angle = step * 2 * math.pi / SIDES
            local c, s = math.cos(angle) * point[4], math.sin(angle) * point[4]
            return { point[1] + sx * c + ux * s, point[2] + uy * s, point[3] + sz * c + uz * s }
        end
        for step = 0, SIDES - 1 do
            local angle = (step + 0.5) * 2 * math.pi / SIDES
            local c, s = math.cos(angle), math.sin(angle)
            -- Lit from the west and above.
            local lit = -0.6 * (sx * c + ux * s) + 0.7 * uy * s + 0.35 * (sz * c + uz * s)
            local number = lit > 0.35 and inks[1] or lit > -0.25 and inks[2] or inks[3]
            painted(builder, id, number, light, { at(a, step), at(a, step + 1), at(b, step + 1), at(b, step) }, vertices)
        end
    end
end

StageRemains.limb = limb

-- Crystals ----------------------------------------------------------------------------------------

-- FFA's cluster: one tall crystal upright in the middle, a blunt one leaning out on either side, small ones round the foot.
-- { root x, root z, lean x, lean z, length, thickness }.
local CRYSTALS = {
    { 0.02, -0.12, 0.02, 0, 1.12, 0.17 }, { -0.12, -0.04, -0.62, 0.04, 0.88, 0.155 }, { 0.14, -0.04, 0.6, 0.02, 0.9, 0.15 },
    { -0.06, 0.1, -0.3, 0.42, 0.56, 0.12 }, { 0.12, 0.1, 0.36, 0.4, 0.52, 0.115 }, { -0.2, 0.08, -0.95, 0.4, 0.46, 0.1 },
    { 0.24, 0.06, 1, 0.34, 0.46, 0.1 },
}
local FACETS, EDGE = 6, 0.13

-- One flat face with its edge drawn dark round it, as FFA outlines every crystal.
local function facet(builder, light, corners, number, vertices)
    painted(builder, PICTURES.crystal, 2, light, corners, vertices)
    local middle = { 0, 0, 0 }
    for _, corner in ipairs(corners) do
        for axis = 1, 3 do middle[axis] = middle[axis] + corner[axis] / #corners end
    end
    local inner = {}
    for index, corner in ipairs(corners) do
        inner[index] = mixed(corner, middle, EDGE)
        -- Just before the edge, toward the camera.
        inner[index][2], inner[index][3] = inner[index][2] + 0.006, inner[index][3] + 0.006
    end
    painted(builder, PICTURES.crystal, number, light, inner, vertices)
end

function StageRemains.crystal(builder, plant, vertices)
    local size, ground = 0.86 + 0.2 * chance(plant.x, plant.z, 4), plant.y
    local x, z = plant.x + 0.5, plant.z + 0.58
    local light = builder:light(x, ground + 0.6, z + 0.2)
    local mirror = chance(plant.x, plant.z, 5) < 0.5 and -1 or 1
    for number, crystal in ipairs(CRYSTALS) do
        local lean_x, lean_z = crystal[3] * mirror + 0.2 * (chance(plant.x + number, plant.z, 6) - 0.5), crystal[4]
        local long = crystal[5] * size * (0.88 + 0.24 * chance(plant.x, plant.z + number, 7))
        local thick, over = crystal[6] * size, math.sqrt(1 + lean_x * lean_x + lean_z * lean_z)
        local ax, ay, az = lean_x / over, 1 / over, lean_z / over
        local root_x, root_z = x + crystal[1] * mirror * size, z + crystal[2] * size
        local turn = chance(plant.x + number, plant.z, 8)
        -- Two ways across the crystal.
        local flat = math.sqrt(ax * ax + ay * ay)
        local px, py = ay / flat, -ax / flat
        local qx, qy, qz = -py * az, px * az, ax * py - ay * px
        local function rim(step, along, wide)
            local angle = (step + turn) * 2 * math.pi / FACETS
            local c, s = math.cos(angle) * thick * wide, math.sin(angle) * thick * wide
            return { root_x + ax * along + px * c + qx * s, ground + ay * along + py * c + qy * s, root_z + az * along + qz * s }
        end
        local tip = { root_x + ax * long, ground + ay * long, root_z + az * long }
        for step = 0, FACETS - 1 do
            local angle = (step + 0.5 + turn) * 2 * math.pi / FACETS
            local nx, nz = px * math.cos(angle) + qx * math.sin(angle), qz * math.sin(angle)
            if nz > -0.5 then
                local lit = -0.75 * nx + 0.35 * nz
                local low, high = rim(step, -0.04, 0.82), rim(step + 1, -0.04, 0.82)
                facet(builder, light, { low, high, rim(step + 1, long * 0.72, 1), rim(step, long * 0.72, 1) }, lit > 0.15 and 0 or 1, vertices)
            end
            facet(builder, light, { rim(step, long * 0.72, 1), rim(step + 1, long * 0.72, 1), tip }, nx < 0.35 and 0 or 1, vertices)
        end
    end
end

-- Bones -------------------------------------------------------------------------------------------

-- FFA's heap: two long tusks crossing, a short one either side, thick at the root and curved to a point.
-- { root x, root z, tip x, tip height, tip z, thickness, sag }.
local TUSKS = {
    { -0.3, 0.12, 0.42, 1.08, -0.02, 0.15, 0.2 }, { 0.26, 0.02, -0.3, 0.92, -0.12, 0.12, 0.14 },
    { -0.12, 0.16, -0.5, 0.56, 0.1, 0.09, 0.08 }, { 0.12, 0.2, 0.52, 0.42, 0.22, 0.1, 0.1 },
}

function StageRemains.tusks(builder, plant, vertices)
    local size, ground = 0.86 + 0.18 * chance(plant.x, plant.z, 53), plant.y
    local x, z = plant.x + 0.5, plant.z + 0.58
    local light = scaled(builder:light(x, ground + 0.6, z + 0.2), 1.1)
    local mirror = chance(plant.x, plant.z, 54) < 0.35 and -1 or 1
    for _, tusk in ipairs(TUSKS) do
        local spine, joints = {}, 6
        for joint = 0, joints do
            local along = joint / joints
            local bow = math.sin(along * math.pi) * tusk[7]
            spine[#spine + 1] = { x + (tusk[1] + (tusk[3] - tusk[1]) * along + (tusk[3] > tusk[1] and bow or -bow)) * size * mirror,
                ground + (0.06 + tusk[4] * along - bow * 0.6) * size, z + (tusk[2] + (tusk[5] - tusk[2]) * along) * size,
                tusk[6] * size * (joint == 0 and 0.7 or 1 - along ^ 1.6 * 0.97) }
        end
        limb(builder, PICTURES.tusks, light, spine, { 0, 1, 2 }, vertices)
    end
end

-- A dead stump ------------------------------------------------------------------------------------

-- Its boughs, each from a height on the trunk: { start height, out x, out z, tip height, thickness }.
local BOUGHS = { { 0.4, -0.44, 0.04, 0.98, 0.1 }, { 0.44, 0.46, 0.02, 1.02, 0.105 }, { 0.5, 0.06, -0.14, 1.16, 0.11 }, { 0.36, 0.36, 0.16, 0.66, 0.07 } }
local ROOTS = 5

function StageRemains.deadwood(builder, plant, vertices)
    local x, z, ground = plant.x + 0.5, plant.z + 0.6, plant.y
    local size, id = 0.9 + 0.18 * chance(plant.x, plant.z, 50), PICTURES.deadwood
    local light, inks = builder:light(x, ground + 0.6, z + 0.25), { 2, 2, 3 }
    limb(builder, id, light, { { x, ground, z, 0.3 * size }, { x, ground + 0.16 * size, z, 0.22 * size }, { x + 0.01, ground + 0.4 * size, z, 0.18 * size },
        { x, ground + 0.62 * size, z - 0.02, 0.13 * size } }, inks, vertices)
    for root = 0, ROOTS - 1 do
        local angle = (root + 0.4 * chance(plant.x + root, plant.z, 51)) * 2 * math.pi / ROOTS + 0.5
        local out_x, out_z = math.cos(angle) * size, math.sin(angle) * size * 0.8
        limb(builder, id, light, { { x + out_x * 0.1, ground + 0.14 * size, z + out_z * 0.1, 0.13 * size }, { x + out_x * 0.26, ground + 0.05, z + out_z * 0.26, 0.09 * size },
            { x + out_x * 0.38, ground - 0.02, z + out_z * 0.38, 0.03 } }, inks, vertices)
    end
    for index, bough in ipairs(BOUGHS) do
        local function near(salt) return 0.16 * (chance(plant.x + index, plant.z, salt) - 0.5) end
        local tip_x, tip_z = (bough[2] + near(52)) * size, bough[3] * size
        local low, high = ground + bough[1] * size, ground + (bough[4] + near(53)) * size
        local elbow = { x + tip_x * 0.55, low + (high - low) * 0.32, z + tip_z * 0.5, bough[5] * 0.75 * size }
        limb(builder, id, light, { { x, low, z, bough[5] * size }, elbow, { x + tip_x, high, z + tip_z, 0.012 } }, inks, vertices)
        limb(builder, id, light, { elbow, { x + tip_x * 0.62 + 0.16 * (tip_x > 0 and -1 or 1) * size, high - 0.06, z + tip_z * 0.8, 0.01 } }, inks, vertices)
    end
    if builder.stage:area_at(plant.x, plant.z).top == StageSnow.GROUND then StageRemains.snowed(builder, light, x, z, ground, size, vertices) end
end

-- The snow on a stump: blown against its root and lying where its boughs part.
function StageRemains.snowed(builder, light, x, z, ground, size, vertices)
    for _, heap in ipairs({ { 0, 0.03, 0.14, 0.44, 0.2, 0.08 }, { 0, 0.6, 0, 0.16, 0.12, 0.07 } }) do
        local at_x, at_y, at_z = x + heap[1] * size, ground + heap[2] * size, z + heap[3] * size
        for step = 0, 9 do
            local a, b = step * math.pi / 5, (step + 1) * math.pi / 5
            painted(builder, StageSnow.GROUND, 0, light, { { at_x + math.cos(a) * heap[4] * size, at_y, at_z + math.sin(a) * heap[5] * size },
                { at_x + math.cos(b) * heap[4] * size, at_y, at_z + math.sin(b) * heap[5] * size }, { at_x, at_y + heap[6], at_z } }, vertices)
        end
    end
end

return StageRemains
