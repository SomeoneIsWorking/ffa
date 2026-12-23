-- The floors of a dungeon, by the floor its look names: one cell each, FFA's own floor picture or stones laid by hand.
local Paint = require("love.render.kit_paint")

local Floors = {}

local LAYER, chance, scaled, lie = Paint.LAYER, Paint.chance, Paint.scaled, Paint.lie
local SQUARES = 2

-- A map's own picture on a level cell, its light read in quarters.
function Floors.picture(builder, id, x, z, y)
    for row = 0, SQUARES - 1 do
        for column = 0, SQUARES - 1 do
            local a, b, c, d = column / SQUARES, (column + 1) / SQUARES, row / SQUARES, (row + 1) / SQUARES
            local function corner(u, v)
                builder:vertex(id, x + u, y, z + v, u * 0.998 + 0.001, v * 0.998 + 0.001, builder:light(x + 0.5 + (u - 0.5) * 0.96, y, z + 0.5 + (v - 0.5) * 0.96))
            end
            corner(a, c); corner(b, c); corner(b, d); corner(a, c); corner(b, d); corner(a, d)
        end
    end
end

function Floors.cobble(builder, x, z)
    -- FFA draws its stones pale; under a room's walls they are to be the quieter of the two.
    Floors.picture(setmetatable({ light = function(_, ...) return scaled(builder:light(...), 0.8) end }, { __index = builder }), 0, x, z, 0)
end

-- One slab, its joint dark, its upper west edges worn light.
local function slab(builder, role, shade, x0, x1, z0, z1, salt)
    local light = scaled(builder:light((x0 + x1) / 2, 0, (z0 + z1) / 2), 0.9 + 0.14 * chance(math.floor(x0 * 8), math.floor(z0 * 8), salt))
    lie(builder, role, shade, light, x0 + 0.02, x1 - 0.02, z0 + 0.02, z1 - 0.02, LAYER)
    if shade > 0 then
        lie(builder, role, shade - 1, light, x0 + 0.02, x1 - 0.02, z0 + 0.02, z0 + 0.05, LAYER * 2)
        lie(builder, role, shade - 1, light, x0 + 0.02, x0 + 0.05, z0 + 0.02, z1 - 0.02, LAYER * 2)
    end
    return light
end

local function ground(builder, role, shade, x, z)
    lie(builder, role, shade, builder:light(x + 0.5, 0, z + 0.5), x, x + 1, z, z + 1, 0)
end

function Floors.flags(builder, x, z)
    ground(builder, "earth", 2, x, z)
    local cut = chance(x, z, 81)
    if cut > 0.7 then slab(builder, "earth", 1, x, x + 0.5, z, z + 1, 82); slab(builder, "earth", 1, x + 0.5, x + 1, z, z + 1, 82)
    elseif cut > 0.4 then slab(builder, "earth", 1, x, x + 1, z, z + 0.5, 82); slab(builder, "earth", 1, x, x + 1, z + 0.5, z + 1, 82)
    else
        local light = slab(builder, "earth", 1, x, x + 1, z, z + 1, 82)
        if cut < 0.025 then
            Paint.bar(builder, "earth", 2, light, x + 0.12, LAYER * 3, z + 0.2, x + 0.5, LAYER * 3, z + 0.45, 0.025, true)
            Paint.bar(builder, "earth", 2, light, x + 0.5, LAYER * 3, z + 0.45, x + 0.62, LAYER * 3, z + 0.9, 0.025, true)
        end
    end
end

function Floors.tiles(builder, x, z)
    ground(builder, "earth", 2, x, z)
    for part = 0, 3 do
        local a, c = x + part % 2 / 2, z + math.floor(part / 2) / 2
        slab(builder, "earth", 1, a, a + 0.5, c, c + 0.5, 84)
    end
end

-- Great dark slabs, for halls whose walls are pale.
function Floors.paving(builder, x, z)
    ground(builder, "earth", 3, x, z)
    slab(builder, "earth", 2, x, x + 1, z, z + 1, 83)
    if chance(x, z, 80) < 0.03 then
        -- No two cracks alike: from one side to another, bent on the way.
        local light, ax, az = builder:light(x + 0.5, 0, z + 0.5), x + 0.05 + 0.2 * chance(z, x, 96), z + 0.1 + 0.8 * chance(x, z, 97)
        for part = 1, 3 do
            local bx, bz = ax + 0.12 + 0.16 * chance(x, z + part, 98), math.max(z + 0.06, math.min(z + 0.94, az + (chance(x + part, z, 99) - 0.5) * 0.7))
            Paint.bar(builder, "earth", 3, light, ax, LAYER * 3, az, bx, LAYER * 3, bz, 0.03 - part * 0.004, true)
            ax, az = bx, bz
        end
    end
end

-- Bricks on edge, laid in pairs turned against each other.
function Floors.bricks(builder, x, z)
    ground(builder, "earth", 3, x, z)
    for part = 0, 3 do
        local a, c = x + part % 2 / 2, z + math.floor(part / 2) / 2
        for brick = 0, 1 do
            local light = scaled(builder:light(a + 0.25, 0, c + 0.25), 0.72 + 0.2 * chance(a * 4 + brick, c * 4, 95))
            if (part == 0 or part == 3) then lie(builder, "earth", 1, light, a + 0.015, a + 0.485, c + brick / 4 + 0.015, c + brick / 4 + 0.235, LAYER)
            else lie(builder, "earth", 1, light, a + brick / 4 + 0.015, a + brick / 4 + 0.235, c + 0.015, c + 0.485, LAYER) end
        end
    end
end

function Floors.chequer(builder, x, z)
    ground(builder, "earth", 3, x, z)
    slab(builder, "earth", (x + z) % 2 == 0 and 1 or 2, x, x + 1, z, z + 1, 85)
end

function Floors.boards(builder, x, z)
    ground(builder, "wood", 3, x, z)
    for board = 0, 3 do
        local c = z + board / 4
        local run = (x + math.floor(chance(0, z * 4 + board, 86) * 3)) % 3
        local light = scaled(builder:light(x + 0.5, 0, c + 0.12), 0.9 + 0.18 * chance(math.floor((x + math.floor(chance(0, z * 4 + board, 86) * 3)) / 3), z * 4 + board, 87))
        lie(builder, "wood", 2, light, x + (run == 0 and 0.02 or 0), x + 1, c + 0.015, c + 0.235, LAYER)
        lie(builder, "wood", 1, light, x + (run == 0 and 0.02 or 0), x + 1, c + 0.015, c + 0.045, LAYER * 2)
        if run == 0 then Paint.disc(builder, "wood", 3, light, x + 0.1, LAYER * 2, c + 0.13, 0.02, 4) end
    end
end

-- Trodden ground: FFA's cave floor picture, with stones and lighter patches scattered over it.
function Floors.earth(builder, x, z)
    Floors.picture(builder, 0, x, z, 0)
    local light = builder:light(x + 0.5, 0, z + 0.5)
    if chance(x, z, 88) > 0.6 then
        Paint.disc(builder, "earth", 1, scaled(light, 0.93), x + 0.3 + 0.4 * chance(x, z, 89), LAYER, z + 0.5, 0.2 + 0.2 * chance(x, z, 90), 7, 0.16)
    end
    for pebble = 0, 1 do
        if chance(x + pebble * 3, z, 91) > 0.72 then
            local a, c = x + 0.15 + 0.7 * chance(x, z, 92 + pebble), z + 0.2 + 0.6 * chance(z, x, 92 + pebble)
            Paint.disc(builder, "earth", 3, light, a + 0.015, LAYER, c + 0.02, 0.06, 6, 0.05)
            Paint.disc(builder, "earth", 0, light, a, LAYER * 2, c, 0.045, 6, 0.035)
        end
    end
end

return Floors
