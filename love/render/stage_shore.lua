-- The eastern coast: a beach of shell sand, the great ammonites the sea has washed out on it ($1b), and what lies on
-- the island off it: FFA's round boulder ($3b) and a shut door in the rock. Shapes are designed here; FFA's pictures
-- give their colours. An area's `growth=` names one of `StageShore.GROWTHS`.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageShore = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

local SAND, BRICK = 0x49, 0x55

-- The ammonite: a ribbed tube coiled flat, each turn a part of the size of the one round it. It lies half sunk and
-- leans back, so the coil faces the sky and the camera.
local COIL = { radius = 0.5, turns = 2.5, steps = 20, shrink = 0.46, lean = math.rad(48), sunk = 0.8 }
-- Round the tube's upper side, in parts of a half turn.
local TUBE = { -0.08, 0.2, 0.5, 0.8, 1.08 }

function StageShore.shell(builder, plant, vertices)
    local radius = COIL.radius * (0.92 + 0.14 * chance(plant.x, plant.z, 151))
    local mirror = chance(plant.x, plant.z, 152) > 0.5 and -1 or 1
    local turn, swing = -0.5 - 0.7 * chance(plant.x, plant.z, 153), 0.5 * (chance(plant.x, plant.z, 154) - 0.5)
    local x, y, z = plant.x + 0.5, plant.y + radius * math.cos(COIL.lean) * COIL.sunk, plant.z + 0.55
    local light = builder:light(x, plant.y + 0.7, plant.z + 0.95)
    local cos, sin = math.cos(COIL.lean), math.sin(COIL.lean)
    -- From the coil's own plane (across, up, out of it) to the world.
    local function place(across, up, out)
        local south = out * cos - up * sin
        return { x + across * math.cos(swing) - south * math.sin(swing), y + up * cos + out * sin, z + south * math.cos(swing) + across * math.sin(swing) }
    end
    local function at(step, part)
        local size = radius * COIL.shrink ^ (step / COIL.steps)
        local angle = turn + step * 2 * math.pi / COIL.steps
        local rib = step % 2 == 0 and 1.07 or 0.93
        local middle, half = size * (1 + COIL.shrink) / 2, size * (1 - COIL.shrink) / 2 * rib
        local around = math.pi * part
        local out = middle + math.cos(around) * half
        return place(mirror * math.cos(angle) * out, math.sin(angle) * out, math.sin(around) * half * 1.25)
    end
    for step = 0, COIL.turns * COIL.steps - 1 do
        for part = 1, #TUBE - 1 do
            local number = (part == 1 or part == 4) and 2 or step % 2 == 0 and 1 or 0
            painted(builder, PICTURES.shell, number, scaled(light, 1.12), { at(step, TUBE[part]), at(step, TUBE[part + 1]), at(step + 1, TUBE[part + 1]), at(step + 1, TUBE[part]) },
                vertices)
        end
    end
    -- Its mouth is dark, and sand has blown against its foot.
    local mouth, drift = {}, {}
    for index, part in ipairs(TUBE) do mouth[index] = at(0, part) end
    painted(builder, PICTURES.rock_shade, 3, light, mouth, vertices)
    for step = 0, 9 do
        local angle = step * math.pi / 5
        drift[step + 1] = { x + math.cos(angle) * radius * 1.12, plant.y + 0.035, z + 0.1 + math.sin(angle) * radius * 0.72 }
    end
    painted(builder, SAND, 1, light, drift, vertices)
end

-- FFA's boulder, a great cobble wearing its own picture as it is seen from the front.
local BOULDER = { { 0.44, -0.05 }, { 0.5, 0.2 }, { 0.46, 0.48 }, { 0.3, 0.7 }, { 0, 0.78 } }

function StageShore.boulder(builder, plant, vertices)
    local size, sides = 0.94 + 0.14 * chance(plant.x, plant.z, 161), 11
    local x, z = plant.x + 0.5, plant.z + 0.55
    local light = builder:light(x, plant.y + 0.7, plant.z + 0.98)
    local function at(ring, step)
        local angle = step * 2 * math.pi / sides + plant.x
        local reach = BOULDER[ring][1] * size * (0.92 + 0.16 * chance(plant.x + step % sides, plant.z, 162))
        local out_x, up, out_z = math.cos(angle) * reach, BOULDER[ring][2] * size, math.sin(angle) * reach * 0.85
        return { x + out_x, plant.y + up, z + out_z, math.max(0.08, math.min(0.92, 0.5 + out_x * 0.9)), math.max(0.06, math.min(0.86, 0.66 - up * 0.52 + out_z * 0.4)) }
    end
    for ring = 1, #BOULDER - 1 do
        for step = 0, sides - 1 do
            polygon(builder, PICTURES.boulder, scaled(light, 1.08), { at(ring, step), at(ring, step + 1), at(ring + 1, step + 1), at(ring + 1, step) }, vertices)
        end
    end
end

-- What lies on shell sand: pebbles with their shadow, fan shells, now and then a starfish.
local function shells(builder, x, z, level)
    for index = 0, 3 do
        if chance(x, z, 171 + index) > 0.35 then
            local at_x, at_z = x + (index % 2 + 0.2 + 0.6 * chance(x, z, 175 + index)) / 2, z + (math.floor(index / 2) + 0.25 + 0.6 * chance(x, z, 179 + index)) / 2
            local wide, light = 0.045 + 0.035 * chance(x, z, 183 + index), builder:light(at_x, level + 0.05, at_z)
            painted(builder, SAND, 1, light, { { at_x - wide, level + 0.004, at_z + 0.03 }, { at_x + wide * 2, level + 0.004, at_z + 0.03 }, { at_x + wide * 1.6, level + 0.004, at_z - 0.05 },
                { at_x - wide, level + 0.004, at_z - 0.05 } })
            painted(builder, SAND, 2, light, { { at_x - wide, level, at_z }, { at_x + wide, level, at_z }, { at_x + wide * 0.6, level + wide * 1.1, at_z - wide * 0.4 },
                { at_x - wide * 0.7, level + wide * 0.9, at_z - wide * 0.4 } })
            painted(builder, SAND, 0, light, { { at_x - wide * 0.7, level + wide * 0.9, at_z - wide * 0.4 }, { at_x + wide * 0.6, level + wide * 1.1, at_z - wide * 0.4 },
                { at_x + wide * 0.3, level + wide, at_z - wide * 1.4 } })
        end
    end
    local kind = chance(x, z, 187)
    if kind < 0.55 then return end
    local at_x, at_z, turn = x + 0.2 + 0.6 * chance(x, z, 188), z + 0.25 + 0.55 * chance(x, z, 189), chance(x, z, 190) * 2 * math.pi
    local light = builder:light(at_x, level + 0.05, at_z)
    if kind > 0.94 then
        for arm = 0, 4 do
            local angle = turn + arm * 2 * math.pi / 5
            local out_x, out_z = math.cos(angle), math.sin(angle)
            painted(builder, PICTURES.shell, 2, light, { { at_x - out_z * 0.045, level + 0.03, at_z + out_x * 0.045 }, { at_x + out_x * 0.17, level + 0.012, at_z + out_z * 0.17 },
                { at_x + out_z * 0.045, level + 0.03, at_z - out_x * 0.045 }, { at_x, level + 0.05, at_z } })
        end
        return
    end
    for rib = 0, 4 do
        local a, b = turn + (rib - 2.5) * 0.36, turn + (rib - 1.5) * 0.36
        painted(builder, PICTURES.shell, rib % 2, light, { { at_x, level + 0.012, at_z }, { at_x + math.cos(a) * 0.13, level + 0.02, at_z + math.sin(a) * 0.13 },
            { at_x + math.cos((a + b) / 2) * 0.15, level + 0.045, at_z + math.sin((a + b) / 2) * 0.15 }, { at_x + math.cos(b) * 0.13, level + 0.02, at_z + math.sin(b) * 0.13 } })
    end
end

StageShore.GROWTHS = { shells = shells }

-- The shut door: FFA's round-topped door between two dressed jambs under a heavy lintel, a worn step before it.
local JAMB, LINTEL, PROUD = 0.2, 0.34, 0.16

function StageShore.vault(builder, vault)
    local x, y, z, tall = vault.x, vault.y, vault.z + 1.12, Projection.UPRIGHT
    local light = builder:light(x + 0.5, y + 0.6, z + 0.4)
    local function stone(x0, y0, x1, y1, shade)
        local u, v = math.min(1, (x1 - x0)), math.min(1, y1 - y0)
        polygon(builder, BRICK, scaled(light, shade), { { x0, y0, z + PROUD, 0, v }, { x1, y0, z + PROUD, u, v }, { x1, y1, z + PROUD, u, 0 }, { x0, y1, z + PROUD, 0, 0 } })
        painted(builder, BRICK, 0, light, { { x0, y1, z + PROUD }, { x1, y1, z + PROUD }, { x1, y1, z - 0.15 }, { x0, y1, z - 0.15 } })
    end
    painted(builder, PICTURES.rock_shade, 3, { 0.2, 0.2, 0.24 }, { { x - 0.05, y, z }, { x + 1.05, y, z }, { x + 1.05, y + tall + 0.05, z }, { x - 0.05, y + tall + 0.05, z } })
    polygon(builder, builder.atlas.cutout_slots[PICTURES.door], light, { { x, y + 0.05, z + 0.04, 0, 1 }, { x + 1, y + 0.05, z + 0.04, 1, 1 },
        { x + 1, y + tall, z + 0.04, 1, 0 }, { x, y + tall, z + 0.04, 0, 0 } })
    stone(x - JAMB, y, x + 0.04, y + tall, 1)
    stone(x + 0.96, y, x + 1 + JAMB, y + tall, 0.85)
    stone(x - JAMB - 0.1, y + tall, x + 1 + JAMB + 0.1, y + tall + LINTEL, 1)
    stone(x + 0.36, y + tall + 0.05, x + 0.64, y + tall + LINTEL + 0.12, 1.15)
    stone(x - 0.1, y - 0.1, x + 1.1, y + 0.06, 1)
end

return StageShore
