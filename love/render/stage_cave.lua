-- A cave mouth in a cliff: a ragged arch between two boulders, framed in loose stones, whose floor runs back into
-- the dark. The camera sees no side walls. Where the ground before it is water, the water runs in.
local StageModels = require("love.render.stage_models")

local StageCave = {}

local PICTURES = StageModels.PICTURES
local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance

local WATER = 0x17
-- One FFA picture's height on a cliff, as the hut's door is; a lower cliff keeps this much rock over the arch.
local TALL, LINTEL = 1.8, 0.3
-- A mouth under a skull (love/render/stage_skull.lua) leaves room for its eyes.
local JAW = 1.5
-- How far the floor is seen to run back, and in how many bands it darkens.
local DEEP, BANDS = 0.94, 5

local function shape(cave)
    local half = cave.width / 2
    return cave.x + half, half - 0.06, math.min((cave.skull and JAW or TALL) + (cave.width - 1) * 0.5, cave.top - cave.bottom - LINTEL)
end

-- The height of the opening over its floor at a world x, nil beside it.
local function arch(cave, x)
    local middle, half, tall = shape(cave)
    local off = math.abs(x - middle) / half
    if off > 1 then return nil end
    -- A ragged roof: FFA's cave has rock teeth hanging into it.
    return tall * (1 - off ^ 3.4 * 0.5 - 0.07 * math.abs(math.sin(x * 11 + cave.z)))
end

-- Whether a point of the cliff's face is open, for love/render/stage_geometry.lua.
function StageCave.open(cave, x, y)
    local height = arch(cave, x)
    return height ~= nil and y - cave.bottom < height
end

-- A rough stone set in the rock's face: a flat, worn front and a bevel to the face behind it.
function StageCave.block(builder, light, x, y, z, wide, high, out, salt)
    local sides, front, back = 7, {}, {}
    local turn = chance(x, y, salt) * math.pi
    -- A great stone shows one whole picture, not its neighbours in the atlas.
    local shown = math.min(1, 0.4 / math.max(wide, high))
    for step = 0, sides - 1 do
        local angle = turn + step * 2 * math.pi / sides
        local reach = 0.82 + 0.3 * chance(x + step, y, salt + 1)
        local across, up = math.cos(angle) * wide * reach, math.sin(angle) * high * reach
        back[step + 1] = { x + across, y + up, z - 0.05, 0.5 + across * shown, 0.5 - up * shown * 0.6 }
        front[step + 1] = { x + across * 0.72, y + up * 0.72 + 0.02, z + out, 0.5 + across * shown * 0.8, 0.45 - up * shown * 0.5 }
    end
    for step = 1, sides do
        local after = step % sides + 1
        polygon(builder, PICTURES.rock_shade, scaled(light, 0.95), { back[step], back[after], front[after], front[step] })
    end
    polygon(builder, builder.atlas.light_slots[PICTURES.rock], scaled(light, 1.05), front)
end

function StageCave.cave(builder, cave)
    local middle, half, tall = shape(cave)
    local face, floor = cave.z + 1, cave.bottom + 0.01
    local outside = builder:light(middle, floor + 0.5, face + 0.4)
    -- The dark behind everything, then the floor, lighter toward the mouth.
    local dark = { 0.05, 0.05, 0.07 }
    painted(builder, PICTURES.rock_shade, 3, dark, { { middle - half - 0.15, floor, face - DEEP }, { middle + half + 0.15, floor, face - DEEP },
        { middle + half + 0.15, cave.bottom + tall + 0.1, face - DEEP }, { middle - half - 0.15, cave.bottom + tall + 0.1, face - DEEP } })
    for band = 0, BANDS - 1 do
        local near, far = face + 0.14 - band * (DEEP + 0.14) / BANDS, face + 0.14 - (band + 1) * (DEEP + 0.14) / BANDS
        local lit = scaled(outside, 0.62 * (1 - band / BANDS) ^ 2.4)
        local x0, x1 = middle - half - 0.12, middle + half + 0.12
        if cave.flooded then
            painted(builder, WATER, 2, scaled(lit, 1.2), { { x0, floor, near }, { x1, floor, near }, { x1, floor, far }, { x0, floor, far } })
            for line = 0, cave.width * 3 do
                local x = x0 + 0.1 + (x1 - x0 - 0.3) * chance(cave.x + line, band, 61)
                painted(builder, WATER, 1, lit, { { x, floor + 0.01, far + 0.09 }, { x + 0.16, floor + 0.01, far + 0.09 }, { x + 0.16, floor + 0.01, far + 0.03 },
                    { x, floor + 0.01, far + 0.03 } })
            end
        else
            local v0, v1 = (band % 3) / 3, (band % 3 + 1) / 3
            polygon(builder, PICTURES.rock, lit, { { x0, floor, near, 0, v1 }, { x1, floor, near, 1, v1 }, { x1, floor, far, 1, v0 }, { x0, floor, far, 0, v0 } })
        end
    end
    -- Stones round the arch, no two alike and set outside the opening, and a fallen one at each foot.
    local count = 6 + 3 * (cave.width - 1)
    for stone = 0, count do
        local along = stone / count * 2 - 1
        local off = (along < 0 and -1 or 1) * math.abs(along) ^ 0.75
        local height = arch(cave, middle + off * half * 0.98)
        local size = 0.13 + 0.09 * chance(cave.x + stone, cave.z, 62)
        local x, y = middle + off * (half + 0.08), cave.bottom + height + size * 0.95
        StageCave.block(builder, builder:light(x, y, face + 0.25), x, y, face + 0.08, size * 1.25, size * 1.3, 0.1 + 0.1 * chance(cave.x, cave.z + stone, 66), 63)
    end
    for side = -1, 1, 2 do
        local x = middle + side * (half + 0.13)
        local light = builder:light(x, cave.bottom + 0.4, face + 0.35)
        StageCave.block(builder, light, x + side * 0.02, cave.bottom + tall * 0.38, face + 0.08, 0.15, 0.3, 0.12, 64)
        StageCave.block(builder, light, x + side * 0.05, cave.bottom + 0.14, face + 0.16, 0.2, 0.3, 0.2, 65 + side)
    end
end

-- A cave the story opens: the rock that fills it, and what is there once FFA draws its cave tile.
StageCave.TILE = 0x4C

local function into(builder, vertices) return setmetatable({ solid = vertices }, { __index = builder }) end

function StageCave.slab(builder, plant, vertices)
    local cave = plant.cave
    into(builder, vertices):face(plant.area, cave.x, cave.z + 1, cave.x + 1, cave.z + 1, cave.top, cave.bottom, { fills = cave })
end

function StageCave.mouth(builder, plant, vertices) StageCave.cave(into(builder, vertices), plant.cave) end

return StageCave
