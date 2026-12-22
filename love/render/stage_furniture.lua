-- The furniture of a hand-designed room (`thing` records of data/diorama/stages/*.stage) and the light
-- indoors. Each piece is modelled as the thing it is and wears FFA's own picture of it. Only what faces
-- the camera, from the south and above, is built.
local StageModels = require("love.render.stage_models")

local StageFurniture = {}

-- FFA's indoor pictures ($xx metatiles of map $06's tileset).
local PICTURES = { brazier = 0x16, bed_head = 0x0F, bed_foot = 0x1F, bench = { 0x17, 0x18, 0x19 }, bench_end = 0x62,
    jar = 0x1A, stool = 0x0D, table = 0x1D, rug = 0x38, shutter = { 0x12, 0x13 } }
local PIXEL = 1 / 16
local SIDES = 12
-- The room is dim and warm toward its brazier.
local AMBIENT, GLOW, GLOW_REACH = { 0.80, 0.77, 0.75 }, { 0.22, 0.18, 0.08 }, 6
local CORNER, CORNER_REACH = 0.22, 0.4

function StageFurniture.light(builder, x, y, z)
    local glow = 0
    for _, thing in ipairs(builder.stage.things) do
        if thing.kind == "brazier" then
            local dx, dy, dz = x - thing.x - 0.5, y - thing.y - 1.2, z - thing.z - 0.5
            glow = math.max(glow, 1 - math.sqrt(dx * dx + dy * dy + dz * dz) / GLOW_REACH)
        end
    end
    local shade = 1
    for step = 0, 7 do
        local angle = step * math.pi / 4
        local at_x, at_z = x + math.cos(angle) * CORNER_REACH, z + math.sin(angle) * CORNER_REACH
        local height = builder:height(at_x, at_z)
        for _, thing in ipairs(builder.stage.things) do
            if thing.kind ~= "rug" and thing.kind ~= "shutter" and at_x > thing.x + 0.08 and at_x < thing.x + thing.width - 0.08
                and at_z > thing.z + 0.08 and at_z < thing.z + thing.length - 0.02 then
                height = math.max(height, thing.y + 0.45)
            end
        end
        if height > y + 0.3 then shade = shade - CORNER / 4 end
    end
    local light = {}
    for channel = 1, 3 do light[channel] = math.min(1, shade * (AMBIENT[channel] + GLOW[channel] * glow)) end
    return light
end

local function quad(builder, id, light, x0, y0, z0, x1, y1, z1, u0, v0, u1, v1)
    StageModels.polygon(builder, id, light, { { x0, y0, z0, u0, v1 }, { x1, y0, z0, u1, v1 }, { x1, y1, z1, u1, v0 }, { x0, y1, z1, u0, v0 } })
end

-- A box's top and front, showing the parts of a picture given as { top row, last row } in pixels.
local function box(builder, id, x0, x1, z0, z1, ground, height, top, front)
    quad(builder, id, builder:light((x0 + x1) / 2, ground + height, (z0 + z1) / 2), x0, ground + height, z1, x1, ground + height, z0,
        0, top[1] * PIXEL, 1, top[2] * PIXEL)
    quad(builder, id, builder:light((x0 + x1) / 2, ground + height / 2, z1 + 0.1), x0, ground, z1, x1, ground + height, z1,
        0, front[1] * PIXEL, 1, front[2] * PIXEL)
end

-- A turned shape: rings of { radius, height, v } from the bottom up, its skin showing the front half of a
-- picture between columns `u0` and `u1`, and a lid showing an ellipse of the picture.
local function turned(builder, id, x, z, ground, rings, u0, u1, lid)
    local light = builder:light(x, ground + 0.4, z + 0.5)
    for step = 0, SIDES / 2 - 1 do
        local a, b = step * 2 * math.pi / SIDES, (step + 1) * 2 * math.pi / SIDES
        local function at(ring, angle)
            return { x - math.cos(angle) * ring[1], ground + ring[2], z + math.sin(angle) * ring[1],
                u0 + (u1 - u0) * (1 - math.cos(angle)) / 2, ring[3] }
        end
        for index = 1, #rings - 1 do
            StageModels.polygon(builder, id, light, { at(rings[index], a), at(rings[index], b), at(rings[index + 1], b), at(rings[index + 1], a) })
        end
    end
    local top, points = rings[#rings], {}
    for step = 0, SIDES - 1 do
        local angle = step * 2 * math.pi / SIDES
        local dx, dz = math.cos(angle), math.sin(angle)
        points[#points + 1] = { x + dx * top[1], ground + top[2], z + dz * top[1], lid[1] + dx * lid[3], lid[2] + dz * lid[4] }
    end
    StageModels.polygon(builder, id, builder:light(x, ground + top[2], z), points)
end

function StageFurniture.stool(builder, thing)
    turned(builder, PICTURES.stool, thing.x + 0.5, thing.z + 0.5, thing.y, { { 0.27, 0, 15 / 16 }, { 0.27, 0.3, 11 / 16 },
        { 0.33, 0.34, 10.5 / 16 }, { 0.33, 0.42, 9.5 / 16 } }, 0.2, 0.8, { 0.5, 5.5 / 16, 4.2 / 16, 2.8 / 16 })
end

StageFurniture["table"] = function(builder, thing)
    turned(builder, PICTURES.table, thing.x + 0.5, thing.z + 0.5, thing.y, { { 0.2, 0, 15 / 16 }, { 0.17, 0.55, 12.5 / 16 },
        { 0.5, 0.62, 11.5 / 16 }, { 0.5, 0.74, 9 / 16 } }, 0.02, 0.98, { 0.5, 5 / 16, 6.4 / 16, 4.2 / 16 })
end

function StageFurniture.jar(builder, thing)
    turned(builder, PICTURES.jar, thing.x + 0.5, thing.z + 0.55, thing.y, { { 0.22, 0, 15 / 16 }, { 0.4, 0.22, 13 / 16 }, { 0.46, 0.5, 10.5 / 16 },
        { 0.38, 0.78, 8.5 / 16 }, { 0.24, 0.92, 7 / 16 }, { 0.31, 1.02, 6 / 16 } }, 0.02, 0.98, { 7.5 / 16, 3.2 / 16, 4.4 / 16, 2.9 / 16 })
end

function StageFurniture.bed(builder, thing)
    local x0, x1, z0, z1, ground = thing.x + 0.04, thing.x + 0.96, thing.z + 0.06, thing.z + 1, thing.y
    -- The slatted headboard stands against the brazier's corner; the pillow lies up against it.
    quad(builder, PICTURES.bed_head, builder:light(thing.x + 0.5, ground + 0.6, z0 + 0.4), x0, ground, z0, x1, ground + 0.95, z0,
        0, 0, 1, 6 / 16)
    quad(builder, PICTURES.bed_head, builder:light(thing.x + 0.5, ground + 0.7, z0 + 0.3), x0, ground + 0.42, z1, x1, ground + 0.42, z0,
        0, 6 / 16, 1, 1)
    quad(builder, PICTURES.bed_head, builder:light(thing.x + 0.5, ground + 0.7, z0 + 0.3), x0 + 0.14, ground + 0.43, z0 + 0.4,
        x1 - 0.14, ground + 0.6, z0 + 0.02, 3 / 16, 6.2 / 16, 13 / 16, 9.8 / 16)
end

function StageFurniture.bedfoot(builder, thing)
    local x0, x1, ground, front = thing.x + 0.04, thing.x + 0.96, thing.y, thing.z + 0.92
    quad(builder, PICTURES.bed_foot, builder:light(thing.x + 0.5, ground + 0.7, thing.z + 0.5), x0, ground + 0.42, front, x1,
        ground + 0.42, thing.z, 0, 0, 1, 11 / 16)
    quad(builder, PICTURES.bed_foot, builder:light(thing.x + 0.5, ground + 0.2, front + 0.1), x0, ground, front, x1,
        ground + 0.5, front, 0, 11 / 16, 1, 1)
end

function StageFurniture.bench(builder, thing)
    for x = thing.x, thing.x + thing.width - 1 do
        local id = thing.width == 1 and PICTURES.bench_end or PICTURES.bench[x - thing.x + 1]
        local first, last = x == thing.x, x == thing.x + thing.width - 1
        local x0, x1 = x + (first and 0.03 or 0), x + 1 - (last and 0.03 or 0)
        if thing.width == 1 then
            box(builder, id, x0, x1, thing.z + 0.02, thing.z + 1.02, thing.y, 0.72, { 0, 16 }, { 12, 16 })
        else
            -- Thick boards on a trestle: the top, its edge, and the dark under it.
            box(builder, id, x0, x1, thing.z, thing.z + 0.96, thing.y + 0.54, 0.18, { 0, 13 }, { 12.5, 14.5 })
            quad(builder, id, builder:light(x + 0.5, thing.y + 0.2, thing.z + 1.1), x0, thing.y, thing.z + 0.84, x1, thing.y + 0.54,
                thing.z + 0.84, 0, 8 / 16, 1, 13 / 16)
        end
    end
end

function StageFurniture.rug(builder, thing)
    for x = thing.x, thing.x + thing.width - 1 do
        box(builder, PICTURES.rug, x, x + 1, thing.z + 0.02, thing.z + 0.98, thing.y, 0.03, { 0, 16 }, { 15, 16 })
    end
end

-- A pleated shutter, gathered at the foot and fanning out like a shell, closed over a door in the far wall.
function StageFurniture.shutter(builder, thing)
    local left, face, ground, pleats, height = thing.x, thing.z + 1, 0, 16, 1.95
    for pleat = 0, pleats - 1 do
        local a, b = pleat / pleats * 2, (pleat + 1) / pleats * 2
        local out_a, out_b = pleat % 2 == 0 and 0.16 or 0.26, pleat % 2 == 0 and 0.26 or 0.16
        local index, u0 = a < 1 and 1 or 2, a % 1
        local light = builder:light(left + (a + b) / 2, ground + 0.9, face + 0.35)
        local function low(at) return 1 + (at - 1) * 0.75 end
        StageModels.polygon(builder, PICTURES.shutter[index], light, { { left + low(a), ground + 0.25, face + out_a, u0, 1 },
            { left + low(b), ground + 0.25, face + out_b, u0 + 2 / 16, 1 }, { left + b, ground + height, face + out_b, u0 + 2 / 16, 0 },
            { left + a, ground + height, face + out_a, u0, 0 } })
    end
end

-- A stone foot with a bowl of fire; the flames lick in the draught.
function StageFurniture.brazier(builder, thing)
    local x, z, ground = thing.x + 0.5, thing.z + 0.55, thing.y
    turned(builder, PICTURES.brazier, x, z, ground, { { 0.26, 0, 15 / 16 }, { 0.12, 0.18, 13 / 16 }, { 0.1, 0.42, 12 / 16 },
        { 0.27, 0.62, 10.5 / 16 }, { 0.29, 0.7, 10 / 16 } }, 5 / 16, 11 / 16, { 0.5, 8 / 16, 2 / 16, 1.5 / 16 })
    local bright = { 1, 1, 1 }
    for tongue = -1, 1 do
        local at_x, at_z = x + tongue * 0.15, z + 0.12 + (tongue == 0 and 0.04 or 0)
        local height = tongue == 0 and 0.95 or 0.6
        for ring, number in ipairs({ 2, 1, 0 }) do
            local size, front = 1.25 - ring * 0.27, at_z + ring * 0.03
            StageModels.painted(builder, PICTURES.brazier, number, bright, { { at_x, ground + 0.62, front }, { at_x + 0.15 * size, ground + 0.62 + height * 0.3 * size, front },
                { at_x + tongue * 0.05, ground + 0.62 + height * size, front, 0.8 }, { at_x - 0.15 * size, ground + 0.62 + height * 0.3 * size, front } })
        end
    end
end

return StageFurniture
