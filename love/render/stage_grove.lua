-- Plants of the warm south: the palm of the sands, and the firs an axe can fell. Shapes are designed here as
-- in love/render/stage_models.lua; FFA's pictures give their colours.
local StageModels = require("love.render.stage_models")

local StageGrove = {}

local PICTURES = StageModels.PICTURES
local chance, painted, scaled = StageModels.chance, StageModels.painted, StageModels.scaled

-- A palm: a ringed trunk leaning over, a crown of feathered fronds that rise and hang, nuts under it. FFA draws one small palm to a
-- tile, so the crown keeps over its own cell: fronds over the next one would cut whoever stands there to pieces.
local TRUNK = { height = 0.92, rings = 6, foot = 0.085, crown = 0.05, lean = 0.12 }
local FRONDS, FROND_REACH = 9, 0.47
-- Where in its cell a palm stands, counted from the north, and how much shorter its fronds are toward north and south.
local STAND, DEEP = 0.4, 0.85
-- A frond's rib from the crown out: { part of its reach, height over the crown, half width of its leaflets }.
local RIB = { { 0, 0, 0.04 }, { 0.26, 0.13, 0.14 }, { 0.52, 0.13, 0.17 }, { 0.78, 0, 0.13 }, { 1, -0.2, 0 } }
-- How far the leaflets hang below the rib, and how far the wind moves a frond's tip.
local HANG, SWAY = 0.1, 0.25

local function trunk(builder, light, x, z, ground, lean, size, vertices)
    local crown_x, crown_y
    for ring = 0, TRUNK.rings - 1 do
        local function at(part)
            -- It leaves the sand slanting and straightens toward the light.
            return x + lean * math.sin(part * math.pi / 2), ground + TRUNK.height * size * part,
                TRUNK.foot + (TRUNK.crown - TRUNK.foot) * part
        end
        local x0, y0, wide0 = at(ring / TRUNK.rings)
        local x1, y1, wide1 = at((ring + 1) / TRUNK.rings)
        -- Old leaf bases: each ring flares over the one below, lit from the west.
        local flare = wide1 * 1.35
        painted(builder, PICTURES.wall, 2, light, { { x0 - wide0, y0, z }, { x0 + wide0, y0, z }, { x1 + flare, y1, z }, { x1 - flare, y1, z } }, vertices)
        painted(builder, PICTURES.wall, 1, light, { { x0 - wide0, y0, z + 0.01 }, { x0 - wide0 * 0.1, y0, z + 0.01 }, { x1, y1, z + 0.01 },
            { x1 - flare, y1, z + 0.01 } }, vertices)
        painted(builder, PICTURES.wall, 3, light, { { x1 - flare, y1 - 0.03, z + 0.02 }, { x1 + flare, y1 - 0.03, z + 0.02 }, { x1 + flare, y1, z + 0.02 },
            { x1 - flare, y1, z + 0.02 } }, vertices)
        crown_x, crown_y = x1, y1
    end
    return crown_x, crown_y
end

local function frond(builder, light, x, y, z, angle, size, vertices)
    local out_x, out_z = math.cos(angle), math.sin(angle) * DEEP
    local function rib(at)
        local point = RIB[at]
        return x + out_x * point[1] * FROND_REACH * size, y + point[2] * size, z + out_z * point[1] * FROND_REACH * size, point[3] * size,
            SWAY * point[1] ^ 2
    end
    for at = 1, #RIB - 1 do
        local ax, ay, az, wide_a, sway_a = rib(at)
        local bx, by, bz, wide_b, sway_b = rib(at + 1)
        for side = -1, 1, 2 do
            local across_x, across_z = -out_z * side, out_x * side
            -- The half toward the sun is pale, as FFA draws the tops of the leaves.
            local number = (across_x < 0 or across_z > 0.8) and 1 or 2
            local wide = math.max(wide_a, wide_b)
            -- Two leaflets to a piece of rib, each a blade swept toward the tip.
            for leaflet = 0, 1 do
                local from, to = leaflet / 2, (leaflet + 1) / 2
                local function along(part) return ax + (bx - ax) * part, ay + (by - ay) * part, az + (bz - az) * part end
                local fx, fy, fz = along(from)
                local tx, ty, tz = along(to)
                local ex, ey, ez = along(to + 0.35)
                local reach = wide * (at == #RIB - 1 and 0.75 - 0.35 * leaflet or 1)
                painted(builder, PICTURES.palm, number, scaled(light, 1.08), { { fx, fy, fz, sway_a }, { tx, ty, tz, sway_b },
                    { ex + across_x * reach, ey - HANG * size, ez + across_z * reach, sway_b },
                    { fx + across_x * reach * 0.62, fy - HANG * 0.45 * size, fz + across_z * reach * 0.62, sway_a } }, vertices)
            end
            -- The rib's dark line parts the halves.
            painted(builder, PICTURES.palm, 3, light, { { ax, ay + 0.012, az, sway_a }, { bx, by + 0.012, bz, sway_b },
                { bx + across_x * 0.016, by + 0.012, bz + across_z * 0.016, sway_b }, { ax + across_x * 0.016, ay + 0.012, az + across_z * 0.016, sway_a } },
                vertices)
        end
    end
end

function StageGrove.palm(builder, plant, vertices)
    local size, ground = 0.94 + 0.22 * chance(plant.x, plant.z, 31), plant.y
    local lean = (chance(plant.x, plant.z, 32) - 0.5) * 2 * TRUNK.lean
    local x, z = plant.x + 0.5 - lean, plant.z + STAND
    local light = builder:light(plant.x + 0.5, ground + 1, plant.z + 0.9)
    local crown_x, crown_y = trunk(builder, light, x, z, ground, lean, size, vertices)
    for nut = -1, 1 do
        local nx, ny = crown_x + nut * 0.06, crown_y - 0.05 - 0.03 * (nut % 2)
        painted(builder, PICTURES.wall, 3, light, { { nx - 0.05, ny, z + 0.05 }, { nx, ny - 0.055, z + 0.05 }, { nx + 0.05, ny, z + 0.05 },
            { nx, ny + 0.055, z + 0.05 } }, vertices)
    end
    local turn = chance(plant.x, plant.z, 33) * math.pi
    for index = 0, FRONDS - 1 do
        frond(builder, light, crown_x, crown_y, z, turn + index * 2 * math.pi / FRONDS + 0.2 * (chance(plant.x + index, plant.z, 34) - 0.5),
            size * (0.86 + 0.14 * chance(plant.x + index, plant.z, 35)), vertices)
    end
end

-- FFA draws the tree an axe clears away with the picture of any other; its own tile lets it vanish.
StageGrove.fellable = StageModels.tree

return StageGrove
