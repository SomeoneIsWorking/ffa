-- The vine for those who like FFA's own best (setting `ffa_vines`): its tile, pixel for pixel, with a body. Its winding stem is round, its leaves arch and
-- lift off the rock towards their tips; every pixel is a small block, so what stands out shows its top and its dark sides.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageFfaVine = {}

local PICTURES, PIXEL, SIZE = StageModels.PICTURES, 1 / 16, 16
local painted, scaled = StageModels.painted, StageModels.scaled
-- FFA's colour numbers, 0 light to 3 dark, without the rock behind; it joins on to itself.
local TILE = {
}
-- The stem's middle in each row, and how far to its sides it reaches.
local STEM, REACH = { 7.5, 7.5, 7.5, 8.5, 8.5, 8.5, 8.5, 9, 9.5, 9.5, 9, 8.5, 8.5, 8.5, 8.5, 7.5 }, 2
-- The rows a vine that hangs free may stop after: each under a leaf.
local STOPS = { [9] = true, [16] = true }
-- In pixels: how far the rock's stones reach out, how much a leaf lifts with each pixel away from the stem, and how thick it is.
local OUT, LIFT, LEAF = 2.6, 0.32, 0.7
-- How tall a pixel is to look square from the camera.
local TALL = PIXEL * Projection.UPRIGHT
-- How far down and aside a face behind a step must reach for each unit it stands behind, however the camera leans, and how far past its sides.
local REACHES, ASIDE, LAP = 2.5, 0.5, PIXEL / 24
-- How the light falls on the vine's top, so that it looks as its front does, and on a block's west and east.
local TOP, WEST, EAST = 0.79, 0.95, 0.7
-- A leaf arches: it is lit where it rises and darker where it turns down, by the pixels from its upper edge.
local ARCH = { 1.1, 1.12, 1.08, 1, 0.92, 0.84, 0.78 }

local function ink(row, column)
    if column < 1 or column > SIZE then return nil end
    return tonumber(TILE[(row - 1) % SIZE + 1]:sub(column, column))
end

-- How far each pixel stands out from the rock, how far back its block goes, and how its light falls.
local FRONT, BACK, ARCHED = {}, {}, {}
for row = 1, SIZE do
    FRONT[row], BACK[row], ARCHED[row] = {}, {}, {}
    for column = 1, SIZE do
        if ink(row, column) then
            local under = 1
            while under < #ARCH and ink(row - under, column) do under = under + 1 end
            local away = math.max(0, math.abs(column - STEM[row]) - REACH)
            local out = OUT + away * LIFT
            if away == 0 then out = OUT + 0.4 + 1.8 * math.sqrt(math.max(0, 1 - ((column - STEM[row]) / (REACH + 0.2)) ^ 2)) end
            FRONT[row][column], BACK[row][column] = out, away == 0 and 0 or out - LEAF
            ARCHED[row][column] = away == 0 and 1 or ARCH[under]
        end
    end
end

function StageFfaVine.vine(builder, climb)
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
        return FRONT[(row - 1) % SIZE + 1][column]
    end
    for row = 1, rows do
        local high = top - (row - 1) * TALL
        local low = math.max(bottom, high - TALL)
        for column = 1, SIZE do
            local out = front(row, column)
            if out then
                local number, back = ink(row, column), BACK[(row - 1) % SIZE + 1][column]
                local x0, x1, z = (west + column - 1) * PIXEL, (west + column) * PIXEL, (edge + out) * PIXEL
                -- Light is taken at one distance from the rock, or single pixels would stand out.
                local light = scaled(builder:light((west + 8) * PIXEL, (high + low) / 2, (edge + SIZE / 4) * PIXEL), ARCHED[(row - 1) % SIZE + 1][column])
                painted(builder, PICTURES.vine, number, light, { { x0, low, z }, { x1, low, z }, { x1, high, z }, { x0, high, z } })
                -- Its top and its sides, as far back as the next block or its own.
                local function behind(beside) return (edge + math.max(back, beside or 0)) * PIXEL end
                local above, left, right = behind(front(row - 1, column)), behind(front(row, column - 1)), behind(front(row, column + 1))
                if row == 1 then
                    painted(builder, PICTURES.vine, number, scaled(light, TOP), { { x0, high, z }, { x1, high, z }, { x1, high, above }, { x0, high, above } })
                elseif above < z then
                    -- A face that looks up is lit and reads as a seam, so the step is closed by one that looks as the pixel does,
                    -- standing behind it and reaching down out of sight.
                    local down = high - (z - above) * REACHES
                    painted(builder, PICTURES.vine, number, light, { { x0 - LAP, down, above }, { x1 + LAP, down, above }, { x1 + LAP, high, above }, { x0 - LAP, high, above } })
                end
                -- Its sides show where the vine ends; a step within it is closed as above.
                local function side(beside, x, inward, shade, points)
                    if beside >= z then return end
                    if not front(row, column - inward) then
                        painted(builder, PICTURES.vine, number, scaled(light, shade), points)
                        return
                    end
                    local a, b = x, x + inward * (z - beside) * ASIDE
                    painted(builder, PICTURES.vine, number, light, { { math.min(a, b), low, beside }, { math.max(a, b), low, beside }, { math.max(a, b), high, beside }, { math.min(a, b), high, beside } })
                end
                side(left, x0, 1, WEST, { { x0, low, left }, { x0, low, z }, { x0, high, z }, { x0, high, left } })
                side(right, x1, -1, EAST, { { x1, low, z }, { x1, low, right }, { x1, high, right }, { x1, high, z } })
            end
        end
    end
end

return StageFfaVine
