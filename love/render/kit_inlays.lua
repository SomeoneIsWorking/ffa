-- More that lies on a dungeon's floor, beside what love/render/kit_dressing.lua lays: broad pieces that cover many cells,
-- as a rug, a frame let into the stone or a mosaic, and small things left lying. All of it is flat. A broad piece runs on
-- under what stands on the floor and stops at whatever is sunk or laid in it by FFA.
local Paint = require("love.render.kit_paint")

local LAYER, chance, scaled = Paint.LAYER, Paint.chance, Paint.scaled
local BASE = LAYER * 2
-- What a broad piece does not run under, because it is a hole in the floor or lies in it.
local CUT = { chasm = true, water = true, lava = true, stairs_down = true, stairs_up = true, grating = true, hole = true, carpet = true, border = true, diamond = true, plate = true,
    rune = true, coffin_lid = true, circle_nw = true, circle_ne = true, circle_sw = true, circle_se = true, steps = true, wall = true, throne_top = true, throne_top_left = true,
    throne_top_right = true, outside = true, shut = true }

local Broad, Laid = {}, {}

-- The part of a level polygon on one side of a line: `axis` 1 or 3, kept where it is above (`sign` 1) or below `at`.
local function clip(points, axis, at, sign)
    local kept = {}
    for index, point in ipairs(points) do
        local after = points[index % #points + 1]
        local a, b = (point[axis] - at) * sign, (after[axis] - at) * sign
        if a >= 0 then kept[#kept + 1] = point end
        if (a > 0 and b < 0) or (a < 0 and b > 0) then
            local t = a / (a - b)
            kept[#kept + 1] = { point[1] + (after[1] - point[1]) * t, point[2], point[3] + (after[3] - point[3]) * t }
        end
    end
    return kept
end

-- A level polygon laid cell by cell, so that it takes the light of each and stops where the floor does.
local function lay(self, role, shade, layer, points, glare)
    local west, east, north, south = math.huge, -math.huge, math.huge, -math.huge
    local level = {}
    for index, point in ipairs(points) do
        level[index] = { point[1], BASE + layer * LAYER, point[2] }
        west, east, north, south = math.min(west, point[1]), math.max(east, point[1]), math.min(north, point[2]), math.max(south, point[2])
    end
    for z = math.floor(north), math.ceil(south) - 1 do
        for x = math.floor(west), math.ceil(east) - 1 do
            if not CUT[self:kind(x - self.x0, z - self.z0)] then
                local part = clip(clip(clip(clip(level, 1, x, 1), 1, x + 1, -1), 3, z, 1), 3, z + 1, -1)
                if #part >= 3 then Paint.polygon(self, role, shade, glare or self:light(x + 0.5, 0, z + 0.5), part) end
            end
        end
    end
end
local function rect(self, role, shade, layer, x0, x1, z0, z1) lay(self, role, shade, layer, { { x0, z1 }, { x1, z1 }, { x1, z0 }, { x0, z0 } }) end
local function oval(self, role, shade, layer, x, z, across, deep, sides, turn)
    local points = {}
    sides = sides or 28
    for step = 0, sides - 1 do local angle = (turn or 0) - step * 2 * math.pi / sides; points[#points + 1] = { x + math.cos(angle) * across, z + math.sin(angle) * deep } end
    lay(self, role, shade, layer, points)
end
local function frame(self, role, shade, layer, x0, x1, z0, z1, thick)
    rect(self, role, shade, layer, x0, x1, z0, z0 + thick); rect(self, role, shade, layer, x0, x1, z1 - thick, z1)
    rect(self, role, shade, layer, x0, x0 + thick, z0 + thick, z1 - thick); rect(self, role, shade, layer, x1 - thick, x1, z0 + thick, z1 - thick)
end

-- Woven, fringed at its two ends; a broad one has a medallion.
function Broad.rug(self, x0, x1, z0, z1)
    x0, x1, z0, z1 = x0 + 0.1, x1 - 0.1, z0 + 0.1, z1 - 0.1
    local wide = x1 - x0 >= z1 - z0
    for tassel = 0, math.floor((wide and z1 - z0 or x1 - x0) / 0.12) do
        local at = (wide and z0 or x0) + 0.02 + tassel * 0.12
        if wide then rect(self, "bone", 1, 1, x0 - 0.07, x1 + 0.07, at, at + 0.045) else rect(self, "bone", 1, 1, at, at + 0.045, z0 - 0.07, z1 + 0.07) end
    end
    for ring, look in ipairs({ { "cloth", 3, 0 }, { "cloth", 2, 0.04 }, { "gold", 1, 0.13 }, { "cloth", 3, 0.17 }, { "cloth", 2, 0.24 } }) do rect(self, look[1], look[2], ring + 1, x0 + look[3], x1 - look[3], z0 + look[3], z1 - look[3]) end
    local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
    local long, short = wide and x1 - x0 or z1 - z0, wide and z1 - z0 or x1 - x0
    if short > 1.5 then
        -- A long one has three medallions, the middle one the largest.
        for flower = -1, 1 do
            local size, away = flower == 0 and short or short * 0.6, flower * long * 0.3
            if flower == 0 or long > short * 2 then
                for ring, look in ipairs({ { "cloth", 3, 0.32 }, { "gold", 1, 0.29 }, { "cloth", 1, 0.26 }, { "cloth", 3, 0.17 }, { "gold", 0, 0.08 } }) do
                    oval(self, look[1], look[2], 7 + ring, cx + (wide and away or 0), cz + (wide and 0 or away), look[3] * size * (wide and 1.25 or 1), look[3] * size * (wide and 1 or 1.25), 4)
                end
            end
        end
        for _, corner in ipairs({ { x0, z0 }, { x1, z0 }, { x0, z1 }, { x1, z1 } }) do local a, c = corner[1] + (corner[1] < cx and 0.42 or -0.42), corner[2] + (corner[2] < cz and 0.42 or -0.42); oval(self, "gold", 1, 7, a, c, 0.1, 0.1, 4); oval(self, "cloth", 3, 8, a, c, 0.05, 0.05, 4) end
    else
        for motif = 0, math.floor(long) - 1 do local at = (motif + 0.5) / math.floor(long) * long; local a, c = wide and x0 + at or cx, wide and cz or z0 + at; oval(self, "cloth", 1, 7, a, c, 0.2, 0.15, 4); oval(self, "cloth", 3, 8, a, c, 0.12, 0.09, 4); oval(self, "gold", 0, 9, a, c, 0.05, 0.04, 4) end
    end
end

-- A frame let into the floor: a pale band between dark lines, a lozenge at each corner and half way along each cell.
function Broad.inlay(self, x0, x1, z0, z1)
    x0, x1, z0, z1 = x0 + 0.3, x1 - 0.3, z0 + 0.3, z1 - 0.3
    frame(self, "trim", 3, 1, x0, x1, z0, z1, 0.4); frame(self, "trim", 1, 2, x0 + 0.04, x1 - 0.04, z0 + 0.04, z1 - 0.04, 0.32); frame(self, "cloth", 2, 3, x0 + 0.1, x1 - 0.1, z0 + 0.1, z1 - 0.1, 0.2)
    for _, line in ipairs({ { x0 + 0.2, x1 - 0.2, z0 + 0.2, false }, { x0 + 0.2, x1 - 0.2, z1 - 0.2, false }, { z0 + 0.2, z1 - 0.2, x0 + 0.2, true }, { z0 + 0.2, z1 - 0.2, x1 - 0.2, true } }) do
        local count = math.max(1, math.floor((line[2] - line[1]) * 2 + 0.5))
        for place = 1, count - 1 do
            local at = line[1] + (line[2] - line[1]) * place / count
            oval(self, "trim", 0, 4, line[4] and line[3] or at, line[4] and at or line[3], 0.075, 0.075, 4)
        end
    end
    for _, corner in ipairs({ { x0, z0 }, { x1, z0 }, { x0, z1 }, { x1, z1 } }) do
        local a, c = corner[1] + (corner[1] == x0 and 0.2 or -0.2), corner[2] + (corner[2] == z0 and 0.2 or -0.2)
        for ring, look in ipairs({ { "trim", 3, 0.27 }, { "trim", 1, 0.23 }, { "cloth", 3, 0.14 }, { "gold", 1, 0.08 } }) do rect(self, look[1], look[2], 4 + ring, a - look[3], a + look[3], c - look[3], c + look[3]) end
    end
end

local function field(self, x0, x1, z0, z1, looks)
    local cx, cz, across, deep = (x0 + x1) / 2, (z0 + z1) / 2, (x1 - x0) / 2 - 0.08, (z1 - z0) / 2 - 0.08
    for ring, look in ipairs(looks) do oval(self, look[1], look[2], ring, cx, cz, across * look[3], deep * look[3]) end
    return cx, cz, across, deep
end

-- A star of eight points in a round mosaic, each point half lit and half shaded.
function Broad.star(self, x0, x1, z0, z1)
    local cx, cz, across, deep = field(self, x0, x1, z0, z1, { { "trim", 3, 1 }, { "trim", 1, 0.96 }, { "trim", 3, 0.86 }, { "cloth", 2, 0.83 }, { "gold", 1, 0.56 }, { "cloth", 3, 0.53 } })
    local function point(angle, out, waist, layer, bright, dark)
        local function at(turn, far) return { cx + math.cos(turn) * across * far, cz - math.sin(turn) * deep * far } end
        local tip, left, right, middle = at(angle, out), at(angle + math.pi / 4, waist), at(angle - math.pi / 4, waist), { cx, cz }
        lay(self, "trim", bright, layer, { middle, tip, left }); lay(self, "trim", dark, layer, { middle, right, tip })
    end
    for step = 0, 3 do point(step * math.pi / 2 + math.pi / 4, 0.6, 0.17, 7, 1, 3) end
    for step = 0, 3 do point(step * math.pi / 2, 0.82, 0.17, 8, 0, 2) end
    oval(self, "gold", 3, 9, cx, cz, across * 0.12, deep * 0.12, 10); oval(self, "gold", 1, 10, cx, cz, across * 0.09, deep * 0.09, 10)
end

-- The tree of Mana in small stones, its roots spread to the south.
function Broad.tree(self, x0, x1, z0, z1)
    local cx, cz, across, deep = field(self, x0, x1, z0, z1, { { "trim", 3, 1 }, { "gold", 1, 0.965 }, { "trim", 3, 0.9 }, { "trim", 1, 0.87 }, { "cloth", 3, 0.79 } })
    local function at(u, v) return { cx + u * across, cz + v * deep } end
    lay(self, "wood", 1, 6, { at(-0.36, 0.62), at(-0.08, 0.5), at(0.08, 0.5), at(0.36, 0.62), at(0.1, 0.3), at(0.07, -0.05), at(-0.07, -0.05), at(-0.1, 0.3) })
    for _, crown in ipairs({ { 0, -0.3, 0.36, 2 }, { -0.32, -0.12, 0.23, 2 }, { 0.32, -0.12, 0.23, 2 }, { -0.05, -0.34, 0.25, 1 }, { -0.35, -0.16, 0.13, 1 }, { 0.29, -0.16, 0.13, 1 }, { -0.1, -0.4, 0.11, 0 } }) do local spot = at(crown[1], crown[2]); oval(self, "leaf", crown[4], 9 - crown[4], spot[1], spot[2], across * crown[3], deep * crown[3], 12) end
    for fruit = 0, 5 do local spot = at(-0.38 + fruit * 0.15, -0.2 - 0.18 * (fruit % 2) + (fruit > 3 and 0.1 or 0)); oval(self, "gold", 0, 10, spot[1], spot[2], 0.05, 0.05, 6) end
end

-- A rose, petal over petal.
function Broad.rose(self, x0, x1, z0, z1)
    local cx, cz, across, deep = field(self, x0, x1, z0, z1, { { "trim", 3, 1 }, { "trim", 1, 0.965 }, { "trim", 3, 0.88 }, { "leaf", 3, 0.85 } })
    for leaf = 0, 7 do local angle = (leaf + 0.5) * math.pi / 4; lay(self, "leaf", 2, 5, { { cx + math.cos(angle - 0.2) * across * 0.5, cz - math.sin(angle - 0.2) * deep * 0.5 }, { cx + math.cos(angle) * across * 0.82, cz - math.sin(angle) * deep * 0.82 }, { cx + math.cos(angle + 0.2) * across * 0.5, cz - math.sin(angle + 0.2) * deep * 0.5 } }) end
    for ring, look in ipairs({ { 0.44, 0.25, 8, 2 }, { 0.27, 0.2, 6, 1 } }) do
        for pass = 0, 1 do for petal = 0, look[3] - 1 do
            local angle, size = (petal + ring * 0.5) * 2 * math.pi / look[3], look[2] - pass * 0.045
            oval(self, "cloth", pass == 0 and 3 or look[4], 4 + ring * 2 + pass, cx + math.cos(angle) * across * look[1], cz - math.sin(angle) * deep * look[1], across * size, deep * size, 10)
        end end
    end
    oval(self, "cloth", 3, 10, cx, cz, across * 0.17, deep * 0.17, 10); oval(self, "gold", 1, 11, cx, cz, across * 0.12, deep * 0.12, 10); oval(self, "gold", 0, 12, cx, cz, across * 0.06, deep * 0.06, 8)
end

-- The young moon in a ring of stars.
function Broad.moon(self, x0, x1, z0, z1)
    local cx, cz, across, deep = field(self, x0, x1, z0, z1, { { "trim", 3, 1 }, { "trim", 1, 0.965 }, { "trim", 3, 0.88 }, { "cloth", 3, 0.85 }, { "cloth", 2, 0.6 }, { "cloth", 3, 0.57 } })
    oval(self, "trim", 1, 7, cx, cz, across * 0.45, deep * 0.45); oval(self, "trim", 0, 8, cx - across * 0.015, cz - deep * 0.015, across * 0.42, deep * 0.42); oval(self, "cloth", 3, 9, cx + across * 0.17, cz - deep * 0.05, across * 0.36, deep * 0.36)
    for star = 0, 11 do local angle, size = star * math.pi / 6, star % 3 == 0 and 0.07 or 0.04; oval(self, "gold", star % 3 == 0 and 0 or 1, 7, cx + math.cos(angle) * across * 0.72, cz - math.sin(angle) * deep * 0.72, across * size, deep * size, 4) end
end

-- Rings going out over water from where something fell.
function Broad.ripple(self, x0, x1, z0, z1)
    field(self, x0, x1, z0, z1, { { "trim", 3, 1 }, { "trim", 1, 0.96 }, { "trim", 3, 0.86 }, { "glass", 2, 0.83 }, { "glass", 1, 0.7 }, { "glass", 2, 0.65 }, { "glass", 1, 0.5 }, { "glass", 2, 0.45 }, { "glass", 1, 0.29 }, { "glass", 0, 0.24 }, { "glass", 2, 0.12 } })
end

-- Water running along a channel of tiles, one cell wide either way.
function Broad.rill(self, x0, x1, z0, z1)
    local along = x1 - x0 >= z1 - z0
    local middle = along and (z0 + z1) / 2 or (x0 + x1) / 2
    for ring, look in ipairs({ { "trim", 3, 0.3 }, { "trim", 1, 0.27 }, { "trim", 3, 0.19 }, { "glass", 2, 0.165 } }) do
        if along then rect(self, look[1], look[2], ring, x0, x1, middle - look[3], middle + look[3]) else rect(self, look[1], look[2], ring, middle - look[3], middle + look[3], z0, z1) end
    end
    for ripple = 0, math.floor((along and x1 - x0 or z1 - z0) * 3) - 1 do
        local at, off = (along and x0 or z0) + (ripple + 0.2) / 3, (chance(ripple, math.floor(middle), 561) - 0.5) * 0.2
        if along then rect(self, "glass", ripple % 3 == 0 and 0 or 1, 5, at, at + 0.2, middle + off - 0.018, middle + off + 0.018) else rect(self, "glass", ripple % 3 == 0 and 0 or 1, 5, middle + off - 0.018, middle + off + 0.018, at, at + 0.2) end
    end
end

-- A circle of signs drawn on the floor in chalk.
function Broad.chalk(self, x0, x1, z0, z1)
    local cx, cz, across, deep = (x0 + x1) / 2, (z0 + z1) / 2, (x1 - x0) / 2 - 0.12, (z1 - z0) / 2 - 0.12
    local function at(angle, out) return cx + math.cos(angle) * across * out, cz - math.sin(angle) * deep * out end
    local function stroke(ax, az, bx, bz, thick)
        local dx, dz = bx - ax, bz - az
        local long = math.sqrt(dx * dx + dz * dz)
        local nx, nz = -dz / long * thick / 2, dx / long * thick / 2
        lay(self, "bone", 1, 1, { { ax + nx, az + nz }, { bx + nx, bz + nz }, { bx - nx, bz - nz }, { ax - nx, az - nz } })
    end
    for _, ring in ipairs({ 1, 0.76 }) do
        for step = 0, 27 do if chance(step, ring * 100, 571) > 0.1 then local ax, az = at(step * math.pi / 14, ring); local bx, bz = at((step + 0.92) * math.pi / 14, ring); stroke(ax, az, bx, bz, 0.05) end end
    end
    for side = 0, 2 do for turn = 0, 1 do local ax, az = at(math.pi / 2 + side * 2 * math.pi / 3 + turn * math.pi, 0.76); local bx, bz = at(math.pi / 2 + (side + 1) * 2 * math.pi / 3 + turn * math.pi, 0.76); stroke(ax, az, bx, bz, 0.045) end end
    for sign = 0, 7 do local ax, az = at((sign + 0.5) * math.pi / 4, 0.88); stroke(ax - 0.07, az, ax + 0.07, az, 0.045); if sign % 2 == 0 then stroke(ax, az - 0.07, ax, az + 0.07, 0.045) else stroke(ax - 0.06, az + 0.07, ax + 0.05, az - 0.06, 0.04) end end
end

-- Sand blown in and never swept: one bank with an uneven edge, the wind's ripples across it.
function Broad.drift(self, x0, x1, z0, z1)
    local wide, deep = x1 - x0, z1 - z0
    local count = math.max(2, math.floor(math.max(wide, deep) * 1.7))
    for ring, look in ipairs({ { 2, 0.05 }, { 1, 0 } }) do
        for bank = 0, count - 1 do
            local along = (bank + 0.5) / count
            local cx, cz = x0 + wide * (wide >= deep and along or 0.5), z0 + deep * (wide >= deep and 0.5 or along)
            local across, down = (wide >= deep and 0.62 or wide * 0.42) + 0.12 * chance(bank, x0, 583), (wide >= deep and deep * 0.4 or 0.55) * (0.72 + 0.4 * chance(x0, bank, 584))
            oval(self, "bone", look[1], ring * 2 - 1 + bank % 2, math.max(x0 + across, math.min(x1 - across, cx)), cz + (chance(bank, z0, 582) - 0.5) * 0.3, across + look[2], down + look[2], 11, bank)
        end
    end
    for ripple = 0, count * 2 - 1 do
        local cx, cz = x0 + 0.5 + (wide - 1) * chance(ripple, x0, 585), z0 + deep * (0.3 + 0.4 * chance(z0, ripple, 586))
        for part = 0, 2 do oval(self, "bone", 0, 5, cx + (part - 1) * 0.17, cz + (part == 1 and -0.03 or 0.015), 0.11, 0.022, 6) end
    end
end

-- One cell each ------------------------------------------------------------------------------------------

local function flat(self, role, shade, layer, light, points)
    local level = {}
    for index, point in ipairs(points) do level[index] = { point[1], BASE + layer * LAYER, point[2] } end
    Paint.polygon(self, role, shade, light, level)
end
-- A small rectangle turned by `angle` about its middle.
local function leaf(self, role, shade, layer, light, x, z, wide, deep, angle)
    local c, s = math.cos(angle), math.sin(angle)
    local points = {}
    for index, at in ipairs({ { -wide, deep }, { wide, deep }, { wide, -deep }, { -wide, -deep } }) do points[index] = { x + at[1] / 2 * c + at[2] / 2 * s, z - at[1] / 2 * s + at[2] / 2 * c } end
    flat(self, role, shade, layer, light, points)
end

function Laid.straw(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    for stalk = 0, 25 do leaf(self, "gold", stalk % 3 == 0 and 2 or 1, 1 + stalk % 4, scaled(light, 0.82), x + 0.1 + 0.8 * chance(x + stalk, z, 591), z + 0.14 + 0.72 * chance(x, z + stalk, 592), 0.3, 0.032, 3.14 * chance(stalk, x, 593)) end
end
function Laid.bones(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    for index, bone in ipairs({ { 0.3, 0.34, 0.4 }, { 0.62, 0.28, 2.4 }, { 0.36, 0.72, 1.9 }, { 0.72, 0.76, 0.2 } }) do
        local cx, cz, angle = x + bone[1], z + bone[2], bone[3] + chance(x, z, 601)
        leaf(self, "bone", 3, 1, light, cx, cz, 0.36, 0.085, angle); leaf(self, "bone", 1 - index % 2, 2, light, cx, cz, 0.32, 0.045, angle)
        for _, knob in ipairs({ -0.16, 0.16 }) do Paint.disc(self, "bone", 0, light, cx + math.cos(angle) * knob, BASE + LAYER * 3, cz - math.sin(angle) * knob, 0.045, 7) end
    end
    Paint.skull(self, x + 0.6, 0, z + 0.5, 0.12, light)
end
function Laid.papers(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    for sheet = 0, 2 do
        local cx, cz, angle = x + 0.26 + 0.24 * sheet, z + 0.3 + 0.44 * chance(x + sheet, z, 611), chance(sheet, x + z, 612) * 1.6 - 0.8
        leaf(self, "bone", 3, 1 + sheet * 3, light, cx, cz, 0.27, 0.35, angle); leaf(self, "bone", 0, 2 + sheet * 3, light, cx, cz, 0.235, 0.315, angle)
        for line = -2, 2 do leaf(self, "bone", 2, 3 + sheet * 3, light, cx + line * 0.055 * math.sin(angle), cz + line * 0.055 * math.cos(angle), 0.16, 0.014, angle) end
    end
end
function Laid.petals(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    for petal = 0, 8 do local cx, cz = x + 0.08 + 0.84 * chance(x + petal, z, 621), z + 0.08 + 0.84 * chance(x, z + petal, 622); Paint.disc(self, petal % 3 == 0 and "cloth" or "leaf", 2, light, cx + 0.01, BASE + LAYER, cz + 0.015, 0.062, 6, 0.04); Paint.disc(self, petal % 3 == 0 and "cloth" or "leaf", petal % 2, light, cx, BASE + LAYER * 2, cz, 0.05, 6, 0.03) end
end
-- Broken glass or tile.
function Laid.shards(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    for shard = 0, 8 do
        local cx, cz, angle, size = x + 0.14 + 0.72 * chance(x + shard, z, 631), z + 0.16 + 0.68 * chance(x, z + shard, 632), 6.28 * chance(shard, z, 633), 0.07 + 0.07 * chance(shard, x, 634)
        local function at(turn, far) return { cx + math.cos(angle - turn) * size * far, cz + math.sin(angle - turn) * size * far } end
        flat(self, "glass", 3, 1, light, { at(0, 1.25), at(2.3, 1.1), at(4.1, 0.9) }); flat(self, "glass", shard % 3 == 0 and 0 or 1, 2, light, { at(0, 0.95), at(2.3, 0.8), at(4.1, 0.6) })
    end
end
-- An iron grille over a drain, and the wet round it.
function Laid.drain(self, x, z)
    local light, cx, cz = self:light(x + 0.5, 0, z + 0.5), x + 0.5, z + 0.5
    for ring, look in ipairs({ { "earth", 3, 0.4 }, { "iron", 2, 0.34 }, { "iron", 1, 0.32 }, { "wall", 3, 0.25 } }) do Paint.disc(self, look[1], look[2], ring == 4 and { 0.2, 0.2, 0.24 } or light, cx, BASE + LAYER * ring, cz, look[3], 14) end
    for slot = -1, 1 do leaf(self, "iron", 1, 5, light, cx + slot * 0.13, cz, 0.05, 0.46, 0) end
end
function Laid.mat(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    leaf(self, "wood", 3, 1, light, x + 0.5, z + 0.5, 0.86, 0.66, 0.04)
    for band = 0, 6 do leaf(self, band % 3 == 1 and "cloth" or "wood", 1, 2, scaled(light, 0.92), x + 0.17 + band * 0.11, z + 0.5, 0.085, 0.6, 0.04) end
end
-- A coil of rope with its end trailing.
function Laid.coil(self, x, z)
    local light, cx, cz = self:light(x + 0.5, 0, z + 0.5), x + 0.46, z + 0.5
    leaf(self, "wood", 3, 1, light, cx + 0.32, cz + 0.25, 0.4, 0.08, 0.3); leaf(self, "wood", 0, 2, light, cx + 0.32, cz + 0.25, 0.38, 0.045, 0.3)
    for ring = 0, 3 do Paint.disc(self, "wood", 3, light, cx, BASE + LAYER * (3 + ring * 2), cz, 0.34 - ring * 0.08, 14, 0.29 - ring * 0.07); Paint.disc(self, "wood", ring == 3 and 3 or 0, light, cx, BASE + LAYER * (4 + ring * 2), cz, 0.315 - ring * 0.08, 14, 0.265 - ring * 0.07) end
end

return { broad = Broad, laid = Laid }
