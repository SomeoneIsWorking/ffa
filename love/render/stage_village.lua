-- A village as the world map shows it: houses smaller than the hero round a well, behind a low palisade with
-- an arch over the way in. They are Topple's houses (map $0E): white walls, red tiled roofs with two small
-- gables, a round-topped door. Topple's own pictures are not in the world's tileset, so these are plainly
-- coloured in the four colours of a palette.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageVillage = {}

-- Pictures map $00 never shows, whose atlas slots carry the roofs' and the walls' colours
-- (`colour` lines of the stage).
local ROOF, WALL = 0x0D, 0x0E
local YARD = 0x24
local COURSES = 5
-- How far a layer lies before the one it is painted over.
local LAYER = 0.012

local painted, scaled, chance = StageModels.painted, StageModels.scaled, StageModels.chance

-- An upright rectangle facing the camera.
local function plate(builder, id, number, light, x0, y0, x1, y1, z, vertices)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } }, vertices)
end

-- What hangs on a roof, in pixels: FFA's shops show their trade and the inn its name.
local SIGNS = {
    inn = { "###.#..#.#..#", ".#..##.#.##.#", ".#..#.##.#.##", "###.#..#.#..#" },
    kettle = { "..##.", "####.", "#####", ".###." },
    sword = { "....#", "#..#.", ".##..", "#.#.." },
}
local SIGN_PIXEL = 0.055

local function door(builder, light, x, ground, z, height)
    local half = height * 0.31
    local function leaf(number, grow, front)
        local wide, top = half + grow, ground + height + grow
        painted(builder, WALL, number, light, { { x - wide, ground, front }, { x + wide, ground, front }, { x + wide, top - half * 0.8, front },
            { x + wide * 0.6, top - half * 0.15, front }, { x, top, front }, { x - wide * 0.6, top - half * 0.15, front }, { x - wide, top - half * 0.8, front } })
    end
    leaf(3, 0.03, z)
    leaf(2, 0, z + LAYER)
    plate(builder, WALL, 1, light, x - half * 0.7, ground + height * 0.36, x - half * 0.35, ground + height * 0.52, z + LAYER * 2)
end

function StageVillage.house(builder, house)
    local x0, x1, z, ground = house.x, house.x + house.width, house.z, house.y
    local depth, middle, eave = 0.62, house.x + house.width / 2, ground + house.wall
    local light = builder:light(middle, ground + 0.4, z + 0.15)
    -- Its shadow falls east over the yard.
    painted(builder, YARD, 1, scaled(light, 0.62), { { x1 - 0.05, ground + 0.006, z }, { x1 + 0.2, ground + 0.006, z - 0.1 },
        { x1 + 0.2, ground + 0.006, z - 0.5 }, { x1 - 0.05, ground + 0.006, z - depth } })
    plate(builder, WALL, 3, light, x0, ground, x1, eave, z)
    plate(builder, WALL, 0, light, x0 + 0.03, ground + 0.08, x1 - 0.03, eave, z + LAYER)
    plate(builder, WALL, 1, light, x0 + 0.03, eave - 0.12, x1 - 0.03, eave, z + LAYER * 2)
    door(builder, light, middle, ground, z + LAYER * 3, house.wall * 0.86)
    local windows = house.width > 1.1 and { 0.12, 0.29, 0.71, 0.88 } or { 0.18, 0.82 }
    for _, along in ipairs(windows) do
        local x = x0 + house.width * along
        plate(builder, WALL, 3, light, x - 0.055, ground + 0.22, x + 0.055, ground + 0.44, z + LAYER * 3)
        plate(builder, WALL, 2, light, x - 0.03, ground + 0.24, x + 0.01, ground + 0.4, z + LAYER * 4)
    end
    -- The roof: courses of tiles from the eave to the ridge, each stepping over the one below.
    local left, right, front, back = x0 - 0.07, x1 + 0.07, z + 0.1, z - depth / 2
    local tiles = math.floor((right - left) / 0.15 + 0.5)
    local width = (right - left) / tiles
    for course = 0, COURSES - 1 do
        local a, b = course / COURSES, (course + 1) / COURSES
        local za, zb, ya, yb = front + (back - front) * a, front + (back - front) * b, eave - 0.03 + house.roof * a, eave - 0.03 + house.roof * b
        plate(builder, ROOF, 3, light, left, ya - 0.02, right, ya + 0.035, za)
        for tile = 0, tiles - 1 do
            local tx = left + tile * width
            local lit = scaled(light, 0.94 + 0.16 * chance(tile + house.x, course + house.z, 31))
            painted(builder, ROOF, (tile + course) % 2 == 0 and 1 or 2, lit, { { tx + 0.012, ya + 0.035, za }, { tx + width - 0.012, ya + 0.035, za },
                { tx + width - 0.012, yb + 0.01, zb }, { tx + 0.012, yb + 0.01, zb } })
        end
        painted(builder, ROOF, 3, light, { { left, ya + 0.02, za - 0.004 }, { right, ya + 0.02, za - 0.004 }, { right, yb, zb - 0.004 }, { left, yb, zb - 0.004 } })
    end
    painted(builder, ROOF, 2, scaled(light, 0.75), { { left, eave + house.roof, back }, { right, eave + house.roof, back },
        { right, eave, z - depth - 0.06 }, { left, eave, z - depth - 0.06 } })
    plate(builder, ROOF, 0, light, left - 0.02, eave + house.roof - 0.03, right + 0.02, eave + house.roof + 0.03, back + 0.02)
    -- Two small gables at the corners, as Topple's roofs have.
    if house.width > 1.1 then
        for _, x in ipairs({ x0 + 0.2, x1 - 0.2 }) do
            for face, number in ipairs({ 3, 0 }) do
                local wide, rise = 0.23 - face * 0.03, 0.34 - face * 0.03
                painted(builder, face == 1 and ROOF or WALL, number, light, { { x - wide, eave - 0.05, front + face * LAYER },
                    { x + wide, eave - 0.05, front + face * LAYER }, { x, eave - 0.05 + rise, front + face * LAYER } })
            end
        end
    end
    local sign = house.sign and assert(SIGNS[house.sign], "no such roof sign: " .. house.sign)
    if sign then
        local columns, rows = #sign[1], #sign
        local sx, sy, sz = middle - columns * SIGN_PIXEL / 2, eave + 0.12, z + 0.02
        local border = SIGN_PIXEL
        plate(builder, WALL, 3, light, sx - border * 1.6, sy - border * 1.6, sx + columns * SIGN_PIXEL + border * 1.6, sy + rows * SIGN_PIXEL * 1.5 + border * 1.6, sz)
        plate(builder, WALL, 0, light, sx - border, sy - border, sx + columns * SIGN_PIXEL + border, sy + rows * SIGN_PIXEL * 1.5 + border, sz + LAYER)
        for row = 1, rows do
            for column = 1, columns do
                if sign[row]:sub(column, column) == "#" then
                    local px, py = sx + (column - 1) * SIGN_PIXEL, sy + (rows - row) * SIGN_PIXEL * 1.5
                    plate(builder, WALL, 3, light, px, py, px + SIGN_PIXEL, py + SIGN_PIXEL * 1.5, sz + LAYER * 2)
                end
            end
        end
    end
end

-- A round stone well under a little roof.
function StageVillage.well(builder, well)
    local light = builder:light(well.x, well.y + 0.3, well.z + 0.2)
    local rock = StageModels.PICTURES.rock
    StageModels.turned(builder, rock, light, well.x, well.z, well.y, { { 0.2, 0, 0.9 }, { 0.2, 0.2, 0.5 } }, 0.1, 0.9, 6, 0, nil,
        { 0.5, 0.3, 0.3, 0.2 })
    painted(builder, WALL, 3, light, { { well.x - 0.12, well.y + 0.21, well.z + 0.08 }, { well.x + 0.12, well.y + 0.21, well.z + 0.08 },
        { well.x + 0.12, well.y + 0.21, well.z - 0.1 }, { well.x - 0.12, well.y + 0.21, well.z - 0.1 } })
    for _, side in ipairs({ -0.17, 0.14 }) do
        plate(builder, WALL, 2, light, well.x + side, well.y + 0.1, well.x + side + 0.03, well.y + 0.62, well.z + 0.02)
    end
    painted(builder, ROOF, 1, light, { { well.x - 0.24, well.y + 0.56, well.z + 0.14 }, { well.x + 0.24, well.y + 0.56, well.z + 0.14 },
        { well.x + 0.2, well.y + 0.76, well.z - 0.02 }, { well.x - 0.2, well.y + 0.76, well.z - 0.02 } })
    plate(builder, ROOF, 3, light, well.x - 0.24, well.y + 0.52, well.x + 0.24, well.y + 0.57, well.z + 0.145)
end

function StageVillage.sapling(builder, tree)
    StageModels.tree(builder, { x = tree.x - 0.5, y = tree.y, z = tree.z - 0.58, size = tree.size }, nil)
end

-- The way in: two posts and a board across them, high enough to walk under, at the palisade's line.
function StageVillage.entrance(builder, plant, vertices)
    local ground, z, high = plant.y, plant.z + 1.6, Projection.UPRIGHT * 1.25
    local light = builder:light(plant.x + 0.5, ground + 1, z + 0.3)
    local function beam(x0, y0, x1, y1, front)
        plate(builder, WALL, 3, light, plant.x + x0, ground + y0, plant.x + x1, ground + y1, z + front, vertices)
        plate(builder, WALL, 2, light, plant.x + x0 + 0.03, ground + y0 + 0.03, plant.x + x1 - 0.03, ground + y1 - 0.03, z + front + LAYER, vertices)
        plate(builder, WALL, 1, light, plant.x + x0 + 0.03, ground + y1 - 0.08, plant.x + x1 - 0.03, ground + y1 - 0.03, z + front + LAYER * 2, vertices)
    end
    beam(-0.08, 0, 0.1, high, 0)
    beam(0.9, 0, 1.08, high, 0)
    beam(-0.22, high - 0.12, 1.22, high + 0.14, 0.03)
    -- The village's sign under the beam: a house.
    plate(builder, WALL, 3, light, plant.x + 0.3, ground + high - 0.5, plant.x + 0.7, ground + high - 0.12, z, vertices)
    plate(builder, WALL, 0, light, plant.x + 0.33, ground + high - 0.47, plant.x + 0.67, ground + high - 0.15, z + LAYER, vertices)
    painted(builder, ROOF, 2, light, { { plant.x + 0.37, ground + high - 0.32, z + LAYER * 2 }, { plant.x + 0.63, ground + high - 0.32, z + LAYER * 2 },
        { plant.x + 0.5, ground + high - 0.18, z + LAYER * 2 } }, vertices)
    plate(builder, WALL, 2, light, plant.x + 0.42, ground + high - 0.43, plant.x + 0.58, ground + high - 0.32, z + LAYER * 2, vertices)
end

return StageVillage
