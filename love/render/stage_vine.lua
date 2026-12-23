-- The vines the player climbs, and the ivy on rock and walls nobody climbs: two round stems that twine about each other, out of
-- the turf above, over the edge and down the rock, with folded leaves standing off them to both sides. In FFA's greens and ink.
-- Where the field asks for `ffa_vines`, FFA's own tile with a body stands instead (love/render/stage_ffa_vine.lua).
local Projection = require("love.render.projection")
local StageFfaVine = require("love.render.stage_ffa_vine")
local StageModels = require("love.render.stage_models")

local StageVine = {}

local PICTURES, PIXEL = StageModels.PICTURES, 1 / 16
local chance, painted, scaled = StageModels.chance, StageModels.painted, StageModels.scaled
-- How tall a pixel is to look square from the camera; all lengths here are pixels, those down the rock in these.
local TALL = PIXEL * Projection.UPRIGHT
-- How far the stems' middle stands out from the rock, whose stones reach nearly as far, and how far behind the edge they leave the turf.
local OUT, BEHIND = 3.4, 2.5
-- The two stems: how thick, how far they swing to the side and to the front, where in the turn they are, and how much of a
-- free vine's length they hang down.
local STEMS = {
    { thick = 1.5, swing = 2.1, front = 0.9, phase = 0, hangs = 1 },
    { thick = 1.05, swing = 2.5, front = 1.3, phase = math.pi, hangs = 0.8 },
}
-- A full turn of the twine, a stem's piece, the length over which a hanging tip thins.
local TURN, STEP, TIP = 26, 2, 9
-- Round a stem from its west side over its front to its east side: ink, light, green, dark, ink, by degrees.
local BANDS = { { 3, -20, 25 }, { 0, 25, 70 }, { 1, 70, 115 }, { 2, 115, 150 }, { 3, 150, 200 } }
-- One half of a leaf: how far along it, and how far from its midrib, in parts of its length.
local HALF = { { 0, 0 }, { 0.06, 0.24 }, { 0.3, 0.4 }, { 0.62, 0.31 }, { 1, 0 } }
-- A leaf to one side and then to the other, so far apart; its length; how much bigger its inked edge is.
local LEAVES, LENGTH, EDGE = 5.5, { 5.6, 7.6 }, 0.85

local function unit(x, y, z)
    local length = math.sqrt(x * x + y * y + z * z)
    return x / length, y / length, z / length
end

-- A leaf from a point, in pixels, to the side `way`: it reaches out, off the rock and droops, folded along its midrib.
local function leaf(builder, light, at, way, length, turn)
    -- Along it, across it (upwards), and the way it faces.
    local ax, ay, az = unit(way, -0.42 + turn * 0.5, 0.32)
    local nx, ny, nz = unit(-way * 0.3, 0.28, 1)
    local cx, cy, cz = unit(ny * az - nz * ay, nz * ax - nx * az, nx * ay - ny * ax)
    if cy < 0 then cx, cy, cz = -cx, -cy, -cz end
    local function half(number, side, size, from, off, lit)
        local points = {}
        for index, point in ipairs(HALF) do
            local along, across = from + point[1] * size, point[2] * size * side
            -- The halves rise from the midrib to both sides, and the tip bends down.
            local out = off + point[2] * size * 0.45
            points[index] = {
                (at[1] + ax * along + cx * across + nx * out) * PIXEL,
                at[2] + (ay * along + cy * across + ny * out - point[1] * point[1] * size * 0.16) * TALL,
                (at[3] + az * along + cz * across + nz * out) * PIXEL,
            }
        end
        if side * way > 0 then
            for index = 1, math.floor(#points / 2) do points[index], points[#points + 1 - index] = points[#points + 1 - index], points[index] end
        end
        painted(builder, PICTURES.vine, number, lit, points)
    end
    for _, side in ipairs({ 1, -1 }) do
        half(3, side, length + 2 * EDGE, -EDGE, -0.35, light)
        half(side > 0 and 0 or 1, side, length, 0, 0, side > 0 and light or scaled(light, 0.94))
        -- The shaded heart of each half.
        half(side > 0 and 1 or 2, side, length * 0.55, length * 0.12, 0.25, light)
    end
end

function StageVine.vine(builder, climb)
    if builder.ffa_vines then return StageFfaVine.vine(builder, climb) end
    local top, bottom = climb.top.level, climb.bottom.level
    local before = builder.stage:area_at(climb.x, climb.z + 1)
    local free = before and bottom - before.level > 0.1
    local function random(at, salt) return chance(climb.x * 7 + at, climb.z, salt) end
    local middle, edge = climb.x * 16 + 8, (climb.z + 1) * 16
    local down, start = (top - bottom) / TALL, random(0, 71) * 2 * math.pi
    -- Where a stem is `s` pixels past the edge: it comes out of the turf, bends over the edge and goes down.
    local function place(stem, s)
        local angle = start + stem.phase + s * 2 * math.pi / TURN
        local x = middle + math.sin(angle) * stem.swing + math.sin(s * 0.11 + start) * 0.9
        local front = OUT + math.cos(angle) * stem.front
        if s >= 0 then
            local bend = math.min(1, s / 3)
            return { x, top + (0.5 * (1 - bend) * (1 - bend) - s) * TALL, edge + front * (0.55 + 0.45 * bend) }
        end
        local back = -s / BEHIND
        return { x, top + (0.5 - 2.5 * back * back) * TALL, edge + front * 0.55 * (1 - back) - BEHIND * back }
    end
    local function lit(at) return builder:light(at[1] * PIXEL, at[2], at[3] * PIXEL + 0.05) end
    for number, stem in ipairs(STEMS) do
        local length = free and down * stem.hangs or down + 0.5
        local pieces = math.ceil((length + BEHIND) / STEP)
        local rings = {}
        for piece = 0, pieces do
            local s = -BEHIND + (length + BEHIND) * piece / pieces
            local at, ahead = place(stem, s), place(stem, s + 0.5)
            local thick = stem.thick * (free and math.min(1, 0.15 + (length - s) / TIP) or 1)
            -- Out of the stem's back, square to the way it runs.
            local ty, tz = (ahead[2] - at[2]) / TALL, ahead[3] - at[3]
            local long = math.sqrt(ty * ty + tz * tz)
            rings[piece] = { at = at, thick = thick, ny = tz / long, nz = -ty / long, light = lit(at) }
        end
        local function rim(ring, degrees)
            local angle = math.rad(degrees)
            local out = math.sin(angle) * ring.thick
            return { (ring.at[1] - math.cos(angle) * ring.thick) * PIXEL, ring.at[2] + out * ring.ny * TALL, (ring.at[3] + out * ring.nz) * PIXEL }
        end
        for piece = 1, pieces do
            local upper, lower = rings[piece - 1], rings[piece]
            for _, band in ipairs(BANDS) do
                painted(builder, PICTURES.vine, band[1], lower.light, { rim(lower, band[2]), rim(lower, band[3]), rim(upper, band[3]), rim(upper, band[2]) })
            end
        end
        local count = math.floor((length + 1) / (LEAVES * 2))
        for index = 0, count do
            -- The first ones lie over the edge, where the stems leave the turf.
            local s = (index * 2 + number - 1) * LEAVES * (index == 0 and 0.3 or 1) - 0.5 + random(index * 2 + number, 72) * 1.6
            if s < length - (free and 1 or 4) then
                local at, way = place(stem, s), number == 1 and 1 or -1
                local size = LENGTH[1] + (LENGTH[2] - LENGTH[1]) * random(index * 2 + number, 73)
                if free then size = size * math.min(1, 0.6 + (length - s) / 20) end
                at[1], at[3] = at[1] + way * stem.thick * 0.7, at[3] + stem.thick * 0.6 + 1
                -- One stem's leaves to the east and the other's to the west, so that they take turns.
                leaf(builder, lit(at), at, way, size, random(index * 2 + number, 74))
            end
        end
    end
end

return StageVine
