-- What stands on the airship's deck and hangs over its side: masts with furled sails, the deckhouses, the rope ladder and
-- the anchor chain (records `mast`, `deckhouse` and `hung`).
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageRigging = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local WOOD, BOARD, DOOR = StageModels.PICTURES.wall, StageModels.PICTURES.roof, StageModels.PICTURES.door
local CLOTH, IRON, GLASS = 0x0E, 0x1F, 0x5A
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3
local HERO = Projection.UPRIGHT

local function plate(builder, id, number, light, x0, y0, x1, y1, z)
    painted(builder, id, number, light, { { x0, y0, z }, { x1, y0, z }, { x1, y1, z }, { x0, y1, z } })
end
local function lid(builder, id, number, light, x0, x1, y, back, front)
    painted(builder, id, number, light, { { x0, y, front }, { x1, y, front }, { x1, y, back }, { x0, y, back } })
end
-- A rope or a thin spar between two points of one upright plane.
local function line(builder, id, number, light, ax, ay, az, bx, by, bz, thick)
    local dx, dy = bx - ax, by - ay
    local length = math.sqrt(dx * dx + dy * dy)
    local nx, ny = -dy / length * thick, dx / length * thick
    painted(builder, id, number, light, { { ax - nx, ay - ny, az }, { bx - nx, by - ny, bz }, { bx + nx, by + ny, bz }, { ax + nx, ay + ny, az } })
end

-- A round timber standing up, drawn in strips from its lit west to its dark east, as FFA shades its masts.
local ROUND = { { -1, -0.86, BLACK }, { -0.86, -0.5, LIGHT }, { -0.5, -0.05, WHITE }, { -0.05, 0.45, LIGHT }, { 0.45, 0.86, DARK }, { 0.86, 1, BLACK } }
local function trunk(builder, x, z, foot, top, wide0, wide1)
    local pieces = math.ceil(top - foot)
    for piece = 0, pieces - 1 do
        local a, b = piece / pieces, (piece + 1) / pieces
        local y0, y1 = foot + (top - foot) * a, foot + (top - foot) * b
        local r0, r1 = wide0 + (wide1 - wide0) * a, wide0 + (wide1 - wide0) * b
        local light = scaled(builder:light(x, math.max(y0, foot + 0.4), z + 0.5), 0.95 + 0.08 * chance(x, piece, 231))
        for _, strip in ipairs(ROUND) do
            local out = 0.3 * (1 - math.max(math.abs(strip[1]), math.abs(strip[2])))
            painted(builder, WOOD, strip[3], light, { { x + strip[1] * r0, y0, z + out }, { x + strip[2] * r0, y0, z + out }, { x + strip[2] * r1, y1, z + out }, { x + strip[1] * r1, y1, z + out } })
        end
    end
end

-- An iron or rope band round a mast, bowed as it goes round.
local function band(builder, id, number, light, x, y, z, wide, high)
    for part = 0, 5 do
        local a, b = math.pi * part / 6, math.pi * (part + 1) / 6
        local ax, az, bx, bz = x - math.cos(a) * wide, z + math.sin(a) * wide * 0.9, x - math.cos(b) * wide, z + math.sin(b) * wide * 0.9
        painted(builder, id, number, scaled(light, 1.08 - 0.09 * part), { { ax, y, az }, { bx, y, bz }, { bx, y + high, bz }, { ax, y + high, az } })
    end
end

-- A yard with its sail rolled up on it: the bundle bulges between the gaskets that tie it.
local function yard(builder, x, y, z, half)
    local light = builder:light(x, y + 0.4, z + 0.8)
    local pieces = math.floor(half * 4)
    line(builder, WOOD, BLACK, light, x - half - 0.5, y + 0.3, z + 0.32, x + half + 0.5, y + 0.3, z + 0.32, 0.13)
    line(builder, WOOD, LIGHT, light, x - half - 0.48, y + 0.32, z + 0.33, x + half + 0.48, y + 0.32, z + 0.33, 0.08)
    for piece = 0, pieces - 1 do
        local a, b = piece / pieces, (piece + 1) / pieces
        local x0, x1 = x - half + 2 * half * a, x - half + 2 * half * b
        local slack = 0.3 + 0.08 * chance(piece, x + y, 232)
        local lit = scaled(light, 0.92 + 0.1 * chance(piece, y, 233))
        slack = slack * 1.7
        plate(builder, CLOTH, BLACK, lit, x0, y - slack - 0.04, x1, y + 0.14, z + 0.4)
        plate(builder, CLOTH, DARK, lit, x0, y - slack, x1, y - slack * 0.45, z + 0.42)
        plate(builder, CLOTH, LIGHT, lit, x0, y - slack * 0.5, x1, y - 0.02, z + 0.44)
        plate(builder, CLOTH, WHITE, lit, x0, y - 0.06, x1, y + 0.12, z + 0.42)
        lid(builder, CLOTH, WHITE, lit, x0, x1, y + 0.12, z + 0.1, z + 0.42)
        if piece % 2 == 0 then
            plate(builder, WOOD, DARK, light, x0 - 0.04, y - slack - 0.05, x0 + 0.05, y + 0.18, z + 0.46)
            plate(builder, WOOD, LIGHT, light, x0 - 0.02, y - slack - 0.16, x0 + 0.02, y - slack - 0.02, z + 0.46)
        end
    end
end

function StageRigging.mast(builder, mast)
    local x, z, foot, top = mast.x + 0.5, mast.z + 0.45, mast.y, mast.y + mast.high
    local light = builder:light(x, foot + 0.4, z + 0.8)
    trunk(builder, x, z, foot, top, 0.44, 0.24)
    -- The collar it is stepped in, wedges round it, and two bands.
    band(builder, WOOD, DARK, light, x, foot, z, 0.62, 0.2)
    band(builder, WOOD, WHITE, light, x, foot + 0.2, z, 0.6, 0.06)
    band(builder, IRON, DARK, light, x, foot + 0.62, z, 0.47, 0.14)
    for turn = 0, 4 do band(builder, CLOTH, turn % 2 == 0 and LIGHT or DARK, light, x, foot + 1.5 + turn * 0.09, z, 0.46, 0.09) end
    -- The sail struck from the lower yard lies rolled on the deck behind the mast, as far as the bulwark.
    for piece = 0, 11 do
        local z0, z1 = mast.z - 3.9 + piece * 0.34, mast.z - 3.9 + (piece + 1) * 0.34
        local lit = scaled(builder:light(x, foot + 0.5, z1 + 0.1), 0.94 + 0.1 * chance(piece, x, 234))
        for strip, look in ipairs({ { -0.5, -0.34, DARK, 0.2 }, { -0.34, 0.05, WHITE, 0.42 }, { 0.05, 0.32, LIGHT, 0.4 }, { 0.32, 0.5, DARK, 0.2 } }) do
            lid(builder, CLOTH, look[3], lit, x + look[1], x + look[2], foot + look[4], z0, z1)
        end
        if piece % 3 == 1 then lid(builder, WOOD, DARK, lit, x - 0.5, x + 0.5, foot + 0.45, z0 + 0.1, z0 + 0.18) end
    end
    if mast.yard > 0 then
        yard(builder, x, foot + mast.high * 0.55, z, mast.yard)
        yard(builder, x, foot + mast.high * 0.84, z, mast.yard * 0.66)
    end
    -- The top: a round platform on brackets, between the yards.
    local deck = foot + mast.high * 0.68
    local lit = builder:light(x, deck + 0.5, z + 0.9)
    local floor = {}
    for step = 0, 11 do
        local angle = step * math.pi / 6
        floor[#floor + 1] = { x + math.cos(angle) * 0.97, deck + 0.02, z + math.sin(angle) * 0.87 }
        local after = angle + math.pi / 6
        if step >= 6 then
            for _, look in ipairs({ { DARK, 0.5 }, { LIGHT, 0.56 } }) do
                painted(builder, WOOD, look[1], lit, { { x + math.cos(angle) * 0.96, deck + look[2], z + math.sin(angle) * 0.86 }, { x + math.cos(after) * 0.96, deck + look[2], z + math.sin(after) * 0.86 },
                    { x + math.cos(after) * 0.96, deck + look[2] + 0.09, z + math.sin(after) * 0.86 }, { x + math.cos(angle) * 0.96, deck + look[2] + 0.09, z + math.sin(angle) * 0.86 } })
            end
        end
    end
    painted(builder, WOOD, LIGHT, scaled(lit, 0.85), floor)
    band(builder, WOOD, DARK, lit, x, deck - 0.2, z, 0.95, 0.2)
    band(builder, WOOD, WHITE, lit, x, deck, z, 1.0, 0.1)
    for post = 0, 4 do
        local angle = math.pi * post / 4
        local px, pz = x - math.cos(angle) * 0.92, z + math.sin(angle) * 0.82
        plate(builder, WOOD, DARK, lit, px - 0.04, deck, px + 0.04, deck + 0.62, pz + 0.05)
    end
    band(builder, WOOD, LIGHT, lit, x, deck + 0.56, z, 0.96, 0.09)
    -- Shrouds from the top down to the northern rail, with ratlines.
    local rail = mast.z - 4.4
    for _, way in ipairs({ -1, 1 }) do
        for rope = 0, 2 do
            line(builder, WOOD, DARK, light, x + way * (1.5 + rope * 0.6), foot + 0.9, rail, x + way * 0.4, deck - 0.1, z - 0.3, 0.025)
        end
        for rung = 1, 9 do
            local part = rung / 10
            local y, at = foot + 0.9 + (deck - foot - 1) * part, rail + (z - 0.3 - rail) * part
            line(builder, WOOD, DARK, light, x + way * (1.5 + (0.4 - 1.5) * part), y, at, x + way * (2.7 + (0.4 - 2.7) * part), y, at, 0.02)
        end
    end
    -- Truck and pennant.
    band(builder, IRON, LIGHT, light, x, top, z, 0.27, 0.14)
    for part = 0, 5 do
        local a, b = part / 6, (part + 1) / 6
        local function wave(at) return 0.16 * math.sin(at * 7 + x) end
        painted(builder, BOARD, part % 2 == 0 and LIGHT or DARK, light, { { x + 0.1 + a * 2.6, top + 0.1 + wave(a) + a * 0.32, z + 0.1 }, { x + 0.1 + b * 2.6, top + 0.1 + wave(b) + b * 0.32, z + 0.1 },
            { x + 0.1 + b * 2.6, top + 0.8 + wave(b) - b * 0.32, z + 0.1 }, { x + 0.1 + a * 2.6, top + 0.8 + wave(a) - a * 0.32, z + 0.1 } })
    end
end

-- The deckhouse ------------------------------------------------------------------------------------

local HOUSE = { wall = 1.92, inset = 0.14, overhang = 0.14, thick = 0.14 }

function StageRigging.top() return HOUSE.wall + HOUSE.thick end

function StageRigging.roof_height(behind, house)
    if behind < HOUSE.inset or behind > house.depth - house.short then return nil end
    return HOUSE.wall
end

-- A skylight: a low glazed coaming with a ridge, its panes lit from below.
local function skylight(builder, light, x, y, z)
    lid(builder, WOOD, BLACK, light, x - 0.62, x + 0.62, y + 0.01, z - 0.5, z + 0.5)
    plate(builder, WOOD, DARK, light, x - 0.58, y, x + 0.58, y + 0.16, z + 0.46)
    for pane = 0, 2 do
        local x0 = x - 0.52 + pane * 0.36
        painted(builder, GLASS, pane == 1 and WHITE or LIGHT, { 1, 1, 1 }, { { x0, y + 0.17, z + 0.44 }, { x0 + 0.31, y + 0.17, z + 0.44 }, { x0 + 0.31, y + 0.42, z }, { x0, y + 0.42, z } })
        painted(builder, GLASS, DARK, light, { { x0, y + 0.42, z }, { x0 + 0.31, y + 0.42, z }, { x0 + 0.31, y + 0.17, z - 0.42 }, { x0, y + 0.17, z - 0.42 } })
    end
    line(builder, WOOD, WHITE, light, x - 0.58, y + 0.43, z + 0.02, x + 0.58, y + 0.43, z + 0.02, 0.04)
end

function StageRigging.deckhouse(builder, house)
    local x0, x1, front, back = house.x0 + 0.06, house.x1 + 0.94, house.z + 1 - HOUSE.inset, house.z + 1 - house.depth + house.short
    local ground = house.area.level
    local eave = ground + HOUSE.wall
    for x = house.x0, house.x1 do
        local left, right = math.max(x, x0), math.min(x + 1, x1)
        local light = builder:light(x + 0.5, ground + 0.8, front + 0.3)
        -- Upright planks, two to a cell, with a studded rail along head and foot.
        for half = 0, 1 do
            local a, b = left + (right - left) * half / 2, left + (right - left) * (half + 1) / 2
            plate(builder, BOARD, LIGHT, scaled(light, 0.92 + 0.14 * chance(x * 2 + half, house.z, 235)), a, ground, b, eave, front)
            plate(builder, BOARD, BLACK, light, b - 0.03, ground, b + 0.01, eave, front + 0.005)
        end
        plate(builder, BOARD, DARK, light, left, eave - 0.3, right, eave, front + 0.004)
        for _, y in ipairs({ ground + 0.02, eave - 0.34 }) do
            plate(builder, WOOD, BLACK, light, left, y, right, y + 0.24, front + 0.012)
            plate(builder, WOOD, LIGHT, light, left, y + 0.03, right, y + 0.21, front + 0.02)
            for _, stud in ipairs({ 0.2, 0.7 }) do plate(builder, IRON, BLACK, light, x + stud, y + 0.08, x + stud + 0.08, y + 0.17, front + 0.026) end
        end
        if x ~= house.door and (x - house.x0) % 2 == 1 and math.abs(x - (house.door or -9)) > 0 then
            -- A round scuttle in a brass ring.
            local function disc(id, number, lit, radius, out)
                local points = {}
                for step = 0, 9 do points[#points + 1] = { x + 0.5 + math.cos(step * math.pi / 5) * radius, ground + 0.98 + math.sin(step * math.pi / 5) * radius * 1.5, front + out } end
                painted(builder, id, number, lit, points)
            end
            disc(IRON, BLACK, light, 0.27, 0.03); disc(GLASS, DARK, light, 0.24, 0.035); disc(IRON, BLACK, light, 0.17, 0.04)
            disc(GLASS, LIGHT, { 1, 1, 1 }, 0.145, 0.045)
        end
    end
    if house.door then
        local x, z = house.door, front + 0.06
        local light = builder:light(x + 0.5, ground + 0.5, front + 0.5)
        plate(builder, WOOD, BLACK, light, x - 0.04, ground, x + 1.04, ground + HERO * 0.97 + 0.03, front + 0.04)
        polygon(builder, builder.atlas.cutout_slots[DOOR], light, { { x + 0.02, ground, z, 0, 1 }, { x + 0.98, ground, z, 1, 1 },
            { x + 0.98, ground + HERO * 0.95, z, 1, 0 }, { x + 0.02, ground + HERO * 0.95, z, 0, 0 } })
        lid(builder, WOOD, WHITE, light, x + 0.06, x + 0.94, ground + 0.07, front, front + 0.36)
        plate(builder, WOOD, DARK, light, x + 0.06, ground, x + 0.94, ground + 0.07, front + 0.36)
    end
    -- The roof: tarred boards from front to back in a proud frame, with battens crossed over each hatch.
    local over, y = HOUSE.overhang, eave + HOUSE.thick
    local left, right, near, far = x0 - over, x1 + over, front + over, back - over
    local boards = math.floor((right - left) * 3 + 0.5)
    for board = 0, boards - 1 do
        local a, b = left + (right - left) * board / boards, left + (right - left) * (board + 1) / boards
        local light = builder:light((a + b) / 2, y + 0.1, (near + far) / 2)
        lid(builder, BOARD, chance(board, x0, 236) > 0.35 and LIGHT or DARK, scaled(light, 0.86 + 0.14 * chance(board, x0, 237)), a, b, y, far, near)
        lid(builder, BOARD, BLACK, light, b - 0.025, b + 0.01, y + 0.003, far, near)
    end
    for x = math.floor(left), math.ceil(right) - 1 do
        local a, b = math.max(x, left), math.min(x + 1, right)
        local light = builder:light((a + b) / 2, y - 0.05, near + 0.2)
        plate(builder, WOOD, BLACK, light, a, y - HOUSE.thick - 0.03, b, y + 0.05, near + 0.01)
        plate(builder, WOOD, LIGHT, light, a, y - HOUSE.thick, b, y + 0.05, near + 0.02)
        for _, edge in ipairs({ near - 0.12, far }) do
            lid(builder, WOOD, WHITE, light, a, b, y + 0.05, edge, edge + 0.14)
            lid(builder, WOOD, DARK, light, a, b, y + 0.008, edge - 0.04, edge)
        end
    end
    local light = builder:light((left + right) / 2, y + 0.3, near)
    for _, x in ipairs({ left, right - 0.13 }) do lid(builder, WOOD, WHITE, light, x, x + 0.13, y + 0.05, far, near + 0.02) end
    local middle = (near + far) / 2
    local width = right - left
    local count = math.max(1, math.floor(width / 3.6))
    for index = 0, count - 1 do
        local x = left + width * (index + 0.5) / count
        if index % 2 == 0 then skylight(builder, light, x, y, middle)
        else
            -- A cargo hatch under crossed battens.
            lid(builder, WOOD, BLACK, light, x - 0.7, x + 0.7, y + 0.1, middle - 0.55, middle + 0.55)
            lid(builder, WOOD, LIGHT, light, x - 0.65, x + 0.65, y + 0.105, middle - 0.5, middle + 0.5)
            for _, way in ipairs({ -1, 1 }) do
                painted(builder, WOOD, WHITE, light, { { x - 0.62, y + 0.12, middle + way * 0.42 }, { x - 0.5, y + 0.12, middle + way * 0.5 }, { x + 0.62, y + 0.12, middle - way * 0.42 }, { x + 0.5, y + 0.12, middle - way * 0.5 } })
            end
            plate(builder, WOOD, DARK, light, x - 0.7, y, x + 0.7, y + 0.1, middle + 0.55)
        end
    end
end

-- Over the side ------------------------------------------------------------------------------------

function StageRigging.ladder(builder, climb)
    local x, z = climb.x + 0.5, climb.z + 1.16
    local top, bottom = climb.top.level + 0.95, climb.bottom.level + 0.05
    local pieces = math.ceil((top - bottom) * 2)
    local function sway(y) return 0.035 * math.sin(y * 1.3 + climb.x) end
    for piece = 0, pieces - 1 do
        local y1, y0 = top - (top - bottom) * piece / pieces, top - (top - bottom) * (piece + 1) / pieces
        local light = builder:light(x, math.min(y0, climb.top.level), z + 0.3)
        for _, rope in ipairs({ -0.32, 0.32 }) do
            line(builder, CLOTH, BLACK, light, x + rope + sway(y0), y0, z, x + rope + sway(y1), y1, z, 0.055)
            line(builder, CLOTH, LIGHT, light, x + rope + sway(y0), y0, z + 0.01, x + rope + sway(y1), y1, z + 0.01, 0.03)
        end
        if y0 < climb.top.level then
            local tilt = 0.05 * (chance(piece, climb.x, 238) - 0.5)
            line(builder, WOOD, BLACK, light, x - 0.42 + sway(y0), y0 + 0.1 - tilt, z + 0.02, x + 0.42 + sway(y0), y0 + 0.1 + tilt, z + 0.02, 0.1)
            line(builder, WOOD, WHITE, light, x - 0.4 + sway(y0), y0 + 0.12 - tilt, z + 0.03, x + 0.4 + sway(y0), y0 + 0.12 + tilt, z + 0.03, 0.06)
        end
    end
end

-- The anchor chain: great iron links, one seen broadside and the next edge on.
function StageRigging.chain(builder, climb)
    local x, z = climb.x + 0.5, climb.z + 1.2
    local top, bottom = climb.top.level + 0.5, climb.bottom.level + 0.35
    local long = 0.62
    local links = math.floor((top - bottom) / long + 0.5)
    for link = 0, links - 1 do
        local y = top - (link + 0.5) * long
        local light = builder:light(x, math.min(y, climb.top.level - 0.2), z + 0.3)
        if link % 2 == 0 then
            local function ring(number, radius, thick, out)
                for step = 0, 9 do
                    local a, b = step * math.pi / 5, (step + 1) * math.pi / 5
                    local function at(angle, reach) return { x + math.cos(angle) * reach * 0.72, y + math.sin(angle) * (reach + 0.13), z + out } end
                    painted(builder, IRON, number, math.sin(a) > -0.1 and light or scaled(light, 0.75), { at(a, radius), at(b, radius), at(b, radius - thick), at(a, radius - thick) })
                end
            end
            ring(BLACK, 0.4, 0.22, 0); ring(DARK, 0.37, 0.16, 0.01); ring(WHITE, 0.33, 0.06, 0.02)
        else
            plate(builder, IRON, BLACK, light, x - 0.12, y - 0.44, x + 0.12, y + 0.44, z + 0.04)
            plate(builder, IRON, LIGHT, light, x - 0.08, y - 0.4, x + 0.03, y + 0.4, z + 0.05)
            plate(builder, IRON, DARK, light, x + 0.03, y - 0.4, x + 0.08, y + 0.4, z + 0.05)
        end
    end
    -- The anchor's ring and stock, bitten into the ground.
    local ground, light = climb.bottom.level, builder:light(x, climb.bottom.level + 0.3, z + 0.4)
    plate(builder, IRON, BLACK, light, x - 0.12, ground, x + 0.12, ground + 0.5, z + 0.06)
    line(builder, IRON, BLACK, light, x - 0.55, ground + 0.2, z + 0.08, x + 0.55, ground + 0.2, z + 0.08, 0.1)
    line(builder, IRON, LIGHT, light, x - 0.52, ground + 0.22, z + 0.09, x + 0.52, ground + 0.22, z + 0.09, 0.05)
end

return StageRigging
