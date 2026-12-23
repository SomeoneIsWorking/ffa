-- What a dungeon file adds to a room beyond FFA's picture: things hung on the far wall, and marks on the floor. They
-- stand in nobody's way: what is on the floor is flat.
local KitCaveDressing = require("love.render.kit_cave_dressing")
local KitHangings = require("love.render.kit_hangings")
local KitInlays = require("love.render.kit_inlays")
local Paint = require("love.render.kit_paint")
local StageFurniture = require("love.render.stage_furniture")

local Dressing = {}

local LAYER, chance, scaled, plate, lie, polygon = Paint.LAYER, Paint.chance, Paint.scaled, Paint.plate, Paint.lie, Paint.polygon
local round, disc, bar = Paint.round, Paint.disc, Paint.bar
-- How far what hangs stands out of the wall, before its mouldings.
local OUT = 0.13

-- On the far wall. `x` is the middle of the thing, `z` the wall's face.
local Hung, Laid = {}, {}

for _, kind in ipairs({ "window", "shelf", "arms" }) do
    Hung[kind] = function(self, x, z, thing) StageFurniture[kind](self, { x = x - thing.width / 2, y = 0, z = z - 1 + 0.06, width = thing.width }) end
end

function Hung.torch(self, x, z)
    local light = self:light(x, 1.2, z + 0.3)
    local at = z + OUT + 0.08
    plate(self, "iron", 3, light, x - 0.12, 0.95, x + 0.12, 1.35, z + OUT); plate(self, "iron", 1, light, x - 0.09, 0.98, x + 0.09, 1.32, z + OUT + LAYER)
    plate(self, "wood", 3, light, x - 0.075, 0.86, x + 0.075, 1.5, at + 0.05); plate(self, "wood", 1, light, x - 0.05, 0.88, x + 0.045, 1.48, at + 0.05 + LAYER)
    Paint.flame(self, x, 1.5, at + 0.08, 1.25)
    polygon(self, "iron", 3, light, { { x - 0.1, 1.4, at + 0.24 }, { x + 0.1, 1.4, at + 0.24 }, { x + 0.18, 1.66, at + 0.24 }, { x - 0.18, 1.66, at + 0.24 } })
    polygon(self, "iron", 1, light, { { x - 0.12, 1.52, at + 0.25 }, { x + 0.12, 1.52, at + 0.25 }, { x + 0.15, 1.62, at + 0.25 }, { x - 0.15, 1.62, at + 0.25 } })
end

local function cloth(self, x, z, half, high, low, tail, sign)
    local light, at = scaled(self:light(x, (high + low) / 2, z + 0.4), 1.12), z + OUT
    plate(self, "wood", 3, light, x - half - 0.1, high, x + half + 0.1, high + 0.08, at + 0.03); plate(self, "gold", 1, light, x - half - 0.08, high + 0.03, x + half + 0.08, high + 0.06, at + 0.04)
    local function flag(role, shade, inset, layer)
        local a, b, foot = x - half + inset, x + half - inset, low + inset
        if tail then
            polygon(self, role, shade, light, { { a, foot + 0.22, at + layer * LAYER }, { x, foot, at + layer * LAYER }, { b, foot + 0.22, at + layer * LAYER }, { b, high, at + layer * LAYER }, { a, high, at + layer * LAYER } })
        else plate(self, role, shade, light, a, foot, b, high, at + layer * LAYER) end
    end
    flag("cloth", 3, 0, 0); flag("gold", 1, 0.025, 1); flag("cloth", 2, 0.06, 2)
    sign(light, at + LAYER * 4)
end
function Hung.banner(self, x, z)
    cloth(self, x, z, 0.32, 2.12, 0.78, true, function(light, at)
        round(self, "gold", 1, light, x, 1.52, at, 0.17, 4); round(self, "cloth", 3, light, x, 1.52, at + LAYER, 0.11, 4); round(self, "gold", 0, light, x, 1.52, at + LAYER * 2, 0.05, 8)
        for _, y in ipairs({ 1.9, 1.16 }) do plate(self, "gold", 1, light, x - 0.16, y, x + 0.16, y + 0.035, at) end
    end)
end
function Hung.tapestry(self, x, z, thing)
    cloth(self, x, z, thing.width / 2 - 0.12, 2.1, 0.7, false, function(light, at)
        local wide = thing.width / 2 - 0.3
        for hill = 0, 2 do polygon(self, "leaf", 2 - hill % 2, light, { { x - wide + hill * wide * 0.55, 0.95, at }, { x - wide * 0.1 + hill * wide * 0.55, 0.95, at }, { x - wide * 0.55 + hill * wide * 0.55, 1.3 + 0.1 * (hill % 2), at } }) end
        plate(self, "wood", 2, light, x - 0.05, 0.95, x + 0.05, 1.45, at + LAYER)
        round(self, "leaf", 1, light, x, 1.6, at + LAYER, 0.25, 10); round(self, "leaf", 0, light, x - 0.06, 1.67, at + LAYER * 2, 0.1, 8)
        round(self, "gold", 0, light, x + wide * 0.7, 1.8, at + LAYER, 0.08, 10)
    end)
end

function Hung.painting(self, x, z, thing)
    -- One hangs a likeness upright and a landscape wide, by turns.
    local likeness = math.floor(x / thing.width) % 2 == 0
    local half, low, high, at = likeness and 0.4 or thing.width / 2 - 0.1, likeness and 0.95 or 1.15, likeness and 2.12 or 2.0, z + OUT
    local light = self:light(x, 1.5, z + 0.4)
    plate(self, "gold", 3, light, x - half, low, x + half, high, at); plate(self, "gold", 1, light, x - half + 0.025, low + 0.025, x + half - 0.025, high - 0.025, at + LAYER)
    plate(self, "wood", 3, light, x - half + 0.09, low + 0.09, x + half - 0.09, high - 0.09, at + LAYER * 2)
    if likeness then
        -- A pale face in a dark coat.
        polygon(self, "cloth", 2, light, { { x - 0.29, low + 0.1, at + LAYER * 3 }, { x + 0.29, low + 0.1, at + LAYER * 3 }, { x + 0.12, low + 0.5, at + LAYER * 3 }, { x - 0.12, low + 0.5, at + LAYER * 3 } })
        round(self, "bone", 0, light, x, low + 0.66, at + LAYER * 4, 0.14, 10, 0.2); round(self, "wood", 2, light, x, low + 0.83, at + LAYER * 5, 0.15, 8, 0.08)
    else
        plate(self, "glass", 1, light, x - half + 0.1, low + 0.4, x + half - 0.1, high - 0.1, at + LAYER * 3)
        polygon(self, "leaf", 2, light, { { x - half + 0.1, low + 0.1, at + LAYER * 4 }, { x + half - 0.1, low + 0.1, at + LAYER * 4 }, { x + half - 0.1, low + 0.36, at + LAYER * 4 }, { x - 0.05, low + 0.55, at + LAYER * 4 }, { x - half + 0.1, low + 0.4, at + LAYER * 4 } })
    end
end

function Hung.mirror(self, x, z)
    local light, at = self:light(x, 1.4, z + 0.4), z + OUT
    round(self, "gold", 3, light, x, 1.42, at, 0.36, 16, 0.6); round(self, "gold", 1, light, x, 1.42, at + LAYER, 0.33, 16, 0.57)
    round(self, "glass", 1, light, x, 1.42, at + LAYER * 2, 0.26, 16, 0.49); bar(self, "glass", 0, light, x - 0.12, 1.3, at + LAYER * 3, x + 0.1, 1.72, at + LAYER * 3, 0.07)
end

-- A tall clock in its case, stopped.
function Hung.clock(self, x, z)
    local light, at = self:light(x, 1.2, z + 0.4), z + OUT + 0.1
    plate(self, "wood", 3, light, x - 0.27, 0, x + 0.27, 2.1, at); plate(self, "wood", 2, light, x - 0.24, 0.04, x + 0.24, 2.06, at + LAYER)
    polygon(self, "wood", 1, light, { { x - 0.32, 2.06, at + LAYER }, { x + 0.32, 2.06, at + LAYER }, { x, 2.36, at + LAYER } })
    round(self, "gold", 2, light, x, 1.74, at + LAYER * 2, 0.2, 14); round(self, "bone", 0, light, x, 1.74, at + LAYER * 3, 0.165, 14)
    bar(self, "bone", 3, light, x, 1.74, at + LAYER * 4, x, 1.87, at + LAYER * 4, 0.025); bar(self, "bone", 3, light, x, 1.74, at + LAYER * 4, x + 0.08, 1.7, at + LAYER * 4, 0.025)
    plate(self, "wood", 3, light, x - 0.14, 0.45, x + 0.14, 1.4, at + LAYER * 2); bar(self, "gold", 1, light, x + 0.03, 1.4, at + LAYER * 3, x - 0.03, 0.8, at + LAYER * 3, 0.025); round(self, "gold", 0, light, x - 0.03, 0.76, at + LAYER * 4, 0.075, 10)
end

function Hung.chains(self, x, z)
    local light = self:light(x, 1.2, z + 0.3)
    for _, side in ipairs({ -0.2, 0.2 }) do
        round(self, "iron", 3, light, x + side, 1.72, z + OUT, 0.08, 8)
        for link = 0, 4 do round(self, "iron", link % 2 == 0 and 1 or 3, light, x + side, 1.6 - link * 0.12, z + OUT + LAYER, 0.045, 6, 0.075) end
        round(self, "iron", 3, light, x + side, 0.92, z + OUT + LAYER, 0.12, 10); round(self, "wall", 2, light, x + side, 0.92, z + OUT + LAYER * 2, 0.075, 10)
    end
end

-- Roots that have come through the wall.
function Hung.roots(self, x, z, thing)
    for root = 0, thing.width * 3 do
        local ax, light = x - thing.width / 2 + root / 3, self:light(x, 1.4, z + 0.3)
        local ay = 2.2
        for part = 0, 3 do
            local bx, by = ax + (chance(root + x, part, 301) - 0.5) * 0.36, ay - 0.25 - 0.35 * chance(root, part + x, 302)
            local thick = 0.13 - part * 0.028
            bar(self, "wood", 3, light, ax, ay, z + OUT, bx, by, z + OUT, thick + 0.04); bar(self, "wood", 1, light, ax - 0.015, ay, z + OUT + LAYER, bx - 0.015, by, z + OUT + LAYER, thick * 0.5)
            if by < 0.3 then break end
            ax, ay = bx, by
        end
    end
end

-- A hollow in the wall with something set in it.
local function hollow(self, x, z, set)
    local light, at = self:light(x, 1.1, z + 0.4), z + OUT
    local function arch(role, shade, inset, layer, lit)
        polygon(self, role, shade, lit, { { x - 0.32 + inset, 0.72 + inset, at + layer * LAYER }, { x + 0.32 - inset, 0.72 + inset, at + layer * LAYER }, { x + 0.32 - inset, 1.5, at + layer * LAYER },
            { x + 0.18, 1.74 - inset, at + layer * LAYER }, { x - 0.18, 1.74 - inset, at + layer * LAYER }, { x - 0.32 + inset, 1.5, at + layer * LAYER } })
    end
    arch("trim", 3, 0, 0, light); arch("trim", 1, 0.02, 1, light); arch("trim", 3, 0.09, 2, scaled(light, 0.5))
    Paint.lie(self, "trim", 0, light, x - 0.34, x + 0.34, at, at + 0.12, 0.74); plate(self, "trim", 2, light, x - 0.34, 0.66, x + 0.34, 0.74, at + 0.12)
    set(light, at + 0.05)
end
function Hung.niche(self, x, z) hollow(self, x, z, function() Paint.turned(self, "bone", x, 0.74, z + OUT + 0.05, { { 0.09, 0, 2 }, { 0.16, 0.16, 1 }, { 0.13, 0.32, 0 }, { 0.06, 0.42, 1 }, { 0.09, 0.5, 3 } }, 12) end) end
function Hung.skull(self, x, z)
    hollow(self, x, z, function(light, at)
        Paint.skull(self, x, 0.76, at, 0.22, light)
    end)
end
function Hung.candles(self, x, z)
    local light = self:light(x, 1, z + 0.4)
    plate(self, "wood", 3, light, x - 0.4, 0.78, x + 0.4, 0.86, z + OUT + 0.2); lie(self, "wood", 1, light, x - 0.4, x + 0.4, z + OUT, z + OUT + 0.2, 0.86)
    for index, high in ipairs({ 0.22, 0.34, 0.27, 0.16 }) do
        local at = x - 0.42 + index * 0.17
        plate(self, "bone", 1, light, at - 0.045, 0.86, at + 0.045, 0.86 + high, z + OUT + 0.12); plate(self, "bone", 0, light, at - 0.045, 0.86, at, 0.86 + high, z + OUT + 0.13)
        Paint.flame(self, at, 0.85 + high, z + OUT + 0.12, 0.28)
    end
end

-- A case of books from floor to cornice.
function Hung.books(self, x, z, thing)
    local x0, x1, at = x - thing.width / 2 + 0.05, x + thing.width / 2 - 0.05, z + OUT + 0.12
    local light = self:light(x, 1.1, z + 0.5)
    plate(self, "wood", 3, light, x0, 0, x1, 2.1, at); lie(self, "wood", 1, light, x0, x1, z, at, 2.1)
    for level = 0, 3 do
        local y, book = 0.1 + level * 0.5, x0 + 0.08
        while book < x1 - 0.12 do
            local seed = math.floor(book * 50)
            local wide, tall = 0.055 + 0.05 * chance(seed, level, 311), 0.28 + 0.12 * chance(seed, level, 312)
            local role = ({ "cloth", "leaf", "gold", "glass", "wood" })[1 + math.floor(chance(seed, level, 313) * 4.99)]
            if chance(seed, level, 314) > 0.1 then
                plate(self, role, 2, light, book, y, book + wide, y + tall, at + LAYER); plate(self, role, 1, light, book, y + tall - 0.09, book + wide, y + tall - 0.06, at + LAYER * 2)
            end
            book = book + wide + 0.012
        end
        plate(self, "wood", 1, light, x0 + 0.02, y - 0.06, x1 - 0.02, y - 0.005, at + LAYER * 2)
    end
    for _, side in ipairs({ x0, x1 - 0.07 }) do plate(self, "wood", 1, light, side, 0, side + 0.07, 2.1, at + LAYER * 3) end
end

function Hung.crack(self, x, z)
    local light, ax, ay = self:light(x, 1.2, z + 0.3), x, 1.95
    for part = 0, 5 do
        local bx, by = ax + (chance(x, part, 321) - 0.5) * 0.34, ay - 0.17 - 0.14 * chance(part, x, 322)
        bar(self, "wall", 3, scaled(light, 0.5), ax, ay, z + OUT * 0.6, bx, by, z + OUT * 0.6, 0.075 - part * 0.008); bar(self, "wall", 1, light, ax + 0.03, ay, z + OUT * 0.62, bx + 0.03, by, z + OUT * 0.62, 0.015)
        if part % 2 == 1 then bar(self, "wall", 3, light, bx, by, z + OUT * 0.6, bx + (part == 1 and 0.24 or -0.22), by - 0.13, z + OUT * 0.6, 0.03) end
        ax, ay = bx, by
    end
end

function Hung.moss(self, x, z, thing)
    for tuft = 0, thing.width * 9 do
        local at, y = x - thing.width / 2 + thing.width * chance(tuft, x, 331), 0.1 + 1.0 * chance(x, tuft, 332) ^ 2
        local light = self:light(at, y, z + 0.3)
        round(self, "leaf", 3, light, at, y, z + 0.09, 0.15, 7, 0.1); round(self, "leaf", 2, light, at - 0.01, y + 0.02, z + 0.1, 0.12, 7, 0.075); round(self, "leaf", 1, light, at - 0.03, y + 0.04, z + 0.11, 0.05, 5, 0.035)
    end
end

-- Water finding its way down the stones, and the wet at its foot.
function Hung.trickle(self, x, z)
    local light = self:light(x, 1, z + 0.4)
    for strand, at in ipairs({ { -0.11, 0.07 }, { 0.02, 0.12 }, { 0.14, 0.05 } }) do
        plate(self, "glass", 2, light, x + at[1] - at[2] / 2, 0, x + at[1] + at[2] / 2, 1.9 - strand * 0.12, z + OUT); plate(self, "glass", 0, light, x + at[1] - at[2] / 5, 0.05, x + at[1], 1.8 - strand * 0.12, z + OUT + LAYER)
    end
    if self:kind(math.floor(x) - self.x0, 1) == "floor" then Laid.puddle(self, math.floor(x), z) end
end

function Hung.gems(self, x, z)
    for gem = 0, 4 do
        local at, y = x - 0.38 + gem * 0.19, 0.5 + 1.1 * chance(x, gem, 341)
        local light = { 1, 1, 1 }
        round(self, "glass", 3, light, at, y, z + 0.14, 0.1, 4, 0.14); round(self, "glass", 1, light, at, y, z + 0.15, 0.07, 4, 0.11); round(self, "glass", 0, light, at - 0.015, y + 0.03, z + 0.16, 0.03, 4, 0.05)
    end
end
function Hung.ore(self, x, z)
    for vein = 0, 6 do
        local at, y = x - 0.42 + vein * 0.14, 0.7 + 0.12 * vein + 0.2 * chance(x, vein, 351)
        local light = self:light(at, y, z + 0.4)
        round(self, "gold", 3, light, at, y, z + 0.13, 0.085, 6, 0.065); round(self, "gold", 1, light, at - 0.01, y + 0.01, z + 0.14, 0.055, 5, 0.04)
    end
end

function Hung.web(self, x, z)
    local light, cx, cy = self:light(x, 1.9, z + 0.3), x - 0.45, 2.25
    for thread = 0, 4 do
        local angle = -thread * math.pi / 8
        bar(self, "bone", 1, light, cx, cy, z + OUT, cx + math.cos(angle) * 0.85, cy + math.sin(angle) * 0.85, z + OUT, 0.016)
        if thread < 4 then for ring = 1, 3 do bar(self, "bone", 1, light, cx + math.cos(angle) * ring * 0.24, cy + math.sin(angle) * ring * 0.24, z + OUT, cx + math.cos(angle - math.pi / 8) * ring * 0.24, cy + math.sin(angle - math.pi / 8) * ring * 0.24, z + OUT, 0.014) end end
    end
end

function Hung.icicles(self, x, z, thing)
    for index = 0, thing.width * 5 - 1 do
        local at, long, light = x - thing.width / 2 + 0.1 + index / 5, 0.3 + 0.7 * chance(x + index, 3, 361), self:light(x, 1.8, z + 0.3)
        polygon(self, "glass", 1, light, { { at - 0.08, 2.2, z + 0.17 }, { at, 2.2 - long, z + 0.17 }, { at + 0.08, 2.2, z + 0.17 } }); polygon(self, "glass", 0, light, { { at - 0.08, 2.2, z + 0.18 }, { at, 2.2 - long, z + 0.18 }, { at - 0.01, 2.2, z + 0.18 } })
    end
end

-- Pipes of brass and iron, with a wheel to turn.
function Hung.pipe(self, x, z, thing)
    local x0, x1, light = x - thing.width / 2, x + thing.width / 2, self:light(x, 1.3, z + 0.4)
    for index, y in ipairs({ 1.7, 0.95 }) do
        local role = index == 1 and "gold" or "iron"
        plate(self, role, 3, light, x0, y - 0.1, x1, y + 0.1, z + OUT); plate(self, role, 2, light, x0, y - 0.07, x1, y + 0.08, z + OUT + LAYER); plate(self, role, 0, light, x0, y + 0.02, x1, y + 0.055, z + OUT + LAYER * 2)
        for joint = 0, thing.width do plate(self, role, 3, light, x0 + joint - 0.07, y - 0.13, x0 + joint + 0.07, y + 0.13, z + OUT + LAYER * 3); plate(self, role, 1, light, x0 + joint - 0.045, y - 0.11, x0 + joint + 0.045, y + 0.11, z + OUT + LAYER * 4) end
    end
    round(self, "cloth", 3, light, x, 1.33, z + OUT + 0.06, 0.18, 12); round(self, "cloth", 1, light, x, 1.33, z + OUT + 0.07, 0.15, 12); round(self, "wall", 3, light, x, 1.33, z + OUT + 0.08, 0.1, 12)
    bar(self, "cloth", 1, light, x - 0.14, 1.33, z + OUT + 0.09, x + 0.14, 1.33, z + OUT + 0.09, 0.04); bar(self, "cloth", 1, light, x, 1.19, z + OUT + 0.09, x, 1.47, z + OUT + 0.09, 0.04)
end

-- On the floor ---------------------------------------------------------------------------------------------

function Laid.puddle(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    for ring, look in ipairs({ { "earth", 2, 1.14 }, { "glass", 2, 1 }, { "glass", 1, 0.66 } }) do
        local points = {}
        for step = 0, 12 do
            local angle, out = -step * 2 * math.pi / 13, look[3] * (0.76 + 0.34 * chance(math.floor(x * 2) + step, math.floor(z), 375))
            points[#points + 1] = { x + 0.5 - (ring - 1) * 0.015 + math.cos(angle) * 0.4 * out, LAYER * (2 + ring), z + 0.5 - (ring - 1) * 0.015 + math.sin(angle) * 0.27 * out }
        end
        polygon(self, look[1], look[2], light, points)
    end
    bar(self, "glass", 0, light, x + 0.3, LAYER * 6, z + 0.46, x + 0.5, LAYER * 6, z + 0.42, 0.03, true)
end
function Laid.stain(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    local dark = self.kit.look.floor == "paving" and 3 or 2
    for blot = 0, 4 do disc(self, "earth", dark, light, x + 0.3 + 0.45 * chance(x, blot, 371), LAYER * (3 + blot % 2), z + 0.3 + 0.4 * chance(z, blot, 372), 0.09 + 0.14 * chance(blot, x + z, 373), 8, 0.07 + 0.08 * chance(blot, z, 374)) end
end
function Laid.crack(self, x, z)
    local light, ax, az = self:light(x + 0.5, 0, z + 0.5), x + 0.05, z + 0.2 + 0.4 * chance(x, z, 381)
    for part = 1, 4 do
        local bx, bz = x + 0.05 + part * 0.225, az + (chance(x + part, z, 382) - 0.5) * 0.34
        bar(self, "earth", 3, light, ax, LAYER * 3, az, bx, LAYER * 3, bz, 0.055 - part * 0.008, true); ax, az = bx, bz
    end
end
function Laid.moss(self, x, z)
    for tuft = 0, 7 do
        local cx, cz = x + 0.1 + 0.8 * chance(x + tuft, z, 391), z + 0.12 + 0.76 * chance(x, z + tuft, 392)
        local light = self:light(cx, 0, cz)
        disc(self, "leaf", 2, light, cx, LAYER * 3, cz, 0.12, 7, 0.09); disc(self, "leaf", 1, light, cx - 0.02, LAYER * 4, cz - 0.02, 0.06, 6, 0.045)
    end
end
function Laid.tuft(self, x, z)
    local light = self:light(x + 0.5, 0.1, z + 0.6)
    for blade = 0, 8 do
        local cx, cz, lean = x + 0.2 + 0.6 * chance(x + blade, z, 401), z + 0.35 + 0.45 * chance(x, z + blade, 402), (chance(blade, x, 403) - 0.5) * 0.22
        polygon(self, "leaf", 1 + blade % 2, light, { { cx - 0.035, 0, cz }, { cx + 0.035, 0, cz }, { cx + lean, 0.2 + 0.14 * chance(blade, z, 404), cz, 0.5 } })
    end
end
function Laid.scatter(self, x, z)
    for stone = 0, 4 do Paint.boulder(self, "wall", x + 0.15 + 0.7 * chance(x + stone, z, 411), 0, z + 0.2 + 0.65 * chance(x, z + stone, 412), 0.05 + 0.05 * chance(stone, x, 413), 0.05, stone + z) end
end
function Laid.mushrooms(self, x, z)
    for index, at in ipairs({ { 0.34, 0.46, 1 }, { 0.62, 0.62, 0.75 }, { 0.44, 0.78, 0.5 } }) do
        local size = at[3]
        Paint.turned(self, "bone", x + at[1], 0, z + at[2], { { 0.05 * size, 0, 1 }, { 0.045 * size, 0.18 * size } }, 8)
        Paint.turned(self, "cloth", x + at[1], 0.15 * size, z + at[2], { { 0.17 * size, 0, 2 }, { 0.15 * size, 0.07 * size, 1 }, { 0.07 * size, 0.14 * size, 1 } }, 10)
        disc(self, "bone", 0, self:light(x + 0.5, 0.2, z + 0.6), x + at[1] - 0.03 * index * size, 0.15 * size + 0.13 * size + LAYER, z + at[2] + 0.02, 0.03, 6)
    end
end

for kind, hang in pairs(KitCaveDressing.hung) do Hung[kind] = hang end
for kind, lay in pairs(KitCaveDressing.laid) do Laid[kind] = lay end
for kind, draw in pairs(KitHangings.hung) do Hung[kind] = draw end
for kind, draw in pairs(KitInlays.laid) do Laid[kind] = draw end

function Dressing.draw(self, thing)
    local broad = KitInlays.broad[thing.kind]
    if broad then
        local x, z = self.x0 + thing.x, self.z0 + thing.z
        broad(self, x, x + thing.width, z, z + thing.depth)
        return
    end
    if thing.z == 0 then
        assert(Hung[thing.kind], "nothing hangs a " .. thing.kind)(self, self.x0 + thing.x + thing.width / 2, self.z0 + 1, thing)
    else
        for step = 0, thing.width - 1 do assert(Laid[thing.kind], "nothing lays a " .. thing.kind)(self, self.x0 + thing.x + step, self.z0 + thing.z, thing, thing.x + step) end
    end
end

return Dressing
