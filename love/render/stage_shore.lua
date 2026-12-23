-- The eastern coast: a beach of shell sand, the great ammonites the sea has washed out on it ($1b), and what lies on
-- the island off it: FFA's round boulder ($3b) and a shut door in the rock. Shapes are designed here; FFA's pictures
-- give their colours. An area's `growth=` names one of `StageShore.GROWTHS`.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageShore = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

local SAND, BRICK = 0x49, 0x55

-- The ammonite is FFA's own drawing with a body: its pixels are one domed skin, which share their corners so that no camera finds
-- a crack, with a thick rim behind. In pixels: how far the dome stands out, how wide its shoulder is and how thick the rim is.
local SIZE, PIXEL = 16, 1 / 16
local DOME, SHOULDER, RIM = 3.2, 5, 1.6
-- How tall a pixel is to look square from the camera, and how much what stands out is raised for the camera to see it in its place.
local TALL, RISE = PIXEL * Projection.UPRIGHT, math.tan(math.rad(Projection.PITCH_DEGREES))
-- How the light falls on the rim's top, west and east, and how much a slope of the dome changes it to the sky and to the east.
local TOP, WEST, EAST, SKY, SIDE = 1, 0.9, 0.7, 0.05, 0.05

-- FFA's picture parted from the sand round it: how far each pixel of the shell stands out, or nil.
local function domed(picture)
    local sand, queue = {}, {}
    local function key(row, column) return (row - 1) * SIZE + column end
    local function reach(row, column)
        if row < 1 or row > SIZE or column < 1 or column > SIZE or sand[key(row, column)] or picture[key(row, column)] ~= 0 then return end
        sand[key(row, column)] = true
        queue[#queue + 1] = { row, column }
    end
    for at = 1, SIZE do reach(1, at) reach(SIZE, at) reach(at, 1) reach(at, SIZE) end
    while #queue > 0 do
        local at = table.remove(queue)
        for _, step in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do reach(at[1] + step[1], at[2] + step[2]) end
    end
    local out = {}
    for row = 1, SIZE do
        for column = 1, SIZE do
            if not sand[key(row, column)] then
                local edge = SHOULDER
                for down = -SHOULDER, SHOULDER do
                    for along = -SHOULDER, SHOULDER do
                        local y, x = row + down, column + along
                        if y < 1 or y > SIZE or x < 1 or x > SIZE or sand[key(y, x)] then edge = math.min(edge, math.sqrt(down * down + along * along)) end
                    end
                end
                local short = 1 - edge / SHOULDER
                out[key(row, column)] = DOME * math.sqrt(1 - short * short)
            end
        end
    end
    return out
end

-- One pixel, evenly lit: its own slope would speckle the drawing.
local function pixel(builder, number, light, corners, vertices)
    local u, v = StageModels.ink(builder, PICTURES.shell, number)
    for _, index in ipairs({ 1, 2, 3, 1, 3, 4 }) do
        local corner = corners[index]
        builder:vertex(PICTURES.shell, corner[1], corner[2], corner[3], u, v, light, vertices)
    end
end

local domes = setmetatable({}, { __mode = "k" })

function StageShore.shell(builder, plant, vertices)
    local picture = builder.metatiles[PICTURES.shell + 1]
    local dome = domes[picture] or domed(picture)
    domes[picture] = dome
    local light = builder:light(plant.x + 0.5, plant.y + 0.7, plant.z + 0.95)
    local function out(row, column)
        return row >= 1 and row <= SIZE and column >= 1 and column <= SIZE and dome[(row - 1) * SIZE + column] or nil
    end
    -- The corner above and west of a pixel: midway between the pixels that meet there; `back` lies behind it, on the rim.
    local function corner(row, column, back)
        local sum, count = 0, 0
        for down = -1, 0 do
            for along = -1, 0 do
                local stands = out(row + down, column + along)
                if stands then sum, count = sum + stands, count + 1 end
            end
        end
        local stands = back and 0 or sum / count
        return { plant.x + (column - 1) * PIXEL, plant.y + (SIZE + 1 - row) * TALL + stands * PIXEL * RISE, plant.z + 0.82 + (stands - (back and RIM or 0)) * PIXEL }
    end
    for row = 1, SIZE do
        for column = 1, SIZE do
            local stands = out(row, column)
            if stands then
                local number = picture[(row - 1) * SIZE + column]
                local down, along = (out(row + 1, column) or 0) - (out(row - 1, column) or 0), (out(row, column + 1) or 0) - (out(row, column - 1) or 0)
                local a, b, c, d = corner(row + 1, column), corner(row + 1, column + 1), corner(row, column + 1), corner(row, column)
                pixel(builder, number, scaled(light, 1 + math.max(-0.3, math.min(0.3, down * SKY + along * SIDE))), { a, b, c, d }, vertices)
                local function rim(from, to, behind_from, behind_to, shade)
                    pixel(builder, 2, scaled(light, shade), { from, to, behind_to, behind_from }, vertices)
                end
                if not out(row - 1, column) then rim(d, c, corner(row, column, true), corner(row, column + 1, true), TOP) end
                if not out(row, column - 1) then rim(a, d, corner(row + 1, column, true), corner(row, column, true), WEST) end
                if not out(row, column + 1) then rim(b, c, corner(row + 1, column + 1, true), corner(row, column + 1, true), EAST) end
            end
        end
    end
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
