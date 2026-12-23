-- The vine for those who like FFA's own best (setting `ffa_vines`): its tile, pixel for pixel, with a body. It is one skin, whose
-- pixels share their corners, so no camera finds a crack or a lit step in it: round over the winding stem, the leaves arching
-- and lifting off the rock towards their tips, with a rim where the vine ends.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageFfaVine = {}

local PICTURES, PIXEL, SIZE = StageModels.PICTURES, 1 / 16, 16
local painted, scaled = StageModels.painted, StageModels.scaled
-- Which of the tile's pixels are vine (#) and not the rock behind it, so that it joins on to itself; a digit is a pixel in another
-- of FFA's four colours than the tile has there. The pixels themselves come from the player's ROM.
local CUT = {
    ".....####.......",
    ".....####.......",
    ".....####.......",
    "......#######...",
    "......########..",
    "......#########.",
    "......##########",
    "......3#########",
    "......3########.",
    "..#########.....",
    ".#########......",
    "##########......",
    "##########......",
    "##########......",
    "######3013......",
    "###..3###.......",
}
-- The stem's middle in each row, and how far to its sides it reaches.
local STEM, REACH = { 7.5, 7.5, 7.5, 8.5, 8.5, 8.5, 8.5, 9, 9.5, 9.5, 9, 8.5, 8.5, 8.5, 8.5, 7.5 }, 2
-- The rows a vine that hangs free may stop after: each under a leaf.
local STOPS = { [9] = true, [16] = true }
-- In pixels: how far the rock's stones reach out, how much a leaf lifts with each pixel away from the stem, and how thick it is.
local OUT, LIFT, LEAF = 2.6, 0.32, 0.7
-- How tall a pixel is to look square from the camera.
local TALL = PIXEL * Projection.UPRIGHT
-- How the light falls on the vine's top, so that it looks as its front does, and on its rim's west and east.
local TOP, WEST, EAST = 0.79, 0.95, 0.7
-- A leaf arches: it is lit where it rises and darker where it turns down, by the pixels from its upper edge.
local ARCH = { 1.1, 1.12, 1.08, 1, 0.92, 0.84, 0.78 }

-- The vine with a body, from FFA's picture of it: each pixel's colour number, how far it stands out from the rock, how far back
-- its rim goes, and how its light falls.
local function grown(picture)
    local vine = { ink = {}, front = {}, back = {}, arched = {} }
    for row = 1, SIZE do
        vine.ink[row] = {}
        for column = 1, SIZE do
            local mark = CUT[row]:sub(column, column)
            if mark == "#" then vine.ink[row][column] = picture[(row - 1) * SIZE + column]
            elseif mark ~= "." then vine.ink[row][column] = tonumber(mark) end
        end
    end
    local function inked(row, column) return vine.ink[(row - 1) % SIZE + 1][column] end
    for row = 1, SIZE do
        vine.front[row], vine.back[row], vine.arched[row] = {}, {}, {}
        for column = 1, SIZE do
            if inked(row, column) then
                local under = 1
                while under < #ARCH and inked(row - under, column) do under = under + 1 end
                local away = math.max(0, math.abs(column - STEM[row]) - REACH)
                -- A leaf grows out of the stem's edge, without a step between them.
                local aside = math.min(REACH, math.abs(column - STEM[row])) / (REACH + 0.2)
                local out = OUT + 0.4 + 1.8 * math.sqrt(1 - aside * aside) + away * LIFT
                vine.front[row][column], vine.back[row][column] = out, away == 0 and 0 or out - LEAF
                vine.arched[row][column] = away == 0 and 1 or ARCH[under]
            end
        end
    end
    return vine
end

local vines = setmetatable({}, { __mode = "k" })

function StageFfaVine.vine(builder, climb)
    local picture = builder.metatiles[PICTURES.vine + 1]
    local vine = vines[picture] or grown(picture)
    vines[picture] = vine
    local west, edge, top = climb.x * SIZE, (climb.z + 1) * SIZE, climb.top.level
    local before = builder.stage:area_at(climb.x, climb.z + 1)
    local bottom = climb.bottom.level
    local rows = math.ceil((top - bottom) / TALL - 0.01)
    if before and bottom - before.level > 0.1 then
        rows = math.floor((top - bottom) / TALL)
        while rows > 9 and not STOPS[(rows - 1) % SIZE + 1] do rows = rows - 1 end
    end
    local function front(row, column)
        if row < 1 or row > rows then return nil end
        return vine.front[(row - 1) % SIZE + 1][column]
    end
    -- How far the skin stands out at the corner above and west of a pixel: midway between the pixels that meet there.
    local function corner(row, column)
        local sum, count = 0, 0
        for down = -1, 0 do
            for along = -1, 0 do
                local out = front(row + down, column + along)
                if out then sum, count = sum + out, count + 1 end
            end
        end
        return (edge + sum / count) * PIXEL
    end
    for row = 1, rows do
        local high = top - (row - 1) * TALL
        local low = math.max(bottom, high - TALL)
        for column = 1, SIZE do
            if front(row, column) then
                local at = (row - 1) % SIZE + 1
                local number, behind = vine.ink[at][column], (edge + vine.back[at][column]) * PIXEL
                local x0, x1 = (west + column - 1) * PIXEL, (west + column) * PIXEL
                local a, b, c, d = corner(row + 1, column), corner(row + 1, column + 1), corner(row, column + 1), corner(row, column)
                -- Light is taken at one distance from the rock, or single pixels would stand out.
                local light = scaled(builder:light((west + 8) * PIXEL, (high + low) / 2, (edge + SIZE / 4) * PIXEL), vine.arched[at][column])
                painted(builder, PICTURES.vine, number, light, { { x0, low, a }, { x1, low, b }, { x1, high, c }, { x0, high, d } })
                if not front(row - 1, column) then
                    painted(builder, PICTURES.vine, number, scaled(light, TOP), { { x0, high, d }, { x1, high, c }, { x1, high, behind }, { x0, high, behind } })
                end
                if not front(row, column - 1) then
                    painted(builder, PICTURES.vine, number, scaled(light, WEST), { { x0, low, behind }, { x0, low, a }, { x0, high, d }, { x0, high, behind } })
                end
                if not front(row, column + 1) then
                    painted(builder, PICTURES.vine, number, scaled(light, EAST), { { x1, low, b }, { x1, low, behind }, { x1, high, behind }, { x1, high, c } })
                end
            end
        end
    end
end

return StageFfaVine
