-- More that hangs on the far wall of a dungeon room, for castles, houses, shrines and ships: love/render/kit_dressing.lua
-- draws these beside its own. Each is a thing of about its real size, set out from the wall by no more than a hand.
local Paint = require("love.render.kit_paint")

local LAYER, chance, scaled, plate, lie, polygon = Paint.LAYER, Paint.chance, Paint.scaled, Paint.plate, Paint.lie, Paint.polygon
local round, bar = Paint.round, Paint.bar
local OUT = 0.13
local BRIGHT = { 1, 1, 1 }

-- One looks down on the wall, which shortens it: a round thing is drawn taller by this to be seen round.
local TALL = 1.35
local function wheel(self, role, shade, light, x, y, z, size, sides) round(self, role, shade, light, x, y, z, size, sides, size * TALL) end

local Hung = {}

-- An upright shape with a pointed or a round head.
local function arched(self, role, shade, light, x, low, high, half, at, pointed)
    local spring = high - half * (pointed and 1.3 or 1)
    local points = { { x - half, low, at }, { x + half, low, at } }
    for step = 0, 6 do
        local angle = step * math.pi / 6
        local up = pointed and math.sin(angle) ^ 1.6 or math.sin(angle)
        points[#points + 1] = { x + math.cos(angle) * half, spring + up * (high - spring), at }
    end
    polygon(self, role, shade, light, points)
end

-- Flat pieces one over the other: { role, shade, inset }, from the wall outward.
local function stacked(self, light, x0, y0, x1, y1, at, pieces)
    for index, piece in ipairs(pieces) do
        local inset = piece[3]
        plate(self, piece[1], piece[2], light, x0 + inset, y0 + inset, x1 - inset, y1 - inset, at + index * LAYER)
    end
end

-- A tall window of coloured glass: a figure of the great tree under a star, the day behind it.
function Hung.stained(self, x, z)
    local light, at = self:light(x, 1.4, z + 0.4), z + OUT
    arched(self, "trim", 3, light, x, 0.62, 2.28, 0.4, at, true); arched(self, "trim", 1, light, x, 0.65, 2.25, 0.37, at + LAYER, true)
    arched(self, "trim", 3, light, x, 0.71, 2.17, 0.3, at + LAYER * 2, true); arched(self, "glass", 2, BRIGHT, x, 0.73, 2.14, 0.28, at + LAYER * 3, true)
    arched(self, "glass", 1, BRIGHT, x, 1.05, 2.08, 0.22, at + LAYER * 4, true)
    polygon(self, "leaf", 2, BRIGHT, { { x - 0.28, 0.73, at + LAYER * 5 }, { x + 0.28, 0.73, at + LAYER * 5 }, { x + 0.28, 0.9, at + LAYER * 5 }, { x, 1.02, at + LAYER * 5 }, { x - 0.28, 0.92, at + LAYER * 5 } })
    plate(self, "wood", 2, BRIGHT, x - 0.035, 0.9, x + 0.035, 1.3, at + LAYER * 6)
    for _, leaf in ipairs({ { 0, 1.52, 0.17, 1 }, { -0.12, 1.38, 0.1, 2 }, { 0.12, 1.38, 0.1, 2 }, { -0.04, 1.57, 0.07, 0 } }) do round(self, "leaf", leaf[4], BRIGHT, x + leaf[1], leaf[2], at + LAYER * (7 + leaf[4] % 2), leaf[3], 9) end
    round(self, "gold", 1, BRIGHT, x, 1.88, at + LAYER * 7, 0.08, 4); round(self, "gold", 0, BRIGHT, x, 1.88, at + LAYER * 8, 0.04, 4)
    for _, y in ipairs({ 1.02, 1.36, 1.72 }) do plate(self, "trim", 3, light, x - 0.29, y, x + 0.29, y + 0.018, at + LAYER * 9) end
    plate(self, "trim", 3, light, x - 0.16, 0.73, x - 0.145, 1.86, at + LAYER * 9); plate(self, "trim", 3, light, x + 0.145, 0.73, x + 0.16, 1.86, at + LAYER * 9)
    lie(self, "trim", 0, light, x - 0.44, x + 0.44, at, at + 0.12, 0.62); plate(self, "trim", 2, light, x - 0.44, 0.52, x + 0.44, 0.62, at + 0.12)
end

-- An arrow slit: the wall's thickness splayed in to a strip of daylight.
function Hung.slit(self, x, z)
    local light, at = self:light(x, 1.4, z + 0.4), z + OUT
    arched(self, "trim", 3, light, x, 0.78, 2.12, 0.27, at); arched(self, "trim", 1, light, x, 0.81, 2.09, 0.24, at + LAYER)
    arched(self, "wall", 3, scaled(light, 0.75), x, 0.88, 2.02, 0.17, at + LAYER * 2); plate(self, "glass", 1, BRIGHT, x - 0.045, 0.98, x + 0.045, 1.88, at + LAYER * 3)
    plate(self, "glass", 0, BRIGHT, x - 0.02, 1.0, x + 0.03, 1.86, at + LAYER * 4); plate(self, "glass", 1, BRIGHT, x - 0.12, 1.42, x + 0.12, 1.5, at + LAYER * 3)
    lie(self, "trim", 0, light, x - 0.28, x + 0.28, at, at + 0.1, 0.78)
end

-- A barred opening high in a cell's wall, night or the light of a yard behind it.
function Hung.bars(self, x, z)
    local light, at = self:light(x, 1.6, z + 0.4), z + OUT
    stacked(self, light, x - 0.42, 1.2, x + 0.42, 2.02, at, { { "trim", 3, 0 }, { "trim", 1, 0.02 }, { "trim", 3, 0.09 } })
    plate(self, "glass", 2, BRIGHT, x - 0.31, 1.31, x + 0.31, 1.91, at + LAYER * 4); plate(self, "glass", 1, BRIGHT, x - 0.31, 1.31, x + 0.31, 1.52, at + LAYER * 5)
    for pole = -2, 2 do plate(self, "iron", 3, light, x + pole * 0.13 - 0.03, 1.29, x + pole * 0.13 + 0.03, 1.93, at + LAYER * 6); plate(self, "iron", 0, light, x + pole * 0.13 - 0.018, 1.29, x + pole * 0.13 - 0.002, 1.93, at + LAYER * 7) end
    plate(self, "iron", 2, light, x - 0.31, 1.58, x + 0.31, 1.64, at + LAYER * 8)
end

-- A round window of a ship, in a ring of brass.
function Hung.porthole(self, x, z)
    local light, at = self:light(x, 1.5, z + 0.4), z + OUT
    for ring, look in ipairs({ { "gold", 3, 0.4 }, { "gold", 1, 0.37 }, { "gold", 2, 0.3 }, { "iron", 3, 0.27 } }) do wheel(self, look[1], look[2], light, x, 1.55, at + ring * LAYER, look[3], 18) end
    wheel(self, "glass", 1, BRIGHT, x, 1.55, at + LAYER * 5, 0.25, 18)
    for _, cloud in ipairs({ { -0.08, 1.46, 0.09 }, { 0.03, 1.49, 0.1 }, { 0.12, 1.45, 0.07 } }) do round(self, "glass", 0, BRIGHT, x + cloud[1], cloud[2], at + LAYER * 6, cloud[3], 9, cloud[3] * 0.6) end
    for bolt = 0, 7 do local angle = (bolt + 0.5) * math.pi / 4; wheel(self, "gold", 0, light, x + math.cos(angle) * 0.335, 1.55 + math.sin(angle) * TALL * 0.335, at + LAYER * 6, 0.022, 5) end
end

-- Dials of brass on a board, with the pipes that feed them.
function Hung.gauge(self, x, z)
    local light, at = self:light(x, 1.4, z + 0.4), z + OUT
    for _, side in ipairs({ -0.2, 0.2 }) do plate(self, "iron", 3, light, x + side - 0.05, 0.1, x + side + 0.05, 1.1, at); plate(self, "iron", 1, light, x + side - 0.03, 0.1, x + side, 1.1, at + LAYER) end
    stacked(self, light, x - 0.42, 1.0, x + 0.42, 2.05, at + 0.03, { { "wood", 3, 0 }, { "wood", 1, 0.025 }, { "wood", 2, 0.06 } })
    for index, dial in ipairs({ { 0, 1.72, 0.22, 2.2 }, { -0.2, 1.25, 0.14, 0.7 }, { 0.2, 1.25, 0.14, 1.6 } }) do
        local cx, cy, size = x + dial[1], dial[2], dial[3]
        for ring, look in ipairs({ { "gold", 3, 1 }, { "gold", 1, 0.9 }, { "bone", 0, 0.7 } }) do round(self, look[1], look[2], light, cx, cy, at + 0.07 + ring * LAYER, size * look[3], 14) end
        for tick = 0, 4 do local angle = tick * math.pi / 4; round(self, "bone", 3, light, cx + math.cos(angle) * size * 0.55, cy + math.sin(angle) * size * 0.55, at + 0.07 + LAYER * 4, 0.014, 4) end
        bar(self, index == 1 and "fire" or "bone", index == 1 and 2 or 3, light, cx, cy, at + 0.07 + LAYER * 5, cx + math.cos(dial[4]) * size * 0.55, cy + math.sin(dial[4]) * size * 0.55, at + 0.07 + LAYER * 5, 0.028)
    end
end

-- A chart on parchment: a coast, a course across it, a rose.
function Hung.map(self, x, z, thing)
    local half, low, high, at = thing.width / 2 - 0.1, 1.05, 2.05, z + OUT
    local light = self:light(x, 1.5, z + 0.4)
    stacked(self, light, x - half, low, x + half, high, at, { { "bone", 3, 0 }, { "bone", 1, 0.02 }, { "bone", 0, 0.06 } })
    local lands = thing.width > 1 and { { -0.5, 0.62, 0.24 }, { -0.3, 0.5, 0.2 }, { 0.42, 0.34, 0.25 } } or { { -0.13, 0.62, 0.17 }, { -0.02, 0.36, 0.13 } }
    for index, land in ipairs(lands) do round(self, "leaf", 2, light, x + land[1] * thing.width / 2, low + land[2], at + LAYER * 4, land[3], 7 + index % 2, land[3] * 0.7); round(self, "leaf", 1, light, x + land[1] * thing.width / 2, low + land[2] + 0.01, at + LAYER * 5, land[3] * 0.8, 7 + index % 2, land[3] * 0.52) end
    for dash = 0, 5 do local t = dash / 6; round(self, "fire", 2, light, x + (t - 0.4) * half * 1.4, low + 0.22 + 0.55 * t, at + LAYER * 6, 0.022, 4) end
    round(self, "cloth", 2, light, x + half - 0.18, high - 0.2, at + LAYER * 6, 0.09, 4); round(self, "bone", 0, light, x + half - 0.18, high - 0.2, at + LAYER * 7, 0.03, 4)
    for _, end_y in ipairs({ low - 0.03, high - 0.03 }) do plate(self, "wood", 3, light, x - half - 0.05, end_y, x + half + 0.05, end_y + 0.07, at + LAYER * 7); plate(self, "wood", 1, light, x - half - 0.03, end_y + 0.035, x + half + 0.03, end_y + 0.055, at + LAYER * 8) end
end

-- A lamp of iron and glass hung from a bracket.
function Hung.lantern(self, x, z)
    local light, at = self:light(x, 1.5, z + 0.4), z + OUT + 0.08
    plate(self, "iron", 3, light, x - 0.05, 1.5, x + 0.05, 2.12, z + OUT); bar(self, "iron", 3, light, x - 0.2, 2.05, at, x + 0.2, 2.05, at, 0.06); bar(self, "iron", 1, light, x - 0.2, 2.06, at + LAYER, x + 0.2, 2.06, at + LAYER, 0.02)
    plate(self, "iron", 3, light, x - 0.015, 1.86, x + 0.015, 2.05, at)
    polygon(self, "iron", 3, light, { { x - 0.2, 1.74, at }, { x + 0.2, 1.74, at }, { x + 0.06, 1.88, at }, { x - 0.06, 1.88, at } })
    plate(self, "iron", 3, light, x - 0.17, 1.3, x + 0.17, 1.74, at); plate(self, "fire", 2, BRIGHT, x - 0.135, 1.35, x + 0.135, 1.71, at + LAYER); plate(self, "fire", 1, BRIGHT, x - 0.1, 1.37, x + 0.1, 1.66, at + LAYER * 2)
    Paint.flame(self, x, 1.38, at + LAYER * 3, 0.36)
    plate(self, "iron", 3, light, x - 0.012, 1.3, x + 0.012, 1.74, at + 0.07); plate(self, "iron", 1, light, x - 0.2, 1.25, x + 0.2, 1.31, at + 0.07)
end

-- A fireplace two cells wide: a stone mantel, a dark hearth, logs burning on the dogs.
function Hung.hearth(self, x, z)
    local light, at = self:light(x, 1, z + 0.6), z + 0.2
    plate(self, "trim", 3, light, x - 0.62, 1.2, x + 0.62, 2.42, at - 0.05); plate(self, "trim", 2, light, x - 0.58, 1.3, x + 0.58, 2.42, at - 0.05 + LAYER)
    for course = 0, 2 do for block = 0, 2 do
        local a = x - 0.56 + block * 0.38 - (course % 2) * 0.1
        plate(self, "trim", 1, scaled(light, 0.75 + 0.2 * chance(block, course, 501)), math.max(x - 0.56, a), 1.44 + course * 0.31, math.min(x + 0.56, a + 0.35), 1.71 + course * 0.31, at - 0.05 + LAYER * 2)
    end end
    plate(self, "trim", 3, light, x - 0.86, 0, x + 0.86, 1.3, at)
    for _, side in ipairs({ -1, 1 }) do
        local a, b = x + side * 0.7 - 0.13, x + side * 0.7 + 0.13
        plate(self, "trim", 2, light, a, 0.02, b, 1.12, at + LAYER); plate(self, "trim", 1, light, a, 0.02, a + 0.06, 1.12, at + LAYER * 2); plate(self, "trim", 1, light, a - 0.03, 0, b + 0.03, 0.14, at + LAYER * 3)
    end
    plate(self, "wall", 3, { 0.25, 0.18, 0.16 }, x - 0.54, 0, x + 0.54, 1.0, at + LAYER * 2); plate(self, "fire", 3, BRIGHT, x - 0.42, 0, x + 0.42, 0.55, at + LAYER * 3)
    for _, log in ipairs({ { -0.36, 0.1, 0.3, 0.16 }, { -0.28, 0.2, 0.36, 0.1 } }) do bar(self, "wood", 3, light, x + log[1], log[2], at + 0.06, x + log[3], log[4], at + 0.06, 0.13); bar(self, "wood", 1, light, x + log[1], log[2] + 0.02, at + 0.07, x + log[3], log[4] + 0.02, at + 0.07, 0.035) end
    -- One wide fire of many tongues along the logs.
    for _, tongue in ipairs({ { -0.27, 0.5, 0.13 }, { 0.26, 0.55, 0.14 }, { -0.12, 0.78, 0.17 }, { 0.1, 0.9, 0.19 }, { 0, 0.5, 0.2 } }) do
        if not Paint.burns(self, x + tongue[1], 0.2, at + 0.08 + tongue[3] / 8, tongue[2], tongue[3]) then
            Paint.flame(self, x - 0.14, 0.16, at + 0.08, 0.7); Paint.flame(self, x + 0.13, 0.16, at + 0.1, 0.85)
            break
        end
    end
    plate(self, "trim", 3, light, x - 0.96, 1.12, x + 0.96, 1.32, at + 0.12); plate(self, "trim", 1, light, x - 0.93, 1.16, x + 0.93, 1.3, at + 0.12 + LAYER); lie(self, "trim", 0, light, x - 0.96, x + 0.96, at - 0.05, at + 0.12, 1.32)
    for _, side in ipairs({ -0.72, 0.72 }) do plate(self, "gold", 2, light, x + side - 0.06, 1.32, x + side + 0.06, 1.38, at + 0.1); plate(self, "bone", 0, light, x + side - 0.03, 1.38, x + side + 0.03, 1.6, at + 0.1) end
    lie(self, "trim", 3, light, x - 0.8, x + 0.8, z, z + 0.5, LAYER * 3); lie(self, "trim", 2, scaled(light, 1.1), x - 0.77, x + 0.77, z, z + 0.47, LAYER * 4)
end

-- A press of dark wood with two panelled doors.
function Hung.cupboard(self, x, z, thing)
    local half, at = thing.width / 2 - 0.06, z + OUT + 0.14
    local light = self:light(x, 1, z + 0.6)
    stacked(self, light, x - half, 0, x + half, 1.95, at, { { "wood", 3, 0 }, { "wood", 1, 0.03 }, { "wood", 3, 0.09 } }); lie(self, "wood", 1, light, x - half, x + half, z, at, 1.95)
    local doors = thing.width * 2
    local wide = (half * 2 - 0.2) / doors
    for door = 0, doors - 1 do
        local a = x - half + 0.1 + door * wide
        for _, part in ipairs({ { 0.12, 0.85 }, { 0.93, 1.83 } }) do stacked(self, light, a + 0.012, part[1], a + wide - 0.012, part[2], at + LAYER * 3, { { "wood", 2, 0 }, { "wood", 3, 0.05 }, { "wood", 1, 0.075 }, { "wood", 2, 0.09 } }) end
        round(self, "gold", 0, light, a + (door % 2 == 0 and wide - 0.045 or 0.045), 0.95, at + LAYER * 9, 0.028, 6)
    end
    plate(self, "wood", 3, light, x - half - 0.05, 1.95, x + half + 0.05, 2.07, at + 0.04); plate(self, "wood", 1, light, x - half - 0.03, 1.99, x + half + 0.03, 2.05, at + 0.04 + LAYER)
end

-- Heavy curtains drawn shut over whatever is behind them.
function Hung.curtain(self, x, z, thing)
    local x0, x1, at = x - thing.width / 2 + 0.06, x + thing.width / 2 - 0.06, z + OUT
    local folds = thing.width * 6
    local wide = (x1 - x0) / folds
    for fold = 0, folds - 1 do
        local a, foot = x0 + fold * wide, 0.12 + 0.05 * math.abs(fold - folds / 2) / folds
        local light = scaled(self:light(a, 1.2, z + 0.4), 0.84 + 0.22 * chance(fold, x, 511))
        plate(self, "cloth", 3, light, a, foot, a + wide, 2.18, at); polygon(self, "cloth", 2, light, { { a, foot + 0.02, at + LAYER }, { a + wide * 0.72, foot + 0.02, at + LAYER }, { a + wide * 0.6, 2.18, at + LAYER }, { a + wide * 0.1, 2.18, at + LAYER } })
        plate(self, "cloth", 1, light, a + wide * 0.15, foot + 0.1, a + wide * 0.32, 2.1, at + LAYER * 2); plate(self, "gold", 1, light, a, foot + 0.05, a + wide * 0.8, foot + 0.09, at + LAYER * 3)
    end
    local light = self:light(x, 2.1, z + 0.4)
    plate(self, "wood", 3, light, x0 - 0.1, 2.16, x1 + 0.1, 2.27, at + 0.05); plate(self, "gold", 1, light, x0 - 0.08, 2.19, x1 + 0.08, 2.24, at + 0.05 + LAYER)
    for swag = 0, thing.width * 2 - 1 do local cx = x0 + (swag + 0.5) * (x1 - x0) / (thing.width * 2); polygon(self, "cloth", 1, light, { { cx - 0.23, 2.17, at + 0.06 }, { cx - 0.1, 1.98, at + 0.06 }, { cx + 0.1, 1.98, at + 0.06 }, { cx + 0.23, 2.17, at + 0.06 } }); round(self, "gold", 0, light, cx, 1.98, at + 0.07, 0.04, 6) end
end

-- An antlered head on a shield of wood.
function Hung.trophy(self, x, z)
    local light, at = self:light(x, 1.5, z + 0.4), z + OUT
    for ring, look in ipairs({ { 3, 0 }, { 1, 0.03 }, { 2, 0.06 } }) do local i = look[2]; polygon(self, "wood", look[1], light, { { x, 1.0 + i * 1.5, at + ring * LAYER }, { x + 0.26 - i, 1.24, at + ring * LAYER }, { x + 0.28 - i, 1.78 - i, at + ring * LAYER }, { x - 0.28 + i, 1.78 - i, at + ring * LAYER }, { x - 0.26 + i, 1.24, at + ring * LAYER } }) end
    for _, side in ipairs({ -1, 1 }) do
        for _, tine in ipairs({ { 0.06, 1.66, 0.22, 1.9, 0.06 }, { 0.22, 1.9, 0.4, 2.18, 0.05 }, { 0.2, 1.87, 0.42, 1.9, 0.04 }, { 0.27, 1.98, 0.22, 2.2, 0.04 } }) do
            bar(self, "bone", 3, light, x + side * tine[1], tine[2], at + 0.08, x + side * tine[3], tine[4], at + 0.08, tine[5] + 0.03); bar(self, "bone", 1, light, x + side * tine[1], tine[2], at + 0.09, x + side * tine[3], tine[4], at + 0.09, tine[5])
        end
        polygon(self, "earth", 2, light, side < 0 and { { x - 0.12, 1.56, at + 0.1 }, { x - 0.1, 1.64, at + 0.1 }, { x - 0.29, 1.66, at + 0.1 } } or { { x + 0.12, 1.56, at + 0.1 }, { x + 0.29, 1.66, at + 0.1 }, { x + 0.1, 1.64, at + 0.1 } })
    end
    local function head(role, shade, inset, layer) polygon(self, role, shade, light, { { x - 0.07 + inset, 1.18 + inset, layer }, { x + 0.07 - inset, 1.18 + inset, layer }, { x + 0.15 - inset, 1.52, layer }, { x + 0.1 - inset, 1.68 - inset, layer }, { x - 0.1 + inset, 1.68 - inset, layer }, { x - 0.15 + inset, 1.52, layer } }) end
    head("wood", 3, 0, at + 0.11); head("wood", 1, 0.025, at + 0.12)
    for _, side in ipairs({ -0.075, 0.075 }) do round(self, "wood", 3, light, x + side, 1.52, at + 0.13, 0.025, 6) end
    plate(self, "wood", 3, light, x - 0.045, 1.21, x + 0.045, 1.27, at + 0.13)
end

-- A lidded coffin stood against the wall.
function Hung.coffin(self, x, z)
    local light, at = self:light(x, 1.1, z + 0.5), z + OUT + 0.08
    for ring, look in ipairs({ { "wood", 3, 0 }, { "wood", 1, 0.03 }, { "wood", 2, 0.06 } }) do
        local i, layer = look[3], at + ring * LAYER
        polygon(self, look[1], look[2], light, { { x - 0.2 + i, 0.02 + i, layer }, { x + 0.2 - i, 0.02 + i, layer }, { x + 0.38 - i, 1.45, layer }, { x + 0.2 - i, 1.98 - i, layer }, { x - 0.2 + i, 1.98 - i, layer }, { x - 0.38 + i, 1.45, layer } })
    end
    plate(self, "gold", 2, light, x - 0.04, 0.6, x + 0.04, 1.75, at + LAYER * 4); plate(self, "gold", 2, light, x - 0.17, 1.36, x + 0.17, 1.44, at + LAYER * 4); plate(self, "gold", 0, light, x - 0.02, 0.62, x, 1.73, at + LAYER * 5)
    for _, y in ipairs({ 0.3, 1.0 }) do for _, side in ipairs({ -1, 1 }) do round(self, "gold", 1, light, x + side * (0.2 + y * 0.09), y, at + LAYER * 5, 0.03, 6) end end
end

-- Halberds and spears standing in a rack.
function Hung.rack(self, x, z, thing)
    local x0, x1, at = x - thing.width / 2 + 0.08, x + thing.width / 2 - 0.08, z + OUT
    local count = thing.width * 4
    for index = 0, count - 1 do
        local cx = x0 + (index + 0.5) * (x1 - x0) / count
        local light, top = self:light(cx, 1.2, z + 0.4), 1.72 + 0.1 * (index % 2)
        plate(self, "wood", 3, light, cx - 0.03, 0.12, cx + 0.03, top, at + 0.08); plate(self, "wood", 1, light, cx - 0.018, 0.12, cx, top, at + 0.09)
        if index % 3 == 1 then polygon(self, "iron", 3, light, { { cx, top - 0.14, at + 0.1 }, { cx + 0.16, top - 0.22, at + 0.1 }, { cx + 0.16, top + 0.14, at + 0.1 }, { cx, top + 0.06, at + 0.1 } }); polygon(self, "iron", 0, light, { { cx + 0.02, top - 0.1, at + 0.11 }, { cx + 0.13, top - 0.16, at + 0.11 }, { cx + 0.13, top + 0.08, at + 0.11 }, { cx + 0.02, top + 0.03, at + 0.11 } }) end
        polygon(self, "iron", 3, light, { { cx, top - 0.05, at + 0.11 }, { cx + 0.075, top + 0.09, at + 0.11 }, { cx, top + 0.36, at + 0.11 }, { cx - 0.075, top + 0.09, at + 0.11 } }); polygon(self, "iron", 0, light, { { cx, top + 0.01, at + 0.12 }, { cx + 0.02, top + 0.1, at + 0.12 }, { cx, top + 0.3, at + 0.12 }, { cx - 0.045, top + 0.1, at + 0.12 } })
    end
    local light = self:light(x, 1, z + 0.5)
    for _, y in ipairs({ 0.4, 1.3 }) do plate(self, "wood", 3, light, x0 - 0.04, y, x1 + 0.04, y + 0.13, at + 0.14); plate(self, "wood", 1, light, x0 - 0.02, y + 0.03, x1 + 0.02, y + 0.1, at + 0.14 + LAYER) end
    plate(self, "wood", 3, light, x0 - 0.04, 0, x1 + 0.04, 0.16, at + 0.16); plate(self, "wood", 2, light, x0 - 0.02, 0.02, x1 + 0.02, 0.13, at + 0.16 + LAYER)
end

-- Carved in the stone: the tree of Mana between two attendants, or on one cell the tree alone.
function Hung.relief(self, x, z, thing)
    local half, low, high, at = thing.width / 2 - 0.12, 0.6, 2.05, z + OUT - 0.05
    local light = self:light(x, 1.3, z + 0.4)
    stacked(self, light, x - half, low, x + half, high, at, { { "trim", 3, 0 }, { "trim", 1, 0.025 }, { "trim", 3, 0.08 }, { "trim", 2, 0.095 } })
    local front = at + LAYER * 5
    local function carved(cx, cy, size, tall) round(self, "trim", 3, light, cx + 0.02, cy - 0.02, front, size + 0.02, 10, tall and tall + 0.02); round(self, "trim", 1, light, cx, cy, front + LAYER, size, 10, tall); round(self, "trim", 0, light, cx - size * 0.25, cy + size * 0.3, front + LAYER * 2, size * 0.45, 8, tall and tall * 0.4) end
    polygon(self, "trim", 1, light, { { x - 0.15, low + 0.12, front }, { x + 0.15, low + 0.12, front }, { x + 0.05, low + 0.35, front }, { x + 0.05, low + 0.75, front }, { x - 0.05, low + 0.75, front }, { x - 0.05, low + 0.35, front } })
    carved(x - 0.17, low + 0.83, 0.12); carved(x + 0.17, low + 0.83, 0.12); carved(x, low + 1.0, 0.2)
    for fruit = -1, 1 do round(self, "gold", 1, light, x + fruit * 0.14, low + 0.86 + 0.13 * (1 - math.abs(fruit)), front + LAYER * 3, 0.03, 6) end
    if thing.width < 2 then return end
    for _, side in ipairs({ -1, 1 }) do
        local cx = x + side * (half - 0.3)
        polygon(self, "trim", 3, light, { { cx - 0.19, low + 0.12, front }, { cx + 0.19, low + 0.12, front }, { cx + 0.08, low + 0.82, front }, { cx - 0.08, low + 0.82, front } }); polygon(self, "trim", 1, light, { { cx - 0.15, low + 0.14, front + LAYER }, { cx + 0.15, low + 0.14, front + LAYER }, { cx + 0.06, low + 0.8, front + LAYER }, { cx - 0.06, low + 0.8, front + LAYER } })
        carved(cx, low + 0.92, 0.09, 0.115); bar(self, "trim", 0, light, cx, low + 0.68, front + LAYER * 2, cx - side * 0.25, low + 0.8, front + LAYER * 2, 0.06)
        for fold = -1, 1 do bar(self, "trim", 3, light, cx + fold * 0.07, low + 0.16, front + LAYER * 2, cx + fold * 0.03, low + 0.6, front + LAYER * 2, 0.014) end
    end
end

-- A beast's head of stone that pours water into a bowl.
function Hung.fountain(self, x, z)
    local light, at = self:light(x, 1.2, z + 0.5), z + OUT
    wheel(self, "trim", 3, light, x, 1.45, at, 0.36, 16); wheel(self, "trim", 2, light, x, 1.45, at + LAYER, 0.33, 16)
    for lock = 0, 9 do local angle = lock * math.pi / 5; wheel(self, "trim", 1, light, x + math.cos(angle) * 0.24, 1.45 + math.sin(angle) * TALL * 0.24, at + LAYER * 2, 0.085, 7) end
    wheel(self, "trim", 3, light, x, 1.43, at + LAYER * 3, 0.215, 12); wheel(self, "trim", 1, light, x, 1.44, at + LAYER * 4, 0.195, 12); wheel(self, "trim", 0, light, x, 1.4, at + LAYER * 5, 0.09, 8, 0.07)
    for _, side in ipairs({ -0.085, 0.085 }) do wheel(self, "trim", 3, light, x + side, 1.5, at + LAYER * 6, 0.03, 6) end
    wheel(self, "trim", 3, light, x, 1.32, at + LAYER * 6, 0.055, 8)
    plate(self, "glass", 2, light, x - 0.055, 0.5, x + 0.055, 1.31, at + 0.12); plate(self, "glass", 0, BRIGHT, x - 0.035, 0.5, x + 0.01, 1.3, at + 0.13)
    Paint.turned(self, "trim", x, 0, z + 0.2, { { 0.17, 0, 2 }, { 0.1, 0.1, 1 }, { 0.12, 0.3, 2 }, { 0.36, 0.48, 0 }, { 0.38, 0.55, 2 } }, 14)
    Paint.disc(self, "glass", 2, light, x, 0.56, z + 0.2, 0.32, 14); Paint.disc(self, "glass", 1, light, x - 0.03, 0.57, z + 0.2, 0.22, 10); Paint.disc(self, "glass", 0, BRIGHT, x, 0.58, z + 0.29, 0.08, 8)
end

-- The heavens on a disc of night: rings, planets and a gilded sun.
function Hung.starchart(self, x, z, thing)
    local size, y, at = thing.width > 1 and 0.66 or 0.42, 1.42, z + OUT
    local light = self:light(x, 1.4, z + 0.4)
    for ring, look in ipairs({ { "gold", 3, 1 }, { "gold", 1, 0.95 }, { "glass", 3, 0.86 }, { "gold", 2, 0.66 }, { "glass", 3, 0.63 }, { "gold", 2, 0.4 }, { "glass", 3, 0.37 } }) do wheel(self, look[1], look[2], light, x, y, at + ring * LAYER, size * look[3], 20) end
    for star = 0, 11 do local angle, out = star * 2.4, size * (0.45 + 0.36 * chance(star, 5, 521)); wheel(self, "bone", 0, BRIGHT, x + math.cos(angle) * out, y + math.sin(angle) * TALL * out, at + LAYER * 8, 0.018 + 0.012 * (star % 3 == 0 and 1 or 0), 4) end
    for _, planet in ipairs({ { 0.7, 0.65, "cloth", 1 }, { 2.9, 0.65, "glass", 1 }, { 4.4, 0.39, "bone", 0 } }) do wheel(self, planet[3], planet[4], BRIGHT, x + math.cos(planet[1]) * size * planet[2], y + math.sin(planet[1]) * TALL * size * planet[2], at + LAYER * 9, size * 0.1, 8) end
    for ray = 0, 7 do local angle = ray * math.pi / 4; bar(self, "gold", 1, BRIGHT, x, y, at + LAYER * 9, x + math.cos(angle) * size * 0.27, y + math.sin(angle) * TALL * size * 0.27, at + LAYER * 9, 0.035) end
    wheel(self, "gold", 0, BRIGHT, x, y, at + LAYER * 10, size * 0.16, 12)
end

-- A disc of the sun cut in the wall, as desert builders cut it.
function Hung.sun(self, x, z)
    local light, y, at = self:light(x, 1.4, z + 0.4), 1.45, z + OUT - 0.04
    wheel(self, "trim", 3, light, x, y, at, 0.42, 18); wheel(self, "trim", 1, light, x, y, at + LAYER, 0.39, 18); wheel(self, "trim", 3, light, x, y, at + LAYER * 2, 0.33, 18); wheel(self, "cloth", 2, light, x, y, at + LAYER * 3, 0.31, 18)
    for ray = 0, 11 do local angle, wide = ray * math.pi / 6, 0.07; polygon(self, "gold", ray % 2 == 0 and 1 or 2, light, { { x + math.cos(angle - wide * 2.6) * 0.17, y + math.sin(angle - wide * 2.6) * TALL * 0.17, at + LAYER * 4 }, { x + math.cos(angle) * 0.29, y + math.sin(angle) * TALL * 0.29, at + LAYER * 4 }, { x + math.cos(angle + wide * 2.6) * 0.17, y + math.sin(angle + wide * 2.6) * TALL * 0.17, at + LAYER * 4 } }) end
    wheel(self, "gold", 3, light, x, y, at + LAYER * 5, 0.17, 14); wheel(self, "gold", 1, light, x, y, at + LAYER * 6, 0.145, 14); wheel(self, "gold", 0, light, x - 0.03, y + 0.03, at + LAYER * 7, 0.07, 10)
end

-- Rows of cut and painted signs in a sunk band.
function Hung.glyphs(self, x, z, thing)
    local x0, x1, at = x - thing.width / 2 + 0.08, x + thing.width / 2 - 0.08, z + 0.085
    local light = self:light(x, 1.4, z + 0.4)
    stacked(self, light, x0, 1.28, x1, 2.16, at, { { "trim", 3, 0 }, { "trim", 1, 0.03 } })
    for row = 0, 1 do for place = 0, thing.width * 4 - 1 do
        local cx, y, sign = x0 + (place + 0.5) * (x1 - x0) / (thing.width * 4), 1.52 + row * 0.38, math.floor(chance(math.floor(x) * 4 + place, row, 531) * 6)
        local layer, role = at + LAYER * 3, chance(place, row + x, 532) > 0.6 and "cloth" or "wall"
        if sign == 0 then round(self, role, 3, light, cx, y, layer, 0.09, 10); round(self, "gold", 1, light, cx, y, layer + LAYER, 0.045, 8)
        elseif sign == 1 then for line = -1, 1 do bar(self, role, 3, light, cx - 0.08, y + line * 0.07, layer, cx + 0.08, y + line * 0.07 + 0.02, layer, 0.03) end
        elseif sign == 2 then polygon(self, role, 3, light, { { cx - 0.09, y - 0.1, layer }, { cx + 0.09, y - 0.1, layer }, { cx, y + 0.1, layer } })
        elseif sign == 3 then bar(self, role, 3, light, cx, y - 0.11, layer, cx, y + 0.05, layer, 0.035); round(self, role, 3, light, cx, y + 0.08, layer, 0.05, 8); bar(self, role, 3, light, cx - 0.08, y, layer, cx + 0.08, y, layer, 0.03)
        elseif sign == 4 then round(self, role, 3, light, cx - 0.01, y, layer, 0.09, 8, 0.05); bar(self, role, 3, light, cx + 0.05, y - 0.02, layer, cx + 0.1, y - 0.1, layer, 0.03); round(self, "trim", 1, light, cx - 0.01, y, layer + LAYER, 0.03, 6)
        else plate(self, role, 3, light, cx - 0.07, y - 0.1, cx - 0.03, y + 0.1, layer); plate(self, role, 3, light, cx + 0.03, y - 0.1, cx + 0.07, y + 0.1, layer) end
    end end
end

-- An archway two cells wide that somebody has bricked up.
function Hung.blocked(self, x, z)
    local light, at = self:light(x, 1, z + 0.5), z + 0.1
    arched(self, "trim", 3, light, x, 0, 2.02, 0.84, at); arched(self, "trim", 1, light, x, 0, 1.98, 0.8, at + LAYER); arched(self, "wall", 3, light, x, 0, 1.8, 0.62, at + LAYER * 2)
    for joint = 0, 6 do local angle = joint * math.pi / 6; bar(self, "trim", 3, light, x + math.cos(angle) * 0.62, 1.18 + math.sin(angle) * 0.62, at + LAYER * 3, x + math.cos(angle) * 0.82, 1.18 + math.sin(angle) * 0.82, at + LAYER * 3, 0.025) end
    for course = 0, 7 do
        local y = 0.02 + course * 0.21
        local half = y + 0.18 <= 1.18 and 0.59 or math.sqrt(math.max(0, 0.36 - (y + 0.18 - 1.18) ^ 2))
        for brick = 0, 3 do
            local a = x - 0.6 + brick * 0.36 - (course % 2) * 0.17
            local left, right = math.max(x - half, a), math.min(x + half, a + 0.33)
            if right - left > 0.05 and chance(brick, course, 541) > 0.06 then plate(self, "earth", 2, scaled(light, 0.8 + 0.3 * chance(brick, course, 542)), left, y, right, y + 0.18, at + LAYER * 3); plate(self, "earth", 1, light, left, y + 0.15, right, y + 0.18, at + LAYER * 4) end
        end
    end
end

-- Leaves and stems hanging from the wall's head.
function Hung.vines(self, x, z, thing)
    for stem = 0, thing.width * 4 - 1 do
        local ax, ay = x - thing.width / 2 + (stem + 0.5) / 4, 2.35
        local low = 0.5 + 1.2 * chance(stem, x, 551)
        local light, turn = self:light(ax, 1.6, z + 0.3), 0
        while ay > low do
            local bx, by = ax + 0.05 * math.sin(turn + stem), ay - 0.14
            bar(self, "leaf", 3, light, ax, ay, z + OUT, bx, by, z + OUT, 0.035)
            for _, side in ipairs({ -1, 1 }) do
                local size = 0.06 + 0.03 * chance(turn, stem, 552)
                round(self, "leaf", 3, light, bx + side * 0.06, by + 0.03 * side, z + OUT + LAYER, size + 0.015, 6); round(self, "leaf", (turn + stem + side) % 3 == 0 and 1 or 2, light, bx + side * 0.06 - 0.005, by + 0.03 * side + 0.008, z + OUT + LAYER * 2, size, 6)
            end
            ax, ay, turn = bx, by, turn + 1
        end
    end
end

-- How a lamp of these lights the room.
return { hung = Hung, glow = { lantern = { 0.28, 0.22, 0.10, height = 1.4, reach = 4.2, before = 0.9 }, hearth = { 0.36, 0.24, 0.08, height = 0.6, reach = 5.2, before = 0.9 },
    stained = { 0.16, 0.18, 0.24, height = 0.4, reach = 3.8, before = 1.4 }, slit = { 0.12, 0.14, 0.17, height = 0.3, reach = 2.6, before = 1.2 },
    bars = { 0.10, 0.13, 0.20, height = 0.3, reach = 3, before = 1.3 }, porthole = { 0.14, 0.17, 0.2, height = 0.4, reach = 3, before = 1.2 } } }
