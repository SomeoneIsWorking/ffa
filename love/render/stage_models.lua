-- What stands in a hand-designed stage, modelled as the thing it is: the log hut, conifers, desert
-- plants, vines, stone steps, boulders and grass. FFA's pictures say what each thing is and give its
-- pixels; the shape is designed here. Every function adds triangles to a love/render/stage_geometry.lua
-- builder. North is never seen, so nothing models its own back.
local Projection = require("love.render.projection")
local Stage = require("love.world.stage")

local StageModels = {}

-- FFA's outdoor pictures by what they are ($xx metatiles of map $00's tileset).
local PICTURES = {
    grass_lip = 0x64, rock_lip = 0x31, rock = 0x41, rock_foot = 0x51, rock_shade = 0x42,
    grass = 0x00, vine = 0x0B, stairs = 0x2B, roof = 0x5D, wall = 0x5E, door = 0x2E, tree = 0x37, aloe = 0x46,
    bush = 0x36, post = 0x4E, palisade = 0x4F, gate = 0x7C, grain = 0x24, bridge = 0x2A,
}
StageModels.PICTURES = PICTURES

local PIXEL = 1 / 16
-- One FFA character's height in the world: the door is exactly this high.
local HERO = Projection.UPRIGHT
-- Toward the afternoon sun: west, a little south, high.
local SUN = { -0.66, 0.68, 0.32 }
-- How far a leaf's tip moves in the wind, as the vertex's sway weight (love/render/stage_gpu.lua).
local LEAF_SWAY, TREE_SWAY, GRASS_SWAY = 0.35, 0.5, 0.6

-- A repeatable random number from 0 to 1 for a place.
local function chance(x, z, salt)
    local value = math.sin(x * 127.1 + z * 311.7 + salt * 74.7) * 43758.5453
    return value - math.floor(value)
end
StageModels.chance = chance

-- How bright a face is for the way it is turned; a level top is 1.
local function facing(a, b, c)
    local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local vx, vy, vz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
    local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
    local length = math.sqrt(nx * nx + ny * ny + nz * nz)
    if length == 0 then return 1 end
    -- Turned toward the camera, whichever way round the corners were given.
    if ny * -Projection.FORWARD[2] + nz * -Projection.FORWARD[3] < 0 then length = -length end
    local sun = (nx * SUN[1] + ny * SUN[2] + nz * SUN[3]) / length
    return math.max(0.5, math.min(1.12, 0.62 + 0.56 * sun))
end
StageModels.facing = facing

local function scaled(light, factor)
    return { math.min(1, light[1] * factor), math.min(1, light[2] * factor), math.min(1, light[3] * factor) }
end

-- A flat polygon of corners { x, y, z, u, v, sway }, shaded by the way it faces.
local function polygon(builder, id, light, corners, vertices)
    local lit = scaled(light, facing(corners[1], corners[2], corners[3]))
    for index = 2, #corners - 1 do
        for _, corner in ipairs({ corners[1], corners[index], corners[index + 1] }) do
            builder:vertex(id, corner[1], corner[2], corner[3], corner[4], corner[5], lit, vertices, corner[6])
        end
    end
end
StageModels.polygon = polygon

-- The middle of a pixel of picture `id` holding a colour number, for a plainly coloured part.
local function ink(builder, id, number)
    builder.inks = builder.inks or {}
    local key = id * 4 + number
    if not builder.inks[key] then
        for pixel, value in ipairs(builder.metatiles[id + 1]) do
            if value == number then
                builder.inks[key] = { ((pixel - 1) % 16 + 0.5) * PIXEL, (math.floor((pixel - 1) / 16) + 0.5) * PIXEL }
                break
            end
        end
    end
    return builder.inks[key][1], builder.inks[key][2]
end

local function painted(builder, id, number, light, points, vertices)
    local u, v = ink(builder, id, number)
    local corners = {}
    for index, point in ipairs(points) do corners[index] = { point[1], point[2], point[3], u, v, point[4] } end
    polygon(builder, id, light, corners, vertices)
end

StageModels.painted = painted

local function disc(builder, id, number, light, x, y, z, radius)
    local points = {}
    for step = 0, 7 do
        local angle = (step + 0.5) * math.pi / 4
        points[#points + 1] = { x + math.cos(angle) * radius, y + math.sin(angle) * radius, z }
    end
    painted(builder, id, number, light, points)
end

-- The log hut -------------------------------------------------------------------------------------

-- A small log cabin as FFA draws it: as much wall as roof, the round-topped door in full view. Four logs on
-- a stone footing carry a steep roof of old boards, its ridge running east to west; the boards end on a beam.
local HUT = { depth = 1.2, wall = HERO * 1.2, footing = 0.12, rise = 0.6, eave = 0.1, verge = 0.12, logs = 4, bulge = 0.13 }
StageModels.HUT = HUT

-- The roof's height over the hut's ground at a distance behind its front wall, nil past its eaves.
function StageModels.roof_height(behind)
    local half = HUT.depth / 2
    if behind < -HUT.eave or behind > HUT.depth + HUT.eave then return nil end
    return HUT.wall + HUT.rise * (1 - math.abs(behind - half) / half)
end

-- A quad facing south or leaning back, from (x0, y0, z0) at its bottom left to (x1, y1, z1) at its top right.
local function slab(builder, id, light, x0, y0, z0, x1, y1, z1, u0, v0, u1, v1)
    polygon(builder, id, light, { { x0, y0, z0, u0, v1 }, { x1, y0, z0, u1, v1 }, { x1, y1, z1, u1, v0 }, { x0, y1, z1, u0, v0 } })
end

-- Round a log from its belly to its crown: { part of its height, how far it stands out, picture row }. FFA's
-- log is one dark row and three of wood.
local LOG = { { 0, 0.0, 4 }, { 0.16, 0.62, 3.6 }, { 0.42, 1, 2.9 }, { 0.68, 0.9, 2.1 }, { 0.88, 0.55, 1.5 }, { 1, 0, 1.05 } }

local function log_wall(builder, hut, front, ground)
    local course = (HUT.wall - HUT.footing) / HUT.logs
    local foot = ground + HUT.footing
    for x = hut.x0, hut.x1 do
        slab(builder, PICTURES.rock, builder:light(x + 0.5, ground + 0.1, front + 0.2), x, ground, front + 0.17, x + 1, foot + 0.03,
            front, 0, 0.1, 1, 0.24)
        for part = 0, 1 do
            local u0, u1 = part / 2, (part + 1) / 2
            local light = builder:light(x + (u0 + u1) / 2, ground + 0.5, front + 0.2)
            for log = 0, HUT.logs - 1 do
                -- The eave shades the top log.
                local shaded = log == HUT.logs - 1 and scaled(light, 0.82) or light
                local row = (HUT.logs - 1 - log) * 4
                for flat = 1, #LOG - 1 do
                    local low, high = LOG[flat], LOG[flat + 1]
                    slab(builder, PICTURES.wall, shaded, x + u0, foot + (log + low[1]) * course, front + low[2] * HUT.bulge,
                        x + u1, foot + (log + high[1]) * course, front + high[2] * HUT.bulge, u0, (row + high[3]) * PIXEL, u1,
                        (row + low[3]) * PIXEL)
                end
            end
        end
    end
    -- The side walls' logs lie in the notches between the front ones and end in sawn rounds.
    for _, x in ipairs({ hut.x0 + 0.13, hut.x1 + 0.87 }) do
        local light = builder:light(x, ground + 0.5, front + 0.3)
        for log = 0, HUT.logs - 2 do
            local y, z, radius = foot + (log + 1) * course, front + HUT.bulge + 0.05, course * 0.34
            for ring, number in ipairs({ 3, 1, 2, 1 }) do
                disc(builder, PICTURES.wall, number, light, x, y, z + ring / 200, radius * (1.2 - ring * 0.24))
            end
        end
    end
end

local function hut_door(builder, hut, front, ground)
    local x, z = hut.door, front + HUT.bulge + 0.03
    local light = builder:light(x + 0.5, ground + 0.4, front + 0.4)
    -- FFA's round-topped door, its corners cut away so the logs show round it.
    slab(builder, builder.atlas.cutout_slots[PICTURES.door], light, x, ground + 0.06, z, x + 1, ground + 0.06 + HERO * 0.97, z, 0, 0, 1, 1)
    -- A flat stone to step up on.
    local x0, x1, z1, y = x + 0.1, x + 0.9, front + 0.4, ground + 0.07
    slab(builder, PICTURES.rock, scaled(light, 1.12), x0, y, z1, x1, y, front, 0.05, 0.1, 0.85, 0.4)
    slab(builder, PICTURES.rock_shade, light, x0, ground, z1, x1, y, z1, 0.05, 0.4, 0.85, 0.5)
end

local function hut_roof(builder, hut, front, ground)
    local left, right = hut.x0 - HUT.verge, hut.x1 + 1 + HUT.verge
    local half = HUT.depth / 2
    local ridge_z, ridge_y = front - half, ground + HUT.wall + HUT.rise
    local eave_z, eave_y = front + HUT.bulge + HUT.eave, ground + HUT.wall - HUT.eave * HUT.rise / half
    local boards = math.floor((right - left) * 4 + 0.5)
    local width = (right - left) / boards
    for board = 0, boards - 1 do
        local x0, x1 = left + board * width, left + (board + 1) * width
        local u0, u1 = (board % 4) / 4, (board % 4 + 1) / 4
        -- Old boards: no two lie quite alike or have weathered alike.
        local lift = 0.05 * chance(board, hut.z, 21)
        local light = scaled(builder:light((x0 + x1) / 2, (ridge_y + eave_y) / 2 + 0.2, (ridge_z + eave_z) / 2),
            0.9 + 0.16 * chance(board, hut.z, 22))
        -- Two courses: the upper boards lap over the lower ones, and their cut ends show.
        local lap = 0.46 + 0.07 * chance(board, hut.z, 23)
        local lap_y, lap_z = eave_y + (ridge_y - eave_y) * lap, eave_z + (ridge_z - eave_z) * lap
        slab(builder, PICTURES.roof, light, x0, eave_y + lift, eave_z, x1, lap_y + lift, lap_z, u0, 6 / 16, u1, 13 / 16)
        slab(builder, PICTURES.roof, scaled(light, 1.08), x0, lap_y + lift + 0.09, lap_z, x1, ridge_y + 0.05, ridge_z, u0, 0, u1, 7 / 16)
        painted(builder, PICTURES.roof, 3, light, { { x0, lap_y + lift, lap_z }, { x1, lap_y + lift, lap_z },
            { x1, lap_y + lift + 0.09, lap_z }, { x0, lap_y + lift + 0.09, lap_z } })
        slab(builder, PICTURES.roof, scaled(light, 0.8), x0, ridge_y + lift, ridge_z, x1, eave_y + lift, front - HUT.depth - HUT.eave,
            u0, 0, u1, 0.5)
        -- The boards' ends over the beam, FFA's last three rows.
        slab(builder, PICTURES.roof, light, x0, eave_y - 0.16, eave_z, x1, eave_y + lift, eave_z, u0, 13 / 16, u1, 1)
    end
    -- A dark cap board along the ridge, and one down each end of the roof.
    local light = builder:light((left + right) / 2, ridge_y + 0.3, ridge_z)
    painted(builder, PICTURES.roof, 3, light, { { left, ridge_y + 0.06, ridge_z + 0.03 }, { right, ridge_y + 0.06, ridge_z + 0.03 },
        { right, ridge_y + 0.09, ridge_z - 0.03 }, { left, ridge_y + 0.09, ridge_z - 0.03 } })
    for _, x in ipairs({ left - 0.03, right - 0.05 }) do
        for strip, number in ipairs({ 3, 2 }) do
            local x0, x1 = x + (strip - 1) * 0.025, x + 0.08 - (strip - 1) * 0.025
            painted(builder, PICTURES.roof, number, light, { { x0, eave_y - 0.16, eave_z + 0.02 + strip / 100 },
                { x1, eave_y - 0.16, eave_z + 0.02 + strip / 100 }, { x1, ridge_y + 0.12, ridge_z + 0.03 }, { x0, ridge_y + 0.12, ridge_z + 0.03 } })
        end
    end
end

function StageModels.hut(builder, hut)
    local front, ground = hut.z + 1, hut.area.level
    log_wall(builder, hut, front, ground)
    hut_door(builder, hut, front, ground)
    hut_roof(builder, hut, front, ground)
end

-- Plants -------------------------------------------------------------------------------------------

-- A conifer: skirts of drooping boughs, each a cone with a ragged hem, on a short trunk. The pixels are
-- the thick of FFA's tree; the boughs toward the sun take its lighter shade.
local BOUGHS = { { 0.16, 0.56, 0.80 }, { 0.52, 0.47, 1.18 }, { 0.90, 0.36, 1.52 }, { 1.24, 0.25, 1.90 } }
local POINTS = 9

function StageModels.tree(builder, plant, vertices)
    local size = 0.9 + 0.22 * chance(plant.x, plant.z, 1)
    local x = plant.x + 0.5 + (chance(plant.x, plant.z, 2) - 0.5) * 0.12
    local z, ground = plant.z + 0.58, plant.y
    local light = builder:light(plant.x + 0.5, ground + 1, plant.z + 0.9)
    local lit_id = builder.atlas.light_slots[PICTURES.tree]
    painted(builder, PICTURES.tree, 3, light, { { x - 0.09, ground, z + 0.1 }, { x + 0.09, ground, z + 0.1 },
        { x + 0.09, ground + 0.4, z + 0.1 }, { x - 0.09, ground + 0.4, z + 0.1 } }, vertices)
    local turn = chance(plant.x, plant.z, 3) * math.pi
    for tier, bough in ipairs(BOUGHS) do
        local hem, radius, tip = ground + bough[1] * size, bough[2] * size, ground + bough[3] * size
        local sway_low, sway_high = TREE_SWAY * (bough[1] / 1.9) ^ 2, TREE_SWAY * (bough[3] / 1.9) ^ 2
        for step = 0, POINTS * 2 - 1 do
            local function rim(index)
                local angle = turn + tier * 0.6 + index * math.pi / POINTS
                local out = index % 2 == 0 and 1 or 0.72
                return x + math.cos(angle) * radius * out, hem + (index % 2 == 0 and 0 or 0.09), z + math.sin(angle) * radius * out,
                    angle
            end
            local ax, ay, az, angle = rim(step)
            local bx, by, bz = rim(step + 1)
            -- Only what faces the camera or the sky; the far side of a cone is hidden behind it.
            local sunny = math.cos(angle + math.pi / POINTS / 2) * SUN[1] + math.sin(angle + math.pi / POINTS / 2) * SUN[3]
            local id = sunny > 0.25 and lit_id or PICTURES.tree
            local u0 = (5 + (step * 2) % 6) / 16
            polygon(builder, id, light, { { ax, ay, az, u0, 13 / 16, sway_low }, { bx, by, bz, u0 + 2 / 16, 13 / 16, sway_low },
                { x, tip, z, u0 + 1 / 16, 6 / 16, sway_high } }, vertices)
        end
    end
end

-- FFA's desert plant: thick leaves rising from one root and bending over, the inner ones steeper. A leaf
-- shows one of the leaves of FFA's picture, light with a dark edge.
local LEAF = { u0 = 0, u1 = 5 / 16, v0 = 4 / 16, v1 = 8 / 16 }
local RINGS = { { 7, 0.52, 0.34, 0 }, { 5, 0.34, 0.72, 0.4 }, { 2, 0.13, 1.02, 0.9 } }

function StageModels.aloe(builder, plant, vertices)
    local size = 0.86 + 0.25 * chance(plant.x, plant.z, 4)
    local x, z, ground = plant.x + 0.5, plant.z + 0.6, plant.y
    local light = builder:light(x, ground + 0.6, z + 0.2)
    local turn = chance(plant.x, plant.z, 5) * math.pi
    for _, ring in ipairs(RINGS) do
        for leaf = 0, ring[1] - 1 do
            local angle = turn + ring[4] + leaf * 2 * math.pi / ring[1]
            local reach, height = ring[2] * size, ring[3] * size
            local out_x, out_z = math.cos(angle), math.sin(angle)
            -- Root, belly and tip: up first, then over.
            local spine = { { 0.05, 0, 0.07 }, { 0.5, 0.8, 0.11 }, { 0.82, 1, 0.075 }, { 1.05, 0.82, 0 } }
            local function edge(at, side)
                local point = spine[at]
                local along, across = point[1] * reach, point[3] * size * side
                return { x + out_x * along - out_z * across, ground + point[2] * height, z + out_z * along + out_x * across,
                    side < 0 and LEAF.u0 or LEAF.u1, LEAF.v1 + (LEAF.v0 - LEAF.v1) * (at - 1) / 3, LEAF_SWAY * ((at - 1) / 3) ^ 2 * 0.6 }
            end
            for at = 1, 3 do
                polygon(builder, PICTURES.aloe, light, { edge(at, -1), edge(at, 1), edge(at + 1, 1), edge(at + 1, -1) }, vertices)
            end
        end
    end
end

-- A shape turned about an upright axis: rings of { radius, height, picture row } from the bottom up, wearing
-- columns `u0` to `u1` of a picture. Only the half toward the camera is built, and a flat lid if `lid`.
local function turned(builder, id, light, x, z, ground, rings, u0, u1, sides, sway, vertices, lid)
    for step = 0, sides - 1 do
        local a, b = step * math.pi / sides, (step + 1) * math.pi / sides
        local function at(index, angle)
            local ring = rings[index]
            return { x - math.cos(angle) * ring[1], ground + ring[2], z + math.sin(angle) * ring[1] * 0.9,
                u0 + (u1 - u0) * (1 - math.cos(angle)) / 2, ring[3], sway * (index - 1) / (#rings - 1) }
        end
        for index = 1, #rings - 1 do
            polygon(builder, id, light, { at(index, a), at(index, b), at(index + 1, b), at(index + 1, a) }, vertices)
        end
    end
    if lid then
        local ring, points = rings[#rings], {}
        for step = 0, sides * 2 - 1 do
            local angle = step * math.pi / sides
            points[#points + 1] = { x + math.cos(angle) * ring[1], ground + ring[2], z + math.sin(angle) * ring[1] * 0.9,
                lid[1] + math.cos(angle) * lid[3], lid[2] + math.sin(angle) * lid[4] }
        end
        polygon(builder, id, light, points, vertices)
    end
end

-- FFA's shrub: two rounded clumps of leaves, the left one lower and in front, wearing FFA's own drawing of them
-- as it is seen from the front; the side toward the sun is a shade lighter. Leaf tips break the outline.
local CLUMPS = { { 0.66, 0.44, 0.37, 1.2 }, { 0.3, 0.62, 0.32, 0.9 } }
-- A clump's outline from the ground up: { part of its radius, part of its height }.
local CLUMP = { { 0.72, 0 }, { 1, 0.22 }, { 1.02, 0.48 }, { 0.84, 0.74 }, { 0.5, 0.93 }, { 0, 1 } }

function StageModels.bush(builder, plant, vertices)
    local size, ground = 0.94 + 0.14 * chance(plant.x, plant.z, 6), plant.y
    local light = builder:light(plant.x + 0.5, ground + 0.8, plant.z + 0.9)
    local dark, sunny = PICTURES.bush, builder.atlas.light_slots[PICTURES.bush]
    local function drawn(x, y, z, sway)
        return { x, y, z, math.max(0.08, math.min(0.94, (x - plant.x - 0.5) / 1.02 + 0.5)),
            math.max(0.2, math.min(0.92, 0.96 - (y - ground) * 0.5 + (z - plant.z - 0.8) * 0.42)), sway }
    end
    for clump, at in ipairs(CLUMPS) do
        local x, z, radius, height = plant.x + at[1], plant.z + at[2], at[3] * size, at[4] * size
        local sides = 12
        local function point(ring, step)
            local angle = step * 2 * math.pi / sides + clump
            -- Every other rib bulges, as leaves do.
            local reach = CLUMP[ring][1] * radius * ((step % sides) % 2 == 0 and 1.06 or 0.92)
            return drawn(x + math.cos(angle) * reach, ground + CLUMP[ring][2] * height, z + math.sin(angle) * reach,
                GRASS_SWAY * 0.2 * CLUMP[ring][2])
        end
        for step = 0, sides - 1 do
            local angle = (step + 0.5) * 2 * math.pi / sides + clump
            local toward = math.cos(angle) * SUN[1] + math.sin(angle) * SUN[3]
            for ring = 1, #CLUMP - 1 do
                local id = toward + CLUMP[ring][2] * 0.6 > 0.42 and sunny or dark
                polygon(builder, id, light, { point(ring, step), point(ring, step + 1), point(ring + 1, step + 1), point(ring + 1, step) }, vertices)
            end
        end
        for leaf = 0, 8 do
            local angle = leaf * 2 * math.pi / 9 + chance(plant.x + clump, plant.z, 7)
            local out_x, out_z, up = math.cos(angle), math.sin(angle), 0.5 + 0.28 * (leaf % 2)
            local base_x, base_y, base_z = x + out_x * radius * 0.8, ground + height * up, z + out_z * radius * 0.8
            local toward = out_x * SUN[1] + out_z * SUN[3]
            polygon(builder, toward > -0.1 and sunny or dark, scaled(light, 1.1), { drawn(base_x - 0.08, base_y, base_z + 0.05, 0), drawn(base_x + 0.08, base_y, base_z + 0.05, 0),
                drawn(base_x + out_x * 0.16, base_y + 0.24, base_z + out_z * 0.12, GRASS_SWAY * 0.3) }, vertices)
        end
    end
end

-- The post a chain is thrown round: a stout peg with a rounded head.
function StageModels.post(builder, plant, vertices)
    local light = builder:light(plant.x + 0.5, plant.y + 0.8, plant.z + 0.9)
    turned(builder, PICTURES.post, light, plant.x + 0.5, plant.z + 0.6, plant.y, { { 0.25, 0, 15 / 16 }, { 0.23, 0.95, 6 / 16 },
        { 0.27, 1.0, 5 / 16 }, { 0.27, 1.3, 3 / 16 }, { 0.2, 1.42, 1.5 / 16 } }, 4 / 16, 12 / 16, 5, 0, vertices, { 0.5, 2 / 16, 0.12, 0.06 })
end

-- Two stakes of a palisade, their heads cut to a point.
function StageModels.palisade(builder, plant, vertices)
    for stake = 0, 1 do
        local x, light = plant.x + 0.25 + stake * 0.5, builder:light(plant.x + 0.25 + stake * 0.5, plant.y + 0.6, plant.z + 0.95)
        local tall = 1.25 + 0.16 * chance(plant.x + stake * 0.5, plant.z, 8)
        turned(builder, PICTURES.palisade, light, x, plant.z + 0.6, plant.y, { { 0.22, 0, 14 / 16 }, { 0.23, tall * 0.72, 5 / 16 },
            { 0.03, tall, 1 / 16 } }, stake * 0.5 + 0.02, stake * 0.5 + 0.48, 5, 0, vertices)
    end
end

-- A closed field gate: two rails and a brace between two posts.
function StageModels.gate(builder, plant, vertices)
    local x, y, z, light = plant.x, plant.y, plant.z + 0.6, builder:light(plant.x + 0.5, plant.y + 0.6, plant.z + 0.95)
    local function beam(x0, y0, x1, y1, thick, front)
        for face, number in ipairs({ 3, 1 }) do
            local edge = (face - 1) * 0.03
            painted(builder, PICTURES.wall, number, light, { { x + x0 + edge, y + y0 + edge, z + front + face / 100 }, { x + x1 - edge, y + y1 + edge, z + front + face / 100 },
                { x + x1 - edge, y + y1 + thick - edge, z + front + face / 100 }, { x + x0 + edge, y + y0 + thick - edge, z + front + face / 100 } }, vertices)
        end
    end
    beam(0.08, 0.2, 0.92, 0.65, 0.15, 0)
    beam(0.06, 0.18, 0.94, 0.18, 0.17, 0.03)
    beam(0.06, 0.66, 0.94, 0.66, 0.17, 0.03)
    beam(0.0, 0, 0.17, 0, 1.0, 0.06)
    beam(0.83, 0, 1.0, 0, 1.0, 0.06)
end

-- Ripe grain in rows, short enough to walk through.
function StageModels.grain(builder, x, z, level, light)
    for row = 0, 2 do
        for stalk = 0, 5 do
            local at_x = x + (stalk + 0.3 + 0.4 * chance(x + stalk, z + row, 9)) / 6
            local at_z, tall = z + (row + 0.6) / 3, 0.32 + 0.14 * chance(x + stalk, z + row, 10)
            painted(builder, PICTURES.grain, stalk % 2, scaled(light, 0.88 + 0.12 * (stalk % 3) / 2), { { at_x - 0.045, level, at_z },
                { at_x + 0.045, level, at_z }, { at_x + 0.03, level + tall, at_z, GRASS_SWAY * 0.5 } })
        end
    end
end

-- A plank bridge climbing over the water between two banks, with a beam and posts at each side.
function StageModels.bridge(builder, bridge)
    local length, x0, x1 = bridge.z1 - bridge.z0, bridge.x + 0.02, bridge.x + 0.98
    local planks = length * 4
    local function deck(along) return bridge.z0 + length * along, Stage.bridge_height(bridge, along) end
    for plank = 0, planks - 1 do
        local za, ya = deck(plank / planks)
        local zb, yb = deck((plank + 1) / planks)
        local light = scaled(builder:light(bridge.x + 0.5, yb + 0.1, (za + zb) / 2), 0.92 + 0.14 * chance(plank, bridge.x, 15))
        local y, row = (ya + yb) / 2, (plank % 3) * 4
        slab(builder, PICTURES.bridge, light, x0, y, zb - 0.03, x1, y, za, 1 / 16, (row + 1) * PIXEL, 15 / 16, (row + 4) * PIXEL)
        slab(builder, PICTURES.bridge, scaled(light, 0.6), x0, y - 0.14, zb - 0.03, x1, y, zb - 0.03, 1 / 16, 6.2 / 16, 15 / 16, 7 / 16)
    end
    for _, x in ipairs({ bridge.x - 0.06, bridge.x + 0.94 }) do
        for part = 0, 5 do
            local za, ya = deck(part / 6)
            local zb, yb = deck((part + 1) / 6)
            local light = builder:light(x + 0.06, yb + 0.6, zb)
            painted(builder, PICTURES.wall, 1, light, { { x, yb + 0.5, zb + 0.02 }, { x + 0.12, yb + 0.5, zb + 0.02 }, { x + 0.12, ya + 0.5, za },
                { x, ya + 0.5, za } })
            painted(builder, PICTURES.wall, 3, light, { { x, yb + 0.4, zb + 0.02 }, { x + 0.12, yb + 0.4, zb + 0.02 },
                { x + 0.12, yb + 0.5, zb + 0.02 }, { x, yb + 0.5, zb + 0.02 } })
        end
        for post = 0, 3 do
            local z, y = deck(post / 3)
            local light = builder:light(x + 0.06, y + 0.4, z + 0.1)
            for face, number in ipairs({ 3, 2 }) do
                local edge = (face - 1) * 0.03
                painted(builder, PICTURES.wall, number, light, { { x - 0.03 + edge, y - 0.35, z + 0.04 + face / 100 }, { x + 0.15 - edge, y - 0.35, z + 0.04 + face / 100 },
                    { x + 0.15 - edge, y + 0.7, z + 0.04 + face / 100 }, { x - 0.03 + edge, y + 0.7, z + 0.04 + face / 100 } })
            end
            painted(builder, PICTURES.wall, 0, light, { { x - 0.03, y + 0.7, z + 0.06 }, { x + 0.15, y + 0.7, z + 0.06 }, { x + 0.15, y + 0.7, z - 0.1 },
                { x - 0.03, y + 0.7, z - 0.1 } })
        end
    end
end

-- Two tufts where FFA's grass picture has its marks.
function StageModels.grass(builder, x, z, level, light)
    for tuft = 1, 2 do
        if chance(x, z, 5 + tuft) > 0.35 and not builder:doorstep(x, z) then
            local at_x = x + (tuft == 1 and 0.22 or 0.7) + (chance(x, z, 8 + tuft) - 0.5) * 0.16
            local at_z = z + (tuft == 1 and 0.28 or 0.74)
            for blade = -1, 1 do
                local lean, height = blade * 0.09, blade == 0 and 0.27 or 0.2
                painted(builder, blade == -1 and PICTURES.grass or PICTURES.tree, blade == -1 and 1 or 2 - blade, light, { { at_x + blade * 0.05 - 0.03, level, at_z },
                    { at_x + blade * 0.05 + 0.03, level, at_z }, { at_x + blade * 0.05 + lean, level + height, at_z, GRASS_SWAY * 0.35 } })
            end
        end
    end
end

-- The turf hanging over a ledge's edge from (x0, z0) to (x1, z1).
function StageModels.turf(builder, x0, z0, x1, z1, level, light)
    local blades = 9
    for blade = 0, blades - 1 do
        local a, b = blade / blades, (blade + 1.25) / blades
        local length = 0.12 + 0.2 * chance(x0 * 9 + blade, z0 * 5 + z1, 11)
        local number = chance(x0 + blade, z0 + level, 12) > 0.5 and 2 or 1
        local ax, az, bx, bz = x0 + (x1 - x0) * a, z0 + (z1 - z0) * a, x0 + (x1 - x0) * b, z0 + (z1 - z0) * b
        painted(builder, number == 1 and PICTURES.grass or PICTURES.tree, number, light, { { ax, level + 0.01, az + 0.02 }, { bx, level + 0.01, bz + 0.02 },
            { (ax + bx) / 2, level - length, (az + bz) / 2 + 0.15 } })
    end
end

-- Climbs -------------------------------------------------------------------------------------------

-- Which pixels of FFA's vine tile are the vine, first and last column of each row; the rest is rock.
StageModels.VINE_MASK = { { 5, 8 }, { 5, 8 }, { 5, 8 }, { 6, 12 }, { 6, 13 }, { 6, 14 }, { 6, 15 }, { 7, 15 }, { 7, 14 },
    { 2, 9 }, { 1, 9 }, { 0, 9 }, { 0, 9 }, { 0, 9 }, { 0, 8 }, { 0, 8 } }
-- The winding stem in that tile: { first row, last row, first column, last column }, edges in pixels.
-- How far up balances one unit toward the camera, on screen.
local RISE = -Projection.UP[3] / Projection.UP[2]
local STEM = { { 0, 3, 5, 9 }, { 3, 9, 6, 10 }, { 9, 13, 7, 10 }, { 13, 14, 6, 9 }, { 14, 16, 5, 9 } }
-- Its two leaves: edge at the stem, outer edge, rows, all in pixels.
local LEAVES = { { stem = 9, tip = 16, top = 3, bottom = 9 }, { stem = 7, tip = 0, top = 9, bottom = 16 } }
-- How far the stem hangs before the rock, how far a leaf's rib and tip lift off it, and how much bigger than in
-- FFA's tile a leaf is: taller, because the camera looks down on the cliff.
-- `wind` is how far the stem swings from side to side in a tile.
local VINE = { out = 0.17, rib = 0.04, tip = 0.1, wide = 1.12, tall = 1.75, droop = 0.02, wind = 0.07 }

-- How far the stem has swung at a distance down the vine: right above a right leaf, left above a left one.
local function swing(down)
    return VINE.wind * math.sin((down - 0.12) * 2 * math.pi)
end

-- One leaf, folded along its rib, growing from the stem at height `y`; with `shadow`, only its dark on the rock.
local function vine_leaf(builder, id, leaf, light, x, y, z, turn, shadow)
    local size = 1 + 0.18 * (turn - 0.5)
    local width, half = (leaf.tip - leaf.stem) * PIXEL * VINE.wide * size, (leaf.bottom - leaf.top) * PIXEL * VINE.tall * size / 2
    local u0, u1, v0, v1 = leaf.stem * PIXEL, leaf.tip * PIXEL, leaf.top * PIXEL, leaf.bottom * PIXEL
    local vm, droop = (v0 + v1) / 2, VINE.droop + 0.06 * turn
    local root_x = x + leaf.stem * PIXEL
    local rib, tip = shadow and 0 or VINE.rib, shadow and 0 or VINE.tip
    local function at(along, up, out, sway)
        -- What stands out from the rock is raised by as much as the camera sees it drop, so the leaf stays round.
        return { root_x + width * along, y - droop * along + half * up + out * RISE, z + out, u0 + (u1 - u0) * along,
            vm - (vm - v0) * up, shadow and 0 or sway }
    end
    local root, end_ = at(0, 0, 0.02, 0), at(1, 0, tip + rib, 0.1)
    local over_root, over_end = at(0, 1, 0, 0), at(1, 1, tip, 0.1)
    local under_root, under_end = at(0, -1, 0, 0), at(1, -1, tip, 0.1)
    if shadow then
        for _, corners in ipairs({ { under_root, under_end, over_end, over_root } }) do polygon(builder, id, light, corners) end
        return
    end
    polygon(builder, id, scaled(light, 1.1), { root, end_, over_end, over_root })
    polygon(builder, id, scaled(light, 0.92), { under_root, under_end, end_, root })
end

-- FFA's vine: one stem winding down the rock, a round leaf to the right and one to the left in every tile.
function StageModels.vine(builder, climb)
    local x, z = climb.x, climb.z + 1
    local id = builder.atlas.cutout_slots[PICTURES.vine]
    local top, drop = climb.top.level, climb.top.level - climb.bottom.level
    for tile = 0, drop - 1 do
        local ceiling = top - tile
        local light = builder:light(x + 0.5, ceiling - 0.5, z + 0.3)
        local dark = scaled(light, 0.3)
        for _, piece in ipairs(STEM) do
            local y1, y0, x0, x1 = ceiling - piece[1] * PIXEL, ceiling - piece[2] * PIXEL, x + piece[3] * PIXEL, x + piece[4] * PIXEL
            local u0, v0, u1, v1 = piece[3] * PIXEL, piece[1] * PIXEL, piece[4] * PIXEL, piece[2] * PIXEL
            local over, under = swing(top - y1), swing(top - y0)
            local function stem(lit, right, down, out)
                polygon(builder, id, lit, { { x0 + under + right, y0 - down, z + out, u0, v1 }, { x1 + under + right, y0 - down, z + out, u1, v1 },
                    { x1 + over + right, y1 - down, z + out, u1, v0 }, { x0 + over + right, y1 - down, z + out, u0, v0 } })
            end
            stem(light, 0, 0, VINE.out)
            stem(dark, 0.07, 0.05, 0.135)
        end
        for side, leaf in ipairs(LEAVES) do
            local y = ceiling - (leaf.top + leaf.bottom) / 2 * PIXEL
            local turn, at_x = chance(x + side, ceiling, 13), x + swing(top - y)
            vine_leaf(builder, id, leaf, light, at_x, y, z + VINE.out + 0.01, turn)
            vine_leaf(builder, id, leaf, dark, at_x + 0.08, y - 0.07, z + 0.14, turn, true)
        end
    end
    -- It grows out of the turf: the stem comes over the edge, with one leaf lying each side of it.
    local light, y = builder:light(x + 0.5, top, z - 0.3), top + 0.03
    slab(builder, id, light, x + 5 * PIXEL, y, z + VINE.out, x + 9 * PIXEL, y, z - 0.12, 5 * PIXEL, 0, 9 * PIXEL, 3 * PIXEL)
    for side, leaf in ipairs(LEAVES) do
        local near = z + 0.12 - 0.13 * side
        slab(builder, id, light, x + math.min(leaf.stem, leaf.tip) * PIXEL, y + 0.02, near + 0.16, x + math.max(leaf.stem, leaf.tip) * PIXEL,
            y + 0.06, near - 0.2, math.min(leaf.stem, leaf.tip) * PIXEL, leaf.top * PIXEL, math.max(leaf.stem, leaf.tip) * PIXEL,
            leaf.bottom * PIXEL)
    end
end

-- Stone steps, four to a tile as FFA draws them, running out from the ledge by the climb's depth.
function StageModels.stairs(builder, climb)
    local top, drop = climb.top.level, climb.top.level - climb.bottom.level
    local steps, run = drop * 4, climb.run
    local x0, x1, back = climb.x, climb.x + 1, climb.z + 1
    for step = 1, steps do
        local y1, y0 = top - (step - 1) * drop / steps, top - step * drop / steps
        local z0, z1 = back + (step - 1) * run / steps, back + step * run / steps
        local light = builder:light(x0 + 0.5, y1 + 0.05, z1 + 0.12)
        local v = ((step - 1) % 4) / 4
        -- FFA's stripe: the light half is the tread, the dark half the riser.
        polygon(builder, PICTURES.stairs, light, { { x0, y1, z1, 0, v + 1.6 / 16 }, { x1, y1, z1, 1, v + 1.6 / 16 },
            { x1, y1, z0, 1, v + 0.4 / 16 }, { x0, y1, z0, 0, v + 0.4 / 16 } })
        polygon(builder, PICTURES.stairs, light, { { x0, y0, z1, 0, v + 3.6 / 16 }, { x1, y0, z1, 1, v + 3.6 / 16 },
            { x1, y1, z1, 1, v + 1.6 / 16 }, { x0, y1, z1, 0, v + 1.6 / 16 } })
    end
    -- Low kerbs hold the flight, at the outer sides of flights that lie together.
    local kerbs = {}
    if not builder:stairs_at(climb.x - 1, climb.z) then kerbs[1] = { x0 - 0.12, x0 + 0.04 } end
    if not builder:stairs_at(climb.x + 1, climb.z) then kerbs[#kerbs + 1] = { x1 - 0.04, x1 + 0.12 } end
    for _, kerb in ipairs(kerbs) do
        local light = builder:light((kerb[1] + kerb[2]) / 2, top - drop / 2, back + run + 0.15)
        local rock, high = builder.atlas.light_slots[PICTURES.rock], 0.14
        polygon(builder, rock, light, { { kerb[1], climb.bottom.level + high, back + run + 0.05, 0, 1 },
            { kerb[2], climb.bottom.level + high, back + run + 0.05, 0.2, 1 }, { kerb[2], top + high, back, 0.2, 0 },
            { kerb[1], top + high, back, 0, 0 } })
        polygon(builder, PICTURES.rock, light, { { kerb[1], climb.bottom.level, back + run + 0.05, 0, 1 },
            { kerb[2], climb.bottom.level, back + run + 0.05, 0.2, 1 }, { kerb[2], climb.bottom.level + high, back + run + 0.05, 0.2, 0.9 },
            { kerb[1], climb.bottom.level + high, back + run + 0.05, 0, 0.9 } })
    end
end

-- A boulder: a lump with a flat crown, in FFA's rock pixels.
function StageModels.stone(builder, stone)
    local x, z, ground, size = stone.x, stone.z, stone.y, stone.size
    local light = builder:light(x, ground + size, z + 0.1)
    local sides, crown = 7, {}
    local function ring(index, radius, height)
        local angle = index * 2 * math.pi / sides + x
        local reach = radius * size * (0.85 + 0.3 * chance(x + index % sides, z, 14))
        return x + math.cos(angle) * reach, ground + height * size, z + math.sin(angle) * reach * 0.85
    end
    for index = 0, sides - 1 do
        local ax, ay, az = ring(index, 0.62, -0.1)
        local bx, by, bz = ring(index + 1, 0.62, -0.1)
        local cx, cy, cz = ring(index + 1, 0.42, 0.62)
        local dx, dy, dz = ring(index, 0.42, 0.62)
        local u = (index % 4) / 4
        polygon(builder, PICTURES.rock, light, { { ax, ay, az, u, 0.6 }, { bx, by, bz, u + 0.25, 0.6 }, { cx, cy, cz, u + 0.25, 0.1 },
            { dx, dy, dz, u, 0.1 } })
        crown[#crown + 1] = { dx, dy, dz, 0.5 + (dx - x) * 0.8, 0.5 + (dz - z) * 0.8 }
    end
    polygon(builder, builder.atlas.light_slots[PICTURES.rock], light, crown)
end

return StageModels
