-- Masonry at the size it is walked: battlements whose merlons are blocks of stone, arched doors and drains in a wall, steps
-- let into a floor, torches and banners, and the block a story takes out of a wall. FFA draws a merlon as a pale stone over
-- its bricks and a drain as a black hole; the shapes are designed here. Records: love/world/stage_records_heights.lua.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageRampart = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
-- The overworld's castle bricks, a castle picture that holds all four colours, slate, FFA's door; and of the map's own
-- pictures the one whose slot carries fire.
local BRICK, INK, SLATE, DOOR, FIRE = 0x55, 0x1F, 0x0D, 0x2E, 0xE9
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local LAYER = 0.012
-- A battlement: its wall, then a merlon to each cell, narrower than the cell, and the slope of its cap.
local WALL = { thick = 0.5, high = 0.42 }
local MERLON = { inset = 0.17, high = 0.62, cap = 0.12, over = 0.05 }
-- Openings are drawn taller than wide, against the camera's squash.
local TALL = Projection.UPRIGHT * 0.9
local STONES = 9

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end

local function flat(builder, id, number, light, x0, x1, y, near, far)
    painted(builder, id, number, light, { { x0, y, near }, { x1, y, near }, { x1, y, far }, { x0, y, far } })
end

-- Bricks on an upright face; their courses run on from cell to cell.
local function bricks(builder, light, x0, x1, y0, y1, z)
    local x = x0
    while x < x1 - 1e-6 do
        local next_x = math.min(x1, math.floor(x + 1 + 1e-6))
        local u0, u1 = x - math.floor(x + 1e-6), next_x - math.floor(x + 1e-6)
        polygon(builder, BRICK, light, { { x, y0, z, u0, (y1 - y0) }, { next_x, y0, z, u1, (y1 - y0) }, { next_x, y1, z, u1, 0 }, { x, y1, z, u0, 0 } })
        x = next_x
    end
end

-- One merlon: a block of dressed stone with a cap that sheds the rain, lit on top and dark under its lip.
local function merlon(builder, x0, x1, z0, z1, y)
    local top = y + MERLON.high
    local light = builder:light((x0 + x1) / 2, top, z1 + 0.2)
    local worn = scaled(light, 0.84 + 0.1 * chance(x0, z0, 301))
    bricks(builder, worn, x0, x1, y, top, z1)
    plate(builder, INK, BLACK, light, x0, y, x0 + 0.03, top, z1 + LAYER)
    plate(builder, INK, BLACK, light, x1 - 0.03, y, x1, top, z1 + LAYER)
    local over, cap = MERLON.over, top + MERLON.cap
    plate(builder, INK, BLACK, light, x0 - over, top - 0.05, x1 + over, top, z1 + over)
    plate(builder, INK, LIGHT, worn, x0 - over, top, x1 + over, cap - 0.03, z1 + over)
    -- The cap falls a little toward its front.
    painted(builder, INK, BLACK, light, { { x0 - over - 0.02, cap - 0.03, z1 + over }, { x1 + over + 0.02, cap - 0.03, z1 + over },
        { x1 + over + 0.02, cap + 0.05, z0 - over - 0.03 }, { x0 - over - 0.02, cap + 0.05, z0 - over - 0.03 } })
    painted(builder, INK, WHITE, worn, { { x0 - over + 0.04, cap - 0.015, z1 + over - 0.05 }, { x1 + over - 0.04, cap - 0.015, z1 + over - 0.05 },
        { x1 + over - 0.04, cap + 0.06, z0 - over }, { x0 - over + 0.04, cap + 0.06, z0 - over } })
end

-- The low wall between merlons, from (x0, z0) to (x1, z1).
local function curtain(builder, x0, x1, z0, z1, y)
    local top = y + WALL.high
    local light = builder:light((x0 + x1) / 2, top, z1 + 0.2)
    bricks(builder, light, x0, x1, y, top, z1)
    flat(builder, INK, LIGHT, light, x0, x1, top, z1, z0)
    plate(builder, INK, BLACK, light, x0, top - 0.04, x1, top, z1 + LAYER)
    flat(builder, INK, BLACK, light, x0, x1, top + 0.004, z0 + 0.04, z0)
end

function StageRampart.parapet(builder, run)
    local y, inset = run.y, MERLON.inset
    if run.side == "s" or run.side == "n" then
        local z1 = run.side == "s" and run.z + 1.02 or run.z + 0.04 + WALL.thick
        local z0 = z1 - WALL.thick
        curtain(builder, run.x, run.x1 + 1, z0, z1, y)
        for x = run.x, run.x1 do merlon(builder, x + inset, x + 1 - inset, z0, z1, y + WALL.high) end
    else
        local x0 = run.side == "w" and run.x or run.x + 1 - WALL.thick
        for z = run.z, run.z1 do curtain(builder, x0, x0 + WALL.thick, z, z + 1, y) end
        -- From north to south, so that the nearer block covers the farther.
        for z = run.z, run.z1 do merlon(builder, x0, x0 + WALL.thick, z + 0.2, z + 0.78, y + WALL.high) end
    end
end

-- The outline of an opening from its left foot over its arch to its right foot.
local function arch(middle, half, ground, high, grow)
    local spring = ground + math.max(0.2, high - half * TALL)
    local points = { { middle - half - grow, ground } }
    for step = 0, STONES do
        local angle = step * math.pi / STONES
        points[#points + 1] = { middle - math.cos(angle) * (half + grow), spring + math.sin(angle) * ((high - (spring - ground)) + grow) }
    end
    points[#points + 1] = { middle + half + grow, ground }
    return points
end

local function fill(builder, id, number, light, points, z)
    local corners = {}
    for index, point in ipairs(points) do corners[index] = { point[1], point[2], z } end
    painted(builder, id, number, light, corners)
end

-- An opening in a wall: a ring of wedge stones round a door, the dark, a grate or the sky beyond.
function StageRampart.portal(builder, portal)
    local middle, half = portal.x + portal.width / 2, portal.width / 2 - 0.06
    local ground, high, z = portal.y, portal.high, portal.z + 1.15
    local light = builder:light(middle, ground + 0.6, z + 0.4)
    local outer, middle_ring, inner = arch(middle, half, ground, high, 0.2), arch(middle, half, ground, high, 0.17), arch(middle, half, ground, high, 0)
    fill(builder, INK, BLACK, light, outer, z)
    for index = 1, #inner - 1 do
        local a, b, c, d = inner[index], inner[index + 1], middle_ring[index + 1], middle_ring[index]
        painted(builder, INK, index % 2 == 0 and WHITE or LIGHT, light, { { a[1], a[2], z + 0.02 }, { b[1], b[2], z + 0.02 }, { c[1], c[2], z + 0.02 }, { d[1], d[2], z + 0.02 } })
        painted(builder, INK, BLACK, light, { { b[1] - 0.012, b[2], z + 0.03 }, { b[1] + 0.012, b[2], z + 0.03 }, { c[1] + 0.012, c[2], z + 0.03 }, { c[1] - 0.012, c[2], z + 0.03 } })
    end
    -- Jambs of three blocks each.
    for _, side in ipairs({ -1, 1 }) do
        local tall = inner[2][2] - ground
        for stone = 1, 2 do
            local y, x = ground + stone * tall / 3, middle + side * half
            plate(builder, INK, BLACK, light, math.min(x, x + side * 0.17), y - 0.015, math.max(x, x + side * 0.17), y + 0.015, z + 0.03)
        end
    end
    local leaf = z + 0.035
    if portal.style == "sky" then
        fill(builder, 0xE4, LIGHT, { 0.9, 0.9, 0.9 }, inner, leaf)
        -- The far side of the arch, in shade.
        local depth = {}
        for index, point in ipairs(inner) do depth[index] = { point[1] - 0.14 * (point[1] < middle and 0 or 1), point[2] } end
        painted(builder, INK, DARK, light, { { middle + half, ground, leaf + 0.01 }, { middle + half, inner[#inner - 1][2], leaf + 0.01 },
            { middle + half - 0.2, inner[#inner - 1][2], leaf + 0.01 }, { middle + half - 0.2, ground, leaf + 0.01 } })
        return
    end
    fill(builder, INK, BLACK, { 0.45, 0.45, 0.5 }, inner, leaf)
    if portal.style == "door" then
        polygon(builder, builder.atlas.cutout_slots[DOOR], light, { { middle - half - 0.04, ground + 0.04, leaf + 0.02, 0, 1 }, { middle + half + 0.04, ground + 0.04, leaf + 0.02, 1, 1 },
            { middle + half + 0.04, ground + high + 0.02, leaf + 0.02, 1, 0 }, { middle - half - 0.04, ground + high + 0.02, leaf + 0.02, 0, 0 } })
        -- A worn step.
        plate(builder, INK, DARK, light, middle - half - 0.1, ground, middle + half + 0.1, ground + 0.1, z + 0.3)
        flat(builder, INK, WHITE, light, middle - half - 0.1, middle + half + 0.1, ground + 0.1, z + 0.3, z)
    elseif portal.style == "bars" then
        local bars = math.max(3, math.floor(portal.width * 4))
        for bar = 1, bars - 1 do
            local x = middle - half + bar * 2 * half / bars
            local up = ground + high - (high - (inner[2][2] - ground)) * (math.abs(x - middle) / half) ^ 2.4
            plate(builder, INK, DARK, light, x - 0.045, ground, x + 0.045, up, leaf + 0.02)
            plate(builder, INK, LIGHT, light, x - 0.045, ground, x - 0.015, up, leaf + 0.03)
        end
        plate(builder, INK, DARK, light, middle - half, ground + high * 0.45, middle + half, ground + high * 0.45 + 0.08, leaf + 0.035)
    elseif portal.sill then
        -- A balustrade along the edge of the dark.
        plate(builder, INK, DARK, light, middle - half, ground, middle + half, ground + 0.4, z + 0.1)
        bricks(builder, light, middle - half, middle + half, ground, ground + 0.4, z + 0.12)
        for x = portal.x + 1, portal.x + portal.width - 2 do merlon(builder, x + 0.1, x + 0.9, z - 0.2, z + 0.12, ground + 0.4) end
        flat(builder, INK, WHITE, light, middle - half, middle + half, ground + 0.41, z + 0.12, z - 0.1)
    end
end

-- A drain's mouth that pours: a dark arch, a stone lip on two corbels, and the sheet of water falling clear of the wall.
function StageRampart.outfall(builder, mouth)
    local x, sill, z = mouth.x, mouth.sill, mouth.z + mouth.mouth
    StageRampart.portal(builder, { x = x, z = mouth.z, width = 1, y = sill, high = 1.15, style = "dark" })
    local light = builder:light(x + 0.5, sill + 0.2, z + 0.2)
    for _, side in ipairs({ 0.04, 0.8 }) do
        plate(builder, INK, DARK, light, x + side, sill - 0.42, x + side + 0.16, sill - 0.1, z - 0.06)
        plate(builder, INK, BLACK, light, x + side, sill - 0.45, x + side + 0.16, sill - 0.42, z - 0.06)
    end
    plate(builder, INK, LIGHT, light, x - 0.06, sill - 0.12, x + 1.06, sill, z - 0.02)
    plate(builder, INK, BLACK, light, x - 0.06, sill - 0.15, x + 1.06, sill - 0.12, z - 0.02)
    for _, side in ipairs({ -0.06, 0.92 }) do
        plate(builder, INK, LIGHT, light, x + side, sill, x + side + 0.14, sill + 0.14, z)
        flat(builder, INK, WHITE, light, x + side, x + side + 0.14, sill + 0.14, z, mouth.z + 1.05)
    end
    local falls = builder.water_falls
    falls[#falls + 1] = { x = x, z0 = z, z1 = z, top = sill + 0.06, bottom = mouth.y }
end

-- Steps let into the floor, going east as FFA draws them. Down: a stone rim round a well whose steps sink into the dark.
-- Up: a flight that rises to the wall beside it.
function StageRampart.stairwell(builder, well)
    local x, y, z = well.x, well.y, well.z
    local light = builder:light(x + 0.5, y + 0.4, z + 0.8)
    if well.up then
        for step = 0, 5 do
            local x0, x1, up = x + 0.04 + step * 0.16, x + 0.2 + step * 0.16, y + 0.1 + step * 0.13
            local lit = scaled(light, 0.82 + 0.05 * step)
            plate(builder, INK, DARK, light, x0, y, x1, up, z + 0.95)
            plate(builder, INK, BLACK, light, x0, y, x0 + 0.025, up, z + 0.95 + LAYER)
            flat(builder, INK, step % 2 == 0 and WHITE or LIGHT, lit, x0, x1, up, z + 0.95, z + 0.05)
            flat(builder, INK, BLACK, light, x0, x0 + 0.03, up + 0.004, z + 0.95, z + 0.05)
        end
        return
    end
    flat(builder, INK, BLACK, light, x + 0.02, x + 0.98, y + 0.01, z + 0.98, z + 0.02)
    flat(builder, INK, WHITE, light, x + 0.05, x + 0.95, y + 0.02, z + 0.95, z + 0.05)
    flat(builder, INK, BLACK, { 0.3, 0.3, 0.35 }, x + 0.14, x + 0.86, y + 0.025, z + 0.86, z + 0.14)
    for step = 0, 4 do
        local x0 = x + 0.14 + step * 0.13
        flat(builder, INK, WHITE, scaled(light, 0.9 - step * 0.19), x0, x0 + 0.09, y + 0.03, z + 0.86 - step * 0.012, z + 0.14 + step * 0.035)
    end
end

function StageRampart.torch(builder, torch)
    local x, y, z = torch.x + 0.5, torch.y, torch.z + 1.16
    local light, bright = builder:light(x, y, z + 0.2), { 1, 1, 1 }
    painted(builder, INK, BLACK, light, { { x - 0.05, y - 0.42, z }, { x + 0.05, y - 0.42, z }, { x + 0.1, y, z + 0.16 }, { x - 0.1, y, z + 0.16 } })
    plate(builder, INK, DARK, light, x - 0.13, y - 0.05, x + 0.13, y + 0.06, z + 0.17)
    for layer, flame in ipairs({ { DARK, 0.17, 0.62 }, { LIGHT, 0.12, 0.44 }, { WHITE, 0.06, 0.26 } }) do
        local wide, high, front = flame[2], flame[3], z + 0.17 + layer * LAYER
        painted(builder, FIRE, flame[1], bright, { { x - wide * 0.6, y + 0.05, front, 0 }, { x + wide * 0.6, y + 0.05, front, 0 }, { x + wide, y + 0.05 + high * 0.35, front, 0.1 },
            { x + wide * 0.25, y + 0.05 + high * 0.75, front, 0.2 }, { x + 0.02, y + 0.05 + high, front, 0.35 }, { x - wide * 0.45, y + 0.05 + high * 0.65, front, 0.2 },
            { x - wide, y + 0.05 + high * 0.3, front, 0.1 } })
    end
end

-- A long banner from the wall's head, forked at its foot.
function StageRampart.banner(builder, banner)
    local x, top, z = banner.x + 0.5, banner.y - 0.35, banner.z + 1.2
    local light = builder:light(x, top - 1, z + 0.3)
    plate(builder, INK, BLACK, light, x - 0.46, top - 0.03, x + 0.46, top + 0.05, z + 0.05)
    for layer, number in ipairs({ BLACK, LIGHT, DARK }) do
        local wide, foot, front = ({ 0.37, 0.33, 0.24 })[layer], top - ({ 2.35, 2.3, 2.1 })[layer], z + layer * LAYER
        painted(builder, SLATE, number, light, { { x - wide, foot, front, 0.1 }, { x, foot + 0.28, front, 0.1 }, { x, top, front, 0 }, { x - wide, top, front, 0 } })
        painted(builder, SLATE, number, light, { { x, foot + 0.28, front, 0.1 }, { x + wide, foot, front, 0.1 }, { x + wide, top, front, 0 }, { x, top, front, 0 } })
    end
    painted(builder, SLATE, WHITE, light, { { x, top - 1.35, z + 0.05 }, { x + 0.14, top - 0.95, z + 0.05 }, { x, top - 0.55, z + 0.05 }, { x - 0.14, top - 0.95, z + 0.05 } })
end

-- A block of wall that stands on a walked cell until the story takes it away: FFA's merlon over its bricks.
function StageRampart.plug(builder, plant, vertices)
    local x, y, z, high = plant.x, plant.y, plant.z, 0.95
    local light = builder:light(x + 0.5, y + high + 0.1, z + 0.9)
    polygon(builder, BRICK, light, { { x, y, z + 1, 0, 1 }, { x + 1, y, z + 1, 1, 1 }, { x + 1, y + high, z + 1, 1, 0 }, { x, y + high, z + 1, 0, 0 } }, vertices)
    painted(builder, INK, BLACK, light, { { x, y + high, z + 1 }, { x + 1, y + high, z + 1 }, { x + 1, y + high, z }, { x, y + high, z } }, vertices)
    painted(builder, INK, LIGHT, light, { { x + 0.06, y + high + 0.01, z + 0.95 }, { x + 0.94, y + high + 0.01, z + 0.95 }, { x + 0.94, y + high + 0.01, z + 0.06 },
        { x + 0.06, y + high + 0.01, z + 0.06 } }, vertices)
    painted(builder, INK, WHITE, light, { { x + 0.12, y + high + 0.02, z + 0.8 }, { x + 0.84, y + high + 0.02, z + 0.8 }, { x + 0.84, y + high + 0.02, z + 0.12 },
        { x + 0.12, y + high + 0.02, z + 0.12 } }, vertices)
end

-- A landing of planks a story lays over the water.
function StageRampart.planks(builder, plant, vertices)
    local x, y, z = plant.x, plant.y + 0.1, plant.z
    for plank = 0, 3 do
        local light = scaled(builder:light(x + 0.5, y + 0.2, z + 0.8), 0.9 + 0.15 * chance(x + plank, z, 311))
        local x0, x1 = x + plank / 4 + 0.012, x + (plank + 1) / 4 - 0.012
        painted(builder, StageModels.PICTURES.wall, plank % 2, light, { { x0, y, z + 0.94 }, { x1, y, z + 0.94 }, { x1, y, z + 0.06 }, { x0, y, z + 0.06 } }, vertices)
        painted(builder, StageModels.PICTURES.wall, 3, light, { { x0, y - 0.14, z + 0.94 }, { x1, y - 0.14, z + 0.94 }, { x1, y, z + 0.94 }, { x0, y, z + 0.94 } }, vertices)
        for _, nail in ipairs({ 0.2, 0.8 }) do
            painted(builder, StageModels.PICTURES.wall, 3, light, { { x0 + 0.09, y + 0.004, z + nail + 0.03 }, { x0 + 0.13, y + 0.004, z + nail + 0.03 },
                { x0 + 0.13, y + 0.004, z + nail - 0.02 }, { x0 + 0.09, y + 0.004, z + nail - 0.02 } }, vertices)
        end
    end
end

-- Under the ground there is no sun: a cold dusk, darker in corners, and round each torch a warm pool.
local DUSK, WARM, REACH, HIGH = { 0.50, 0.53, 0.62 }, { 0.62, 0.46, 0.20 }, 5.2, 0.6

function StageRampart.gloom(builder, x, y, z)
    local glow, shade = 0, 1
    for _, torch in ipairs(builder.stage.torches) do
        local dx, dy, dz = x - torch.x - 0.5, (y - torch.y) * HIGH, z - torch.z - 1.6
        local away = math.sqrt(dx * dx + dy * dy + dz * dz) / REACH
        if away < 1 then glow = math.max(glow, (1 - away) ^ 1.3) end
    end
    for step = 0, 7 do
        local angle = step * math.pi / 4
        if builder:height(x + math.cos(angle) * 0.4, z + math.sin(angle) * 0.4) > y + 0.3 then shade = shade - 0.055 end
    end
    local light = {}
    for channel = 1, 3 do light[channel] = math.min(1, shade * (DUSK[channel] + WARM[channel] * glow)) end
    return light
end

return StageRampart
