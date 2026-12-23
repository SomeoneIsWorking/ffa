-- What a dungeon file may add to a cave beyond FFA's picture (see love/render/kit_dressing.lua, which draws the rest and
-- calls these): the works of miners, water, roots and beasts on the far wall, and what lies about on the floor.
local Paint = require("love.render.kit_paint")
local Rock = require("love.render.kit_rock")

local Hung, Laid = {}, {}

local LAYER, chance, scaled, plate, lie, polygon = Paint.LAYER, Paint.chance, Paint.scaled, Paint.plate, Paint.lie, Paint.polygon
local round, disc, bar = Paint.round, Paint.disc, Paint.bar
local OUT = 0.14
local BRIGHT = { 1, 1, 1 }

-- On the far wall -------------------------------------------------------------------------------------------

local function beam(self, light, x0, x1, y0, y1, z)
    plate(self, "wood", 3, light, x0, y0, x1, y1, z)
    plate(self, "wood", 2, light, x0 + 0.02, y0 + 0.02, x1 - 0.02, y1 - 0.02, z + LAYER)
    if x1 - x0 > y1 - y0 then plate(self, "wood", 1, light, x0 + 0.02, y1 - 0.06, x1 - 0.02, y1 - 0.02, z + LAYER * 2)
    else plate(self, "wood", 1, light, x0 + 0.02, y0 + 0.02, x0 + 0.06, y1 - 0.02, z + LAYER * 2) end
end
-- A miner's frame of timbers holding up the roof: a post at either end, a cap beam and a brace.
function Hung.props(self, x, z, thing)
    local x0, x1 = x - thing.width / 2 + 0.06, x + thing.width / 2 - 0.06
    local light = self:light(x, 1.2, z + 0.5)
    for index, post in ipairs({ x0, x1 - 0.2 }) do
        local inward = index == 1 and 1 or -1
        bar(self, "wood", 3, light, post + 0.1, 1.3, z + OUT + 0.02, post + 0.1 + inward * 0.42, 1.86, z + OUT + 0.02, 0.15)
        bar(self, "wood", 1, light, post + 0.1, 1.3, z + OUT + 0.03, post + 0.1 + inward * 0.42, 1.86, z + OUT + 0.03, 0.08)
        beam(self, light, post, post + 0.2, 0, 1.86, z + OUT + 0.08)
    end
    beam(self, light, x0 - 0.12, x1 + 0.12, 1.82, 2.06, z + OUT + 0.14)
    lie(self, "wood", 1, light, x0 - 0.12, x1 + 0.12, z, z + OUT + 0.14, 2.06)
    for _, post in ipairs({ x0 + 0.1, x1 - 0.1 }) do disc(self, "iron", 3, light, post, 2.06 + LAYER, z + OUT, 0.035, 6); round(self, "iron", 3, light, post, 1.94, z + OUT + 0.18, 0.035, 6) end
end

-- A pick and a shovel left leaning.
function Hung.tools(self, x, z)
    local light, at = self:light(x, 0.6, z + 0.5), z + OUT + 0.1
    bar(self, "wood", 3, light, x - 0.26, 0.02, at + 0.12, x - 0.12, 1.02, at, 0.09); bar(self, "wood", 1, light, x - 0.26, 0.04, at + 0.13, x - 0.12, 1.02, at + LAYER, 0.045)
    for _, half in ipairs({ { -0.42, 0.86 }, { 0.18, 0.96 } }) do
        bar(self, "iron", 3, light, x - 0.12, 1.06, at + LAYER * 2, x + half[1], half[2], at + LAYER * 2, 0.11); bar(self, "iron", 1, light, x - 0.12, 1.07, at + LAYER * 3, x + half[1] * 0.9, half[2] + 0.02, at + LAYER * 3, 0.05)
    end
    bar(self, "wood", 3, light, x + 0.3, 0.3, at + 0.1, x + 0.2, 1.15, at, 0.08); bar(self, "wood", 1, light, x + 0.3, 0.3, at + 0.11, x + 0.2, 1.15, at + LAYER, 0.04)
    plate(self, "iron", 3, light, x + 0.19, 0, x + 0.43, 0.34, at + 0.13); plate(self, "iron", 1, light, x + 0.215, 0.03, x + 0.405, 0.31, at + 0.14)
end

-- Teeth of rock hanging from the brow, longest in the middle of the run.
function Hung.stalactites(self, x, z, thing)
    local count = thing.width * 4
    for index = 0, count - 1 do
        local at = x - thing.width / 2 + (index + 0.5) / 4 + 0.1 * (chance(x + index, 1, 501) - 0.5)
        local middle = 1 - math.abs((index + 0.5) / count * 2 - 1)
        local long, half = 0.24 + 0.55 * middle + 0.35 * chance(x + index, 2, 501), 0.09 + 0.05 * chance(x + index, 3, 501)
        local light, top, front = self:light(at, 1.7, z + 0.5), self.high - 0.02, z + 0.17 + 0.05 * (index % 2)
        polygon(self, "wall", 3, light, { { at - half - 0.025, top, front }, { at + 0.02, top - long - 0.05, front }, { at + half + 0.025, top, front } })
        polygon(self, "wall", 2, light, { { at - half, top, front + LAYER }, { at + 0.02, top - long, front + LAYER }, { at + half, top, front + LAYER } })
        polygon(self, "wall", 1, light, { { at - half, top, front + LAYER * 2 }, { at + 0.01, top - long * 0.92, front + LAYER * 2 }, { at - half * 0.15, top, front + LAYER * 2 } })
    end
end

-- A column where a stalactite has met its fellow: waisted, ringed, broad at foot and head.
function Hung.column(self, x, z)
    local high = self.high - 0.04
    Paint.turned(self, "wall", x, 0, z + 0.12, { { 0.46, 0, 2 }, { 0.4, 0.16, 2 }, { 0.31, 0.3, 2 }, { 0.27, 0.66, 2 }, { 0.29, 0.74, 1 }, { 0.24, 0.9, 2 }, { 0.23, 1.3, 2 },
        { 0.26, 1.4, 1 }, { 0.27, 1.7, 2 }, { 0.36, 1.98, 2 }, { 0.46, high, 2 } }, 9)
end

-- Creepers let down over the brow, leafy, each strand of its own length.
function Hung.vines(self, x, z, thing)
    for strand = 0, thing.width * 3 - 1 do
        local at, long = x - thing.width / 2 + (strand + 0.3 + 0.4 * chance(x, strand, 511)) / 3, 0.6 + 1.5 * chance(strand, x, 512)
        local front, last_x, last_y = z + OUT + 0.02 * (strand % 3), at, self.high
        local light = self:light(at, 1.4, z + 0.4)
        for part = 1, math.ceil(long / 0.2) do
            local y = self.high - part * 0.2
            if y < 0.1 then break end
            local nx = at + math.sin(part * 0.9 + strand) * 0.05
            bar(self, "leaf", 3, light, last_x, last_y, front, nx, y, front, 0.035)
            local side = part % 2 == 0 and 1 or -1
            round(self, "leaf", 3, light, nx + side * 0.07, y + 0.08, front + LAYER, 0.1, 6, 0.075); round(self, "leaf", part % 3 == 0 and 0 or 1, light, nx + side * 0.075, y + 0.09, front + LAYER * 2, 0.07, 6, 0.05)
            last_x, last_y = nx, y
        end
    end
end

-- A rent in the rock with the fire behind it showing through.
function Hung.fissure(self, x, z)
    local at_x, y = x + 0.1, 1.95
    for part = 0, 5 do
        local nx, ny = at_x + (chance(x, part, 521) - 0.5) * 0.42, y - 0.2 - 0.12 * chance(part, x, 522)
        local wide = 0.17 - math.abs(part - 2.5) * 0.035
        bar(self, "wall", 3, { 0.5, 0.4, 0.4 }, at_x, y, z + OUT, nx, ny, z + OUT, wide + 0.09)
        bar(self, "fire", 2, BRIGHT, at_x, y, z + OUT + LAYER, nx, ny, z + OUT + LAYER, wide); bar(self, "fire", 1, BRIGHT, at_x, y, z + OUT + LAYER * 2, nx, ny, z + OUT + LAYER * 2, wide * 0.5)
        if part == 2 or part == 4 then
            local side = part == 2 and 1 or -1
            bar(self, "wall", 3, { 0.5, 0.4, 0.4 }, nx, ny, z + OUT, nx + side * 0.34, ny + 0.16, z + OUT, 0.12); bar(self, "fire", 2, BRIGHT, nx, ny, z + OUT + LAYER, nx + side * 0.3, ny + 0.14, z + OUT + LAYER, 0.05)
        end
        at_x, y = nx, ny
    end
end

-- An old beast in the stone: a coiled shell, chambers shrinking to its heart. Drawn taller than wide, for the wall is seen from above.
function Hung.fossil(self, x, z)
    local cy, light = 1.1 + 0.2 * chance(x, 1, 531), self:light(x, 1.1, z + 0.4)
    round(self, "wall", 3, scaled(light, 0.8), x, cy, z + OUT, 0.37, 9, 0.6)
    for chamber = 0, 21 do
        local angle, far = 0.6 + chamber * 0.46, 0.3 * 0.925 ^ chamber
        local size = 0.105 * 0.95 ^ chamber
        local px, py = x + math.cos(angle) * far, cy + math.sin(angle) * far * 1.6
        round(self, "bone", 3, light, px, py, z + OUT + LAYER * (1 + chamber * 0.3), size + 0.02, 8, (size + 0.02) * 1.6)
        round(self, "bone", chamber % 2 == 0 and 1 or 2, light, px, py, z + OUT + LAYER * (1.15 + chamber * 0.3), size, 8, size * 1.6)
    end
end

-- Barnacles and weed as high as the tide comes.
function Hung.barnacles(self, x, z, thing)
    for index = 0, thing.width * 8 - 1 do
        local at, y = x - thing.width / 2 + thing.width * (index + chance(x, index, 541)) / (thing.width * 8), 0.08 + 0.62 * chance(index, x, 542)
        local light, size = self:light(at, y, z + 0.4), 0.05 + 0.05 * chance(index, x, 543)
        if index % 4 == 0 then
            for blade = -1, 1 do bar(self, "leaf", blade == 0 and 1 or 2, light, at + blade * 0.05, 0, z + OUT + 0.05, at + blade * 0.09 + 0.04 * chance(index, blade, 544), 0.4 + 0.3 * chance(blade, index, 545), z + OUT, 0.05) end
        else
            round(self, "bone", 3, light, at, y, z + OUT, size, 7, size); round(self, "bone", 1, light, at, y, z + OUT + LAYER, size * 0.72, 7, size * 0.72); round(self, "bone", 3, light, at, y, z + OUT + LAYER * 2, size * 0.26, 6)
        end
    end
end

-- Where something very large has sharpened itself.
function Hung.claws(self, x, z)
    local light = self:light(x, 1.2, z + 0.4)
    for gash = -1, 1 do
        local ax, bx, top = x + gash * 0.2 + 0.16, x + gash * 0.2 - 0.14, 1.8 - 0.1 * math.abs(gash) - 0.08 * gash
        for ring, look in ipairs({ { 3, 0.055 }, { 1, 0.018 } }) do
            local shift = ring == 2 and 0.05 or 0
            polygon(self, "wall", look[1], ring == 1 and scaled(light, 0.45) or light, { { bx + shift, top - 1.05, z + OUT + LAYER * ring }, { (ax + bx) / 2 + look[2] + shift, top - 0.5, z + OUT + LAYER * ring },
                { ax + shift, top, z + OUT + LAYER * ring }, { (ax + bx) / 2 - look[2] + shift, top - 0.5, z + OUT + LAYER * ring } })
        end
    end
end

-- A shelf cut in the rock for one of the dead, who still lies there; a dark empty one now and then.
function Hung.tomb(self, x, z, thing)
    local half, light = thing.width / 2 - 0.08, self:light(x, 1, z + 0.5)
    for level = 0, 1 do
        local y = 0.32 + level * 0.8
        plate(self, "trim", 3, light, x - half, y - 0.06, x + half, y + 0.52, z + OUT); plate(self, "trim", 1, light, x - half + 0.02, y - 0.04, x + half - 0.02, y + 0.5, z + OUT + LAYER)
        plate(self, "wall", 3, { 0.35, 0.33, 0.4 }, x - half + 0.07, y, x + half - 0.07, y + 0.44, z + OUT + LAYER * 2)
        lie(self, "trim", 0, light, x - half, x + half, z + OUT, z + OUT + 0.1, y - 0.03); plate(self, "trim", 2, light, x - half, y - 0.1, x + half, y - 0.03, z + OUT + 0.1)
        if chance(x, level, 551) > 0.25 then
            local at, head = z + OUT + LAYER * 4, chance(level, x, 552) > 0.5 and 1 or -1
            local span = half - 0.2
            round(self, "bone", 1, light, x + head * span, y + 0.1, at, 0.1, 9, 0.15); for _, eye in ipairs({ -0.035, 0.035 }) do round(self, "bone", 3, light, x + head * span + eye, y + 0.13, at + LAYER, 0.024, 5, 0.04) end
            bar(self, "bone", 1, light, x + head * (span - 0.12), y + 0.05, at, x - head * span, y + 0.04, at, 0.075)
            for rib = 0, 2 do bar(self, "bone", 1, light, x + head * (span - 0.2 - rib * 0.07), y + 0.02, at, x + head * (span - 0.17 - rib * 0.07), y + 0.26 - rib * 0.03, at, 0.034) end
        end
    end
end

-- Signs cut deep, with a light of their own in them.
function Hung.runes(self, x, z, thing)
    for sign = 0, thing.width * 2 - 1 do
        local cx, cy, at = x - thing.width / 2 + 0.25 + sign * 0.5, 1.15 + 0.14 * (sign % 2), z + OUT
        local function stroke(ax, ay, bx, by)
            bar(self, "wall", 3, { 0.4, 0.38, 0.45 }, cx + ax, cy + ay, at, cx + bx, cy + by, at, 0.13)
            bar(self, "glow", 1, BRIGHT, cx + ax, cy + ay, at + LAYER, cx + bx, cy + by, at + LAYER, 0.065); bar(self, "glow", 0, BRIGHT, cx + ax, cy + ay, at + LAYER * 2, cx + bx, cy + by, at + LAYER * 2, 0.022)
        end
        local kind = math.floor(chance(x, sign, 561) * 4)
        stroke(0, -0.36, 0, 0.36)
        if kind == 0 then stroke(0, 0.34, 0.15, 0.1); stroke(0.15, 0.1, 0, -0.08) elseif kind == 1 then stroke(-0.14, 0.3, 0.14, -0.02); stroke(0.14, 0.3, -0.14, -0.02)
        elseif kind == 2 then stroke(0, 0.02, -0.15, 0.32); stroke(0, 0.02, 0.15, 0.32) else stroke(0, 0.34, 0.15, 0.16); stroke(0, 0.02, -0.15, -0.18) end
    end
end

-- A sheet of water coming down the rock into a pool at its foot.
function Hung.fall(self, x, z, thing)
    local half, top, at = thing.width / 2 - 0.15, self.high - 0.04, z + OUT
    local light, strips = scaled(self:light(x, 1, z + 0.5), 1.15), math.floor(thing.width * 7)
    for strip = 0, strips - 1 do
        local a, b = x - half + half * 2 * strip / strips, x - half + half * 2 * (strip + 1) / strips
        local edge = strip == 0 or strip == strips - 1
        local from, shade = edge and 0.2 + 0.4 * chance(x, strip, 571) or 0, chance(strip, x, 572)
        plate(self, "glass", edge and 3 or 2, light, a, from, b + 0.004, top, at + 0.05)
        if not edge then
            plate(self, "glass", shade > 0.4 and 1 or 2, light, a + 0.015, 0, b - 0.015, top, at + 0.05 + LAYER)
            local y = 0.3 + 1.2 * chance(strip, x, 574)
            plate(self, "glass", 0, light, a + 0.03, y, b - 0.05, math.min(top, y + 0.35 + 0.5 * chance(strip, x, 575)), at + 0.05 + LAYER * 2)
            if shade > 0.5 then plate(self, "glass", 0, light, a + 0.03, top - 0.2, b - 0.03, top, at + 0.05 + LAYER * 2) end
        end
    end
    if self:kind(math.floor(x) - self.x0, 1) ~= "water" then
        disc(self, "earth", 3, light, x, LAYER * 3, z + 0.36, half + 0.32, 14, 0.38); disc(self, "glass", 2, light, x, LAYER * 4, z + 0.35, half + 0.27, 14, 0.33)
        disc(self, "glass", 1, light, x, LAYER * 5, z + 0.26, half + 0.12, 12, 0.2)
    end
    for froth = 0, strips do disc(self, "glass", 0, light, x - half + half * 2 * froth / strips, LAYER * 6, z + 0.2 + 0.08 * chance(froth, x, 573), 0.085, 7, 0.06) end
end

-- Somebody who looked, stone now, as tall as he stood: feet apart, a hand flung up, half turned back to the wall.
function Hung.victim(self, x, z)
    local at, light = z + 0.22, self:light(x, 0.9, z + 0.7)
    local function limb(ax, ay, bx, by, thick, front)
        bar(self, "trim", 3, light, x + ax, ay, at + front, x + bx, by, at + front, thick + 0.05); bar(self, "trim", 2, light, x + ax, ay, at + front + LAYER, x + bx, by, at + front + LAYER, thick)
        bar(self, "trim", 1, light, x + ax - thick * 0.22, ay, at + front + LAYER * 2, x + bx - thick * 0.22, by, at + front + LAYER * 2, thick * 0.4)
    end
    disc(self, "trim", 3, light, x, LAYER * 3, at + 0.04, 0.32, 10, 0.17); disc(self, "trim", 2, light, x, LAYER * 4, at + 0.03, 0.28, 10, 0.14)
    limb(-0.06, 0.62, -0.13, 0.06, 0.1, 0); limb(0.06, 0.62, 0.15, 0.06, 0.1, 0)
    limb(0.17, 1.28, 0.31, 0.92, 0.07, 0.01); limb(0.31, 0.92, 0.27, 0.62, 0.06, 0.02); limb(-0.17, 1.28, -0.34, 1.5, 0.07, 0.01); limb(-0.34, 1.5, -0.27, 1.92, 0.06, 0.02)
    for ring, look in ipairs({ { 3, 0.03 }, { 2, 0 }, { 1, -0.05 } }) do
        local wide = look[2]
        polygon(self, "trim", look[1], light, { { x - 0.2 - wide, 0.5 - wide, at + 0.04 + LAYER * ring }, { x + (ring == 3 and -0.02 or 0.2 + wide), 0.5 - wide, at + 0.04 + LAYER * ring },
            { x + (ring == 3 and 0 or 0.13 + wide), 0.92, at + 0.04 + LAYER * ring }, { x + (ring == 3 and 0.02 or 0.2 + wide), 1.34 + wide, at + 0.04 + LAYER * ring },
            { x - 0.2 - wide, 1.34 + wide, at + 0.04 + LAYER * ring }, { x - 0.13 - wide, 0.92, at + 0.04 + LAYER * ring } })
    end
    round(self, "trim", 3, light, x, 1.57, at + 0.08, 0.155, 10, 0.25); round(self, "trim", 2, light, x, 1.57, at + 0.08 + LAYER, 0.13, 10, 0.215); round(self, "trim", 1, light, x - 0.03, 1.61, at + 0.08 + LAYER * 2, 0.08, 8, 0.14)
    for _, eye in ipairs({ -0.045, 0.045 }) do round(self, "trim", 3, light, x + eye, 1.57, at + 0.08 + LAYER * 3, 0.018, 5, 0.03) end
    round(self, "trim", 3, light, x, 1.45, at + 0.08 + LAYER * 3, 0.028, 6, 0.05)
end

-- On the floor ----------------------------------------------------------------------------------------------

-- A crack with the fire's glow in it.
function Laid.embers(self, x, z)
    local ax, az = x + 0.08, z + 0.35 + 0.3 * chance(x, z, 601)
    for part = 1, 4 do
        local bx, bz, wide = x + 0.08 + part * 0.21, az + (chance(x + part, z, 602) - 0.5) * 0.4, 0.1 - math.abs(part - 2.5) * 0.02
        bar(self, "earth", 3, BRIGHT, ax, LAYER * 3, az, bx, LAYER * 3, bz, wide + 0.05, true); bar(self, "fire", 2, BRIGHT, ax, LAYER * 4, az, bx, LAYER * 4, bz, wide * 0.6, true); bar(self, "fire", 1, BRIGHT, ax, LAYER * 5, az, bx, LAYER * 5, bz, wide * 0.24, true)
        ax, az = bx, bz
    end
end

function Laid.shells(self, x, z)
    for index = 0, 2 do
        local cx, cz, size = x + 0.2 + 0.3 * index + 0.1 * chance(x, index, 611), z + 0.2 + 0.6 * chance(index, z + x, 612), 0.08 + 0.05 * chance(index, z, 613)
        local light = self:light(cx, 0.1, cz)
        if index == 1 and chance(x, z, 614) > 0.4 then
            for arm = 0, 4 do local angle = arm * 1.257 + 0.3; bar(self, "cloth", 1, light, cx, LAYER * 3, cz, cx + math.cos(angle) * 0.13, LAYER * 3, cz + math.sin(angle) * 0.12, 0.055, true) end
            disc(self, "cloth", 0, light, cx, LAYER * 4, cz, 0.035, 6)
        else
            disc(self, "bone", 3, light, cx + 0.01, LAYER * 3, cz + 0.02, size * 1.15, 8, size); disc(self, "bone", 1, light, cx, LAYER * 4, cz, size, 8, size * 0.85)
            for rib = -1, 1 do bar(self, "bone", 2, light, cx, LAYER * 5, cz + size * 0.6, cx + rib * size * 0.6, LAYER * 5, cz - size * 0.5, 0.016, true) end
        end
    end
end

-- A few old bones, gnawed and scattered.
function Laid.bones(self, x, z)
    local light = self:light(x + 0.5, 0.1, z + 0.5)
    for index = 0, 2 do
        local cx, cz, angle = x + 0.22 + 0.56 * chance(x + index, z, 621), z + 0.22 + 0.56 * chance(x, z + index, 622), chance(index, x + z, 623) * 3.1
        local dx, dz = math.cos(angle) * 0.15, math.sin(angle) * 0.13
        bar(self, "bone", 3, light, cx - dx, LAYER * 3, cz - dz, cx + dx, LAYER * 3, cz + dz, 0.085, true); bar(self, "bone", 1, light, cx - dx, LAYER * 4, cz - dz, cx + dx, LAYER * 4, cz + dz, 0.045, true)
        for _, side in ipairs({ -1, 1 }) do disc(self, "bone", 3, light, cx + dx * side, LAYER * 3, cz + dz * side, 0.062, 7); disc(self, "bone", 1, light, cx + dx * side, LAYER * 4, cz + dz * side, 0.042, 7) end
    end
end

function Laid.leaves(self, x, z)
    for leaf = 0, 6 do
        local cx, cz, angle = x + 0.1 + 0.8 * chance(x + leaf, z, 631), z + 0.1 + 0.8 * chance(x, z + leaf, 632), chance(leaf, x + z, 633) * 3.1
        local light, dx, dz = self:light(cx, 0, cz), math.cos(angle) * 0.075, math.sin(angle) * 0.075
        polygon(self, "leaf", 1 + leaf % 2, light, { { cx - dx, LAYER * (3 + leaf % 2), cz - dz }, { cx + dz * 0.5, LAYER * (3 + leaf % 2), cz - dx * 0.5 }, { cx + dx, LAYER * (3 + leaf % 2), cz + dz }, { cx - dz * 0.5, LAYER * (3 + leaf % 2), cz + dx * 0.5 } })
    end
end

-- A root come up through the floor and gone down again.
function Laid.root(self, x, z)
    -- One winding line over the whole floor, so that a root runs on from cell to cell.
    local function wind(at) return z + 0.5 + math.sin(at * 2.3 + z) * 0.17 + math.sin(at * 5.1) * 0.07 end
    local light, ax, az = self:light(x + 0.5, 0.1, z + 0.5), x, wind(x)
    for part = 1, 5 do
        local bx, bz = x + part * 0.2, wind(x + part * 0.2)
        local wide = 0.15 - math.abs(part - 2.5) * 0.025
        bar(self, "wood", 3, light, ax, LAYER * 3, az + 0.02, bx, LAYER * 3, bz + 0.02, wide + 0.05, true); bar(self, "wood", 2, light, ax, LAYER * 4, az, bx, LAYER * 4, bz, wide, true); bar(self, "wood", 1, light, ax, LAYER * 5, az - 0.03, bx, LAYER * 5, bz - 0.03, wide * 0.3, true)
        if part == 3 then bar(self, "wood", 3, light, ax, LAYER * 3, az, ax + 0.14, LAYER * 3, az + 0.24, 0.08, true); bar(self, "wood", 1, light, ax, LAYER * 4, az, ax + 0.14, LAYER * 4, az + 0.24, 0.035, true) end
        ax, az = bx, bz
    end
end

-- A patch of paler ground, blown or washed there, as long as the thing is wide.
function Laid.drift(self, x, z, thing, cell)
    if cell ~= thing.x then return end
    local half, cx = thing.width / 2, x + thing.width / 2
    local light = self:light(cx, 0, z + 0.5)
    for ring, look in ipairs({ { 1, 1, 1.03 }, { 1, 0.7, 1.13 } }) do
        local points, sides = {}, 9 + thing.width * 3
        for step = 0, sides - 1 do
            local angle, out = -step * 2 * math.pi / sides, look[2] * (0.62 + 0.55 * chance(cx + step, z, 591))
            points[#points + 1] = { math.max(x, math.min(x + thing.width, cx + math.cos(angle) * half * 0.94 * out)), LAYER * (2 + ring), z + 0.5 + math.sin(angle) * 0.42 * out }
        end
        polygon(self, "earth", look[1], scaled(light, look[3]), points)
    end
end

-- Little crystals pushing up through the floor.
function Laid.shards(self, x, z)
    for shard = 0, 4 do
        local cx, cz = x + 0.2 + 0.6 * chance(x + shard, z, 651), z + 0.25 + 0.55 * chance(x, z + shard, 652)
        Paint.spike(self, "glass", cx, 0, cz, 0.05 + 0.03 * chance(shard, x, 653), 0.12 + 0.2 * chance(shard, z, 654), (chance(shard, x + z, 655) - 0.5) * 0.14, 0, { 0, 1, 2 })
    end
end

-- A broken board or two.
function Laid.planks(self, x, z)
    local light = self:light(x + 0.5, 0.1, z + 0.5)
    for index, at in ipairs({ { 0.1, 0.36, 0.84, 0.24 }, { 0.24, 0.8, 0.9, 0.58 } }) do
        local shift = 0.1 * chance(x + index, z, 661)
        bar(self, "wood", 3, light, x + at[1], LAYER * 3, z + at[2] + shift, x + at[3], LAYER * 3, z + at[4] + shift, 0.17, true); bar(self, "wood", 2, light, x + at[1] + 0.02, LAYER * 4, z + at[2] + shift, x + at[3] - 0.02, LAYER * 4, z + at[4] + shift, 0.12, true)
        bar(self, "wood", 1, light, x + at[1] + 0.02, LAYER * 5, z + at[2] + shift - 0.035, x + at[3] - 0.02, LAYER * 5, z + at[4] + shift - 0.035, 0.03, true)
    end
end

-- Gold let fall: a coin here, two there.
function Laid.coins(self, x, z)
    for coin = 0, 5 do
        local cx, cz = x + 0.15 + 0.7 * chance(x + coin, z, 671), z + 0.2 + 0.6 * chance(x, z + coin, 672)
        local light = self:light(cx, 0.1, cz)
        disc(self, "gold", 3, light, cx + 0.01, LAYER * 3, cz + 0.015, 0.065, 8, 0.055); disc(self, "gold", 1, light, cx, LAYER * 4, cz, 0.052, 8, 0.043); disc(self, "gold", 0, light, cx - 0.012, LAYER * 5, cz - 0.01, 0.018, 5)
    end
end

return { hung = Hung, laid = Laid }
