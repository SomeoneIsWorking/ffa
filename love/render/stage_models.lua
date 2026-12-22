-- What stands in a hand-designed stage, modelled as the thing it is: the log hut, conifers, desert
-- plants, vines, stone steps, boulders and grass. FFA's pictures say what each thing is and give its
-- pixels; the shape is designed here. Every function adds triangles to a love/render/stage_geometry.lua
-- builder. North is never seen, so nothing models its own back.
local Projection = require("love.render.projection")

local StageModels = {}

-- FFA's outdoor pictures by what they are ($xx metatiles of map $00's tileset).
local PICTURES = {
    grass_lip = 0x64, rock_lip = 0x31, rock = 0x41, rock_foot = 0x51, rock_shade = 0x42,
    grass = 0x00, vine = 0x0B, stairs = 0x2B, roof = 0x5D, wall = 0x5E, door = 0x2E, tree = 0x37, aloe = 0x46,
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

-- A cabin one hero-high course of logs tall, two logs' worth of rafters deep, under a plank roof whose
-- ridge runs east to west. FFA's wall picture is four logs; its roof picture is four planks and the beam
-- they end on.
local HUT = { depth = 1.75, wall = HERO * 1.08, rise = 0.72, eave = 0.2, verge = 0.14, logs = 4, bulge = 0.1 }
StageModels.HUT = HUT

-- The roof's height over the hut's ground at a distance behind its front wall, nil past its eaves.
function StageModels.roof_height(behind)
    local half = HUT.depth / 2
    if behind < -HUT.eave or behind > HUT.depth + HUT.eave then return nil end
    return HUT.wall + HUT.rise * (1 - math.abs(behind - half) / half)
end

local function log_wall(builder, hut, front, ground)
    local course = HUT.wall / HUT.logs
    for x = hut.x0, hut.x1 do
        for part = 0, 1 do
            local a, b = part / 2, (part + 1) / 2
            local light = builder:light(x + (a + b) / 2, ground + 0.5, front + 0.15)
            for log = 0, HUT.logs - 1 do
                -- Three flats round each log, so its top catches the sun and its belly is dark.
                local profile = { { 0, 0 }, { 0.3, HUT.bulge }, { 0.7, HUT.bulge }, { 1, 0 } }
                for flat = 1, 3 do
                    local low, high = profile[flat], profile[flat + 1]
                    local y0, y1 = ground + (log + low[1]) * course, ground + (log + high[1]) * course
                    local v0, v1 = 1 - (log + low[1]) / 4, 1 - (log + high[1]) / 4
                    polygon(builder, PICTURES.wall, light, { { x + a, y0, front + low[2], a, v0 },
                        { x + b, y0, front + low[2], b, v0 }, { x + b, y1, front + high[2], b, v1 },
                        { x + a, y1, front + high[2], a, v1 } })
                end
            end
        end
    end
    -- The side walls' logs cross the front ones at the corners and end in sawn rounds.
    for _, x in ipairs({ hut.x0 + 0.17, hut.x1 + 0.83 }) do
        local light = builder:light(x, ground + 0.5, front + 0.3)
        for log = 0, HUT.logs - 1 do
            local y, z = ground + (log + 0.5) * course, front + HUT.bulge + 0.1
            local radius = course * 0.5
            painted(builder, PICTURES.wall, 2, light, { { x - radius * 0.7, y + radius * 0.7, front },
                { x + radius * 0.7, y + radius * 0.7, front }, { x + radius * 0.7, y + radius * 0.7, z },
                { x - radius * 0.7, y + radius * 0.7, z } })
            for ring, number in ipairs({ 3, 1, 2, 0 }) do
                disc(builder, PICTURES.wall, number, light, x, y, z + ring / 200, radius * (1.18 - ring * 0.23))
            end
        end
    end
end

local function hut_door(builder, hut, front, ground)
    local x, z = hut.door, front + HUT.bulge + 0.05
    local light = builder:light(x + 0.5, ground + 0.4, front + 0.4)
    local top = HERO * 0.98
    -- FFA's round-topped door, its corners cut away so the logs show round it.
    polygon(builder, builder.atlas.cutout_slots[PICTURES.door], light, { { x, ground, z, 0, 1 }, { x + 1, ground, z, 1, 1 },
        { x + 1, ground + top, z, 1, 0 }, { x, ground + top, z, 0, 0 } })
    -- A flat stone to step up on.
    local x0, x1, z1, y = x + 0.06, x + 0.94, front + 0.42, ground + 0.09
    local rock = builder.atlas.light_slots[PICTURES.rock]
    polygon(builder, rock, light, { { x0, y, z1, 0.05, 0.4 }, { x1, y, z1, 0.95, 0.4 }, { x1 - 0.06, y, front, 0.95, 0 },
        { x0 + 0.06, y, front, 0.05, 0 } })
    polygon(builder, PICTURES.rock, light, { { x0, ground, z1, 0.05, 0.5 }, { x1, ground, z1, 0.95, 0.5 },
        { x1, y, z1, 0.95, 0.4 }, { x0, y, z1, 0.05, 0.4 } })
end

local function hut_roof(builder, hut, front, ground)
    local left, right = hut.x0 - HUT.verge, hut.x1 + 1 + HUT.verge
    local ridge_z, ridge_y = front - HUT.depth / 2, ground + HUT.wall + HUT.rise
    local slope = HUT.rise / (HUT.depth / 2)
    local eave_y = ground + HUT.wall - HUT.eave * slope
    local planks = math.floor((right - left) * 4 + 0.5)
    local width, bend = (right - left) / planks, 0.06
    local function run(z, y, v, below, below_y, below_v)
        for plank = 0, planks - 1 do
            local x0, x1 = left + plank * width, left + (plank + 1) * width
            local u0, u1 = (plank % 4) / 4, (plank % 4 + 1) / 4
            local light = builder:light((x0 + x1) / 2, (y + below_y) / 2 + 0.15, (z + below) / 2)
            -- Each plank is bowed: a sunny half and a shaded one.
            local middle, um = x0 + width * 0.55, u0 + 0.55 / 4
            polygon(builder, PICTURES.roof, light, { { x0, below_y, below, u0, below_v }, { middle, below_y + bend, below, um, below_v },
                { middle, y + bend, z, um, v }, { x0, y, z, u0, v } })
            polygon(builder, PICTURES.roof, light, { { middle, below_y + bend, below, um, below_v }, { x1, below_y, below, u1, below_v },
                { x1, y, z, u1, v }, { middle, y + bend, z, um, v } })
        end
    end
    run(ridge_z, ridge_y, 0, front + HUT.eave, eave_y, 13 / 16)
    run(front - HUT.depth - HUT.eave, eave_y, 0, ridge_z, ridge_y, 6 / 16)
    -- The beam under the eave and the ridge log, both longer than the roof.
    local function beam(z, y, radius, over)
        local light = builder:light((left + right) / 2, y + 0.2, z + 0.1)
        local x0, x1 = left - over, right + over
        local points = {}
        for step = 0, 4 do
            local angle = -0.9 + step * 0.65
            points[#points + 1] = { y + math.sin(angle) * radius, z + math.cos(angle) * radius }
        end
        local numbers = { 3, 2, 1, 2 }
        for step = 1, 4 do
            painted(builder, PICTURES.roof, numbers[step], light, { { x0, points[step][1], points[step][2] },
                { x1, points[step][1], points[step][2] }, { x1, points[step + 1][1], points[step + 1][2] },
                { x0, points[step + 1][1], points[step + 1][2] } })
        end
    end
    beam(front + HUT.eave - 0.02, eave_y - 0.03, 0.09, 0.03)
    beam(ridge_z, ridge_y + 0.05, 0.1, 0.08)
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

-- Two tufts where FFA's grass picture has its marks.
function StageModels.grass(builder, x, z, level, light)
    for tuft = 1, 2 do
        if chance(x, z, 5 + tuft) > 0.35 then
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

-- A vine hanging on bare rock: FFA's own strands stand off the stone, and leaves turn out of them.
function StageModels.vine(builder, climb)
    local x, z = climb.x, climb.z + 1
    local id = builder.atlas.cutout_slots[PICTURES.vine]
    local top, drop = climb.top.level, climb.top.level - climb.bottom.level
    local function off(y) return 0.15 + 0.03 * math.sin(y * 2.7 + x) end
    for half = 0, drop * 2 - 1 do
        local y1, y0 = top - half / 2, top - (half + 1) / 2
        local light = builder:light(x + 0.5, (y0 + y1) / 2, z + 0.25)
        local v = (half % 2) / 2
        local a, b = 0.02 * (climb.top.level - y1) / drop, 0.02 * (climb.top.level - y0) / drop
        polygon(builder, id, light, { { x, y0, z + off(y0), 0, v + 0.5, b }, { x + 1, y0, z + off(y0), 1, v + 0.5, b },
            { x + 1, y1, z + off(y1), 1, v, a }, { x, y1, z + off(y1), 0, v, a } })
        for leaf = 1, 2 do
            local left = (half + leaf) % 2 == 0
            local at_x = x + 0.5 + (left and -0.22 or 0.2) + (chance(x + leaf, y0, 13) - 0.5) * 0.16
            local at_y = y0 + 0.25 * leaf - 0.05
            local at_z, out = z + off(at_y) + 0.01, left and -0.17 or 0.17
            local tip = { at_x + out * 1.5, at_y - 0.12, at_z + 0.2, 0.12 }
            local fold = { at_x + out * 0.8, at_y + 0.07, at_z + 0.17, 0.08 }
            painted(builder, PICTURES.vine, 1, light, { { at_x, at_y, at_z }, fold, tip })
            painted(builder, PICTURES.vine, 2, light, { { at_x, at_y, at_z }, tip, { at_x + out * 0.5, at_y - 0.16, at_z + 0.12, 0.06 } })
        end
    end
    -- Its roots grip the ledge above.
    local light = builder:light(x + 0.5, top, z - 0.2)
    for root = 0, 3 do
        local at = x + 0.24 + root * 0.17
        painted(builder, PICTURES.vine, root % 2 + 1, light, { { at - 0.05, top + 0.02, z + 0.16 }, { at + 0.05, top + 0.02, z + 0.16 },
            { at + (root - 1.5) * 0.08, top + 0.03, z - 0.22 - 0.1 * (root % 2) } })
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
    -- Two low kerbs hold the flight.
    for _, kerb in ipairs({ { x0 - 0.12, x0 + 0.04 }, { x1 - 0.04, x1 + 0.12 } }) do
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
