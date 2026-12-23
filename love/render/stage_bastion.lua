-- Strongholds too large for one castle front (love/render/stage_castle.lua): single round towers, battlements along the edge of
-- any high ground, gates through a curtain wall, tiled halls on a deck, and what a story shuts or opens in them.
local StageCastle = require("love.render.stage_castle")
local StageModels = require("love.render.stage_models")

local StageBastion = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local Parts = StageCastle.PARTS

-- FFA's portcullis, its paving, and a castle picture that holds all four colours.
local BARS, PAVING, INK = 0x1F, 0x58, 0x1F
-- The slot whose class colours the roofs (`colour slate $39`); FFA draws none.
local ROOF = 0x39
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
-- How far a tower's crown stands over the wall it guards, as in the castle's own.
local CROWN = 1.15
local MERLON = { pitch = 0.62, wide = 0.36, high = 0.5, thick = 0.26 }

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function slab(builder, id, number, light, x0, x1, y, front, back)
    painted(builder, id, number, light, { { x0, y, front }, { x1, y, front }, { x1, y, back }, { x0, y, back } })
end

-- The deck of a tower without a roof: FFA's paving inside the merlons, and a hatch over the stair.
local function deck(builder, work, radius)
    local middle, z, y = work.x + radius, work.z + 1 - radius, work.y + work.high + 0.01
    local light, reach = builder:light(middle, y + 0.6, z), radius * 0.97 - 0.1
    local step = 0.25
    for row = -math.ceil(reach / step), math.ceil(reach / step) - 1 do
        for column = -math.ceil(reach / step), math.ceil(reach / step) - 1 do
            local x0, z0 = middle + column * step, z + row * step
            if (x0 + step / 2 - middle) ^ 2 + (z0 + step / 2 - z) ^ 2 < reach ^ 2 then
                local u, v = x0 % 1, z0 % 1
                polygon(builder, PAVING, light, { { x0, y, z0 + step, u, v + step }, { x0 + step, y, z0 + step, u + step, v + step },
                    { x0 + step, y, z0, u + step, v }, { x0, y, z0, u, v } })
            end
        end
    end
    slab(builder, INK, BLACK, light, middle - 0.42, middle + 0.42, y + 0.01, z + 0.34, z - 0.4)
    for plank = 0, 2 do slab(builder, INK, DARK, light, middle - 0.36 + plank * 0.25, middle - 0.15 + plank * 0.25, y + 0.02, z + 0.27, z - 0.34) end
    slab(builder, INK, LIGHT, light, middle - 0.36, middle + 0.35, y + 0.03, z - 0.2, z - 0.27)
end

local function tower(builder, work)
    local wide = work.x1 - work.x + 1
    Parts.tower(builder, { towers = wide, area = { level = work.y }, z = work.z - 1, wall = work.high - CROWN, style = work.roof ~= "cone" and work.roof or nil, roof = ROOF },
        work.x + wide / 2)
    if work.roof == "bare" then deck(builder, work, wide / 2) end
end

-- One merlon standing free: its near face, its top, and the dark of its far side on the ground behind.
local function merlon(builder, light, x0, x1, y, front, back)
    plate(builder, INK, BLACK, light, x0 - 0.03, y, x1 + 0.03, y + MERLON.high + 0.02, front)
    plate(builder, INK, LIGHT, light, x0, y, x1, y + MERLON.high - 0.05, front + 0.012)
    plate(builder, INK, BLACK, light, x0, y + MERLON.high * 0.42, x1, y + MERLON.high * 0.5, front + 0.024)
    slab(builder, INK, BLACK, light, x0 - 0.03, x1 + 0.03, y + MERLON.high, front, back - 0.03)
    slab(builder, INK, WHITE, light, x0, x1, y + MERLON.high + 0.004, front, back)
end

-- Merlons on a wall's edge: `side=south` or `north` runs from x0 to x1, `east` or `west` from z to `z1` along that side of x0.
local function crenel(builder, work)
    local y = work.y
    if work.side == "south" then
        Parts.cornice(builder, work.x, work.x1 + 1, y, work.z + 1)
        Parts.battlements(builder, work.x + 0.06, work.x1 + 0.94, y, work.z + 1.1)
    elseif work.side == "north" then
        Parts.battlements(builder, work.x + 0.06, work.x1 + 0.94, y, work.z + MERLON.thick + 0.04)
    else
        local x0 = work.side == "west" and work.x or work.x1 + 1 - MERLON.thick
        local count = math.floor((work.z1 + 1 - work.z) / MERLON.pitch)
        for index = 0, count - 1 do
            local back = work.z + (index + 0.2) * MERLON.pitch
            merlon(builder, builder:light(x0 + 0.13, y + 0.6, back + 0.4), x0, x0 + MERLON.thick, y, back + MERLON.wide, back)
        end
    end
end

-- A gate through a wall `high` over the ground of its passage: the castle's own gate, and paving over it.
local function gatehouse(builder, work)
    local top = work.y + work.high
    Parts.gateway(builder, { area = { level = work.y }, door0 = work.x, door1 = work.x1, gate = work.gate }, work.z + 1, top)
    for x = work.x, work.x1 do
        local light = builder:light(x + 0.5, top + 0.1, work.z + 0.5)
        polygon(builder, PAVING, light, { { x, top, work.z + 1, 0, 1 }, { x + 1, top, work.z + 1, 1, 1 }, { x + 1, top, work.z, 1, 0 }, { x, top, work.z, 0, 0 } })
    end
end

-- A long house of brick on a deck, its ridge from west to east, a row of slits under its eaves.
local function hall(builder, work)
    local x0, x1, y, front = work.x, work.x1 + 1, work.y, work.z + 1
    local eave, deep = y + work.high, work.depth
    Parts.bricks(builder, x0, x1, y, eave, front, y, true)
    local light = builder:light((x0 + x1) / 2, y + 0.9, front + 0.35)
    local windows = math.max(1, math.floor((x1 - x0) / 1.1))
    for index = 0, windows - 1 do Parts.slit(builder, light, x0 + (index + 0.5) * (x1 - x0) / windows, y + work.high * 0.36, front + 0.02) end
    local rise = deep * 0.42
    local sky = builder:light((x0 + x1) / 2, eave + rise + 1, front)
    plate(builder, ROOF, BLACK, sky, x0 - 0.14, eave - 0.12, x1 + 0.14, eave + 0.02, front + 0.16)
    Parts.tiles(builder, sky, function(along, up)
        return { x0 - 0.14 + (x1 - x0 + 0.28) * along, eave + rise * up, front + 0.16 - (deep / 2 + 0.16) * up }
    end, math.floor((x1 - x0) * 3 + 0.5), math.floor(deep * 2.4 + 0.5), x0, ROOF)
    plate(builder, ROOF, WHITE, sky, x0 - 0.17, eave + rise - 0.03, x1 + 0.17, eave + rise + 0.07, front - deep / 2 + 0.02)
    painted(builder, ROOF, DARK, scaled(sky, 0.8), { { x0 - 0.14, eave + rise, front - deep / 2 }, { x1 + 0.14, eave + rise, front - deep / 2 }, { x1 + 0.14, eave + rise * 0.7, front - deep * 0.72 },
        { x0 - 0.14, eave + rise * 0.7, front - deep * 0.72 } })
end

-- What stands on walked ground until a story moves it ------------------------------------------------

-- A portcullis let down across a cell.
local function portcullis(builder, at, vertices)
    local x, y, z, high = at.x, at.y, at.z + 0.86, 2.7
    local light = builder:light(x + 0.5, y + 1, at.z + 1.4)
    for part = 0, 1 do
        local y0, y1 = y + part * high / 2, y + (part + 1) * high / 2
        polygon(builder, BARS, light, { { x, y0, z, 0, 1 }, { x + 1, y0, z, 1, 1 }, { x + 1, y1, z, 1, 0 }, { x, y1, z, 0, 0 } }, vertices)
    end
    for spike = 0, 3 do
        local middle = x + (spike + 0.5) / 4
        painted(builder, INK, LIGHT, light, { { middle - 0.07, y + 0.12, z + 0.01 }, { middle, y - 0.02, z + 0.01 }, { middle + 0.07, y + 0.12, z + 0.01 } }, vertices)
    end
end

-- Stones that fill a hole in the rock, lying one on another.
local function rubble(builder, at, vertices)
    local light = builder:light(at.x + 0.5, at.y + 0.6, at.z + 1.3)
    for index = 0, 6 do
        local row = index < 3 and 0 or index < 5 and 1 or 2
        local column = row == 0 and index or row == 1 and index - 2.5 or index - 4.5
        local x, y = at.x + 0.2 + column * 0.31, at.y + 0.22 + row * 0.42
        local size, z = 0.24 + 0.06 * chance(at.x + index, at.z, 221), at.z + 0.92 - row * 0.12
        local rim, face = {}, {}
        for step = 0, 7 do
            local angle = step * math.pi / 4 + index
            local reach = size * (0.85 + 0.3 * chance(index, step, 222))
            local across, up = math.cos(angle) * reach, math.sin(angle) * reach
            rim[#rim + 1] = { x + across, y + up, z, 0.5 + across, 0.5 - up }
            face[#face + 1] = { x + across * 0.7, y + up * 0.7 + 0.03, z + 0.14, 0.5 + across * 0.7, 0.5 - up * 0.7 }
        end
        for step = 1, 8 do
            local after = step % 8 + 1
            polygon(builder, StageModels.PICTURES.rock_shade, light, { rim[step], rim[after], face[after], face[step] }, vertices)
        end
        polygon(builder, builder.atlas.light_slots[StageModels.PICTURES.rock], scaled(light, 1.05), face, vertices)
    end
end

-- A block of masonry pushed into a passage ($6c).
local function blockade(builder, at, vertices)
    local x, y, front, high = at.x, at.y, at.z + 1, 1.5
    local light = builder:light(x + 0.5, y + 0.8, front + 0.4)
    polygon(builder, 0x55, light, { { x, y, front, 0, 1 }, { x + 1, y, front, 1, 1 }, { x + 1, y + high, front, 1, 0 }, { x, y + high, front, 0, 0 } }, vertices)
    polygon(builder, PAVING, light, { { x, y + high, front, 0, 1 }, { x + 1, y + high, front, 1, 1 }, { x + 1, y + high, front - 1, 1, 0 }, { x, y + high, front - 1, 0, 0 } }, vertices)
end

StageBastion.MODELS = { tower = tower, crenel = crenel, gatehouse = gatehouse, hall = hall }
StageBastion.SEALS = { portcullis = portcullis, rubble = rubble, unseen = function() end }
StageBastion.CHANGED = { [0x1F] = portcullis, [0x0F] = function() end, [0x6C] = blockade }
StageBastion.HEIGHTS = {
    tower = function(work, x, z)
        local radius = (work.x1 - work.x + 1) / 2
        return (x - work.x - radius) ^ 2 + (z - work.z - 1 + radius) ^ 2 < radius ^ 2 and work.high or nil
    end,
    hall = function(work, _, z)
        local along = math.abs(z - (work.z + 1 - work.depth / 2)) / (work.depth / 2)
        return along <= 1 and work.high + work.depth * 0.42 * (1 - along) or nil
    end,
    gatehouse = function(work) return work.high end,
}

return StageBastion
