-- The airship's body (`hull`, `gallery` and `ports` records): a planked hull that rakes aft from its stem and tucks in to
-- its keel, the deck, the bulwark round it with its cap rail, and a slatted gallery hung along the side. The outline of
-- the deck is the stage file's; everything under the ship is the water it hangs over.
local StageModels = require("love.render.stage_models")

local StageShip = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local WOOD, BOARD = StageModels.PICTURES.wall, StageModels.PICTURES.roof
-- FFA's own strakes, on map $0E; a picture whose slot carries iron; one that carries gold.
local STRAKES, IRON, GOLD = 0x80 + 0x5C, 0x1F, 0x5A
local WHITE, LIGHT, DARK, BLACK = 0, 1, 2, 3

-- How far the side stands out at a depth under the deck: a slight swell at the wales, then in under the ship.
local SIDE = { { 0, 0 }, { 0.5, 0.05 }, { 1, 0.1 }, { 1.5, 0.12 }, { 2, 0.1 }, { 2.5, 0.07 }, { 3, 0.04 }, { 3.5, 0.02 }, { 4, 0 }, { 4.5, -0.02 },
    { 5, -0.05 }, { 5.5, -0.1 }, { 6, -0.2 }, { 6.4, -0.55 }, { 6.8, -1.1 }, { 7.1, -1.9 } }
-- Heavy timbers along the side: depth and height.
local WALES = { { 0.02, 0.2 }, { 1.35, 0.16 }, { 4.35, 0.14 } }
local BULWARK = { high = 0.82, thick = 0.3, cap = 0.13 }
local PLANKS = 4

-- Where a point of the deck's outline lies at a depth under it: the stem rakes aft, the stern a little forward.
local function raked(hull, x, depth)
    if x < hull.fore then return x + (hull.fore - x) / (hull.fore - hull.x0) * depth * hull.rake end
    if x > hull.aft then return x - (x - hull.aft) / (hull.x1 - hull.aft) * depth * hull.rake * 0.3 end
    return x
end

-- The outline's west and east ends along one row, nil off the deck.
function StageShip.across(hull, z)
    local west, east
    local points = hull.points
    for index, a in ipairs(points) do
        local b = points[index % #points + 1]
        if (a[2] - z) * (b[2] - z) <= 0 and a[2] ~= b[2] then
            local x = a[1] + (b[1] - a[1]) * (z - a[2]) / (b[2] - a[2])
            west, east = math.min(west or x, x), math.max(east or x, x)
        end
    end
    return west, east
end

-- One cell of the deck: long planks from bow to stern, their butts staggered, a trenail each side of a butt.
function StageShip.deck(builder, x, z, area)
    if area.level ~= builder.stage.hull.level then return end
    local hull, level = builder.stage.hull, area.level
    for plank = 0, PLANKS - 1 do
        local z0, z1 = z + plank / PLANKS, z + (plank + 1) / PLANKS
        local a0, a1 = StageShip.across(hull, z0)
        local b0, b1 = StageShip.across(hull, z1)
        local west, east = math.max(a0 or math.huge, b0 or math.huge, x), math.min(a1 or -math.huge, b1 or -math.huge, x + 1)
        if west < east then
            local strake = z * PLANKS + plank
            local light = builder:light((west + east) / 2, level, (z0 + z1) / 2)
            -- A plank is five cells long.
            local offset = strake * 2 % 5
            local board = math.floor((x + offset) / 5)
            local worn = chance(board, strake, 221)
            local lit = scaled(light, 0.84 + 0.2 * worn)
            painted(builder, WOOD, worn > 0.55 and WHITE or LIGHT, worn > 0.55 and scaled(lit, 0.86) or lit, { { west, level, z1 }, { east, level, z1 }, { east, level, z0 }, { west, level, z0 } })
            painted(builder, WOOD, DARK, light, { { west, level + 0.004, z1 }, { east, level + 0.004, z1 }, { east, level + 0.004, z1 - 0.035 }, { west, level + 0.004, z1 - 0.035 } })
            if (x + offset) % 5 == 0 and x >= west then
                painted(builder, WOOD, DARK, light, { { x, level + 0.004, z1 }, { x + 0.035, level + 0.004, z1 }, { x + 0.035, level + 0.004, z0 }, { x, level + 0.004, z0 } })
                for _, nail in ipairs({ -0.13, 0.13 }) do
                    if x + nail > west then
                        painted(builder, WOOD, BLACK, light, { { x + nail, level + 0.005, z0 + 0.14 }, { x + nail + 0.05, level + 0.005, z0 + 0.14 }, { x + nail + 0.05, level + 0.005, z0 + 0.08 }, { x + nail, level + 0.005, z0 + 0.08 } })
                    end
                end
            end
        end
    end
end

local function quad(builder, id, number, light, ax, ay, az, bx, by, bz, cx, cy, cz, dx, dy, dz)
    painted(builder, id, number, light, { { ax, ay, az }, { bx, by, bz }, { cx, cy, cz }, { dx, dy, dz } })
end

-- A piece of the outline: `a` to `b` going round the ship by the south, so that its outside is on the right hand of
-- the way from east to west. `na` and `nb` point out of the ship at its ends.
local function side(builder, piece)
    local hull, a, b = piece.hull, piece.a, piece.b
    local top = piece.y
    local function at(point, out, depth, off)
        return raked(hull, point[1], depth) + out[1] * off, top - depth, point[2] + out[2] * off
    end
    for course = 1, #SIDE - 1 do
        local d0, d1 = SIDE[course][1], SIDE[course + 1][1]
        local o0, o1 = SIDE[course][2], SIDE[course + 1][2]
        local x0, y0, z0 = at(a, piece.na, d1, o1)
        local x1, y1, z1 = at(b, piece.nb, d1, o1)
        local x2, y2, z2 = at(b, piece.nb, d0, o0)
        local x3, y3, z3 = at(a, piece.na, d0, o0)
        local light = scaled(builder:light((x0 + x1) / 2 + piece.na[1] * 0.4, y0, (z0 + z1) / 2 + math.max(0.3, piece.na[2] * 0.5)), 0.92 + 0.12 * chance(math.floor(a[1] / 3 + course * 0.37), course, 222))
        local v = d0 % 1
        local u0, u1 = a[1] % 1, a[1] % 1 + math.min(1 - a[1] % 1, math.abs(b[1] - a[1]))
        polygon(builder, STRAKES, light, { { x0, y0, z0, u0, v + (d1 - d0) * 0.98 }, { x1, y1, z1, u1, v + (d1 - d0) * 0.98 }, { x2, y2, z2, u1, v + 0.01 }, { x3, y3, z3, u0, v + 0.01 } })
    end
    for _, wale in ipairs(WALES) do
        local d0, d1 = wale[1], wale[1] + wale[2]
        local x0, y0, z0 = at(a, piece.na, d1, 0.2)
        local x1, y1, z1 = at(b, piece.nb, d1, 0.2)
        local x2, y2, z2 = at(b, piece.nb, d0, 0.2)
        local x3, y3, z3 = at(a, piece.na, d0, 0.2)
        local light = builder:light((x0 + x1) / 2, y0, (z0 + z1) / 2 + 0.4)
        quad(builder, WOOD, BLACK, light, x0, y0 - 0.03, z0, x1, y1 - 0.03, z1, x2, y2, z2, x3, y3, z3)
        quad(builder, WOOD, LIGHT, light, x0, y0, z0 + 0.01, x1, y1, z1 + 0.01, x2, y2, z2 + 0.01, x3, y3, z3 + 0.01)
        quad(builder, WOOD, WHITE, light, x3, y3, z3 + 0.01, x2, y2, z2 + 0.01, x2 - piece.nb[1] * 0.14, y2, z2 - piece.nb[2] * 0.14, x3 - piece.na[1] * 0.14, y3, z3 - piece.na[2] * 0.14)
    end
end

-- The bulwark along a piece of the outline: panels between timber heads outside or inside, whichever side is seen.
local function bulwark(builder, piece)
    local a, b, na, nb, y = piece.a, piece.b, piece.na, piece.nb, piece.y
    local south = na[2] + nb[2] > 0
    local inset = south and 0 or BULWARK.thick
    local top = y + BULWARK.high
    local function at(point, out, off) return point[1] - out[1] * off, point[2] - out[2] * off end
    local x0, z0 = at(a, na, inset)
    local x1, z1 = at(b, nb, inset)
    if x0 > x1 then x0, z0, x1, z1 = x1, z1, x0, z0 end
    local light = scaled(builder:light((x0 + x1) / 2, y + 0.4, (z0 + z1) / 2 + 0.3), 0.95 + 0.08 * chance(a[1], a[2], 223))
    quad(builder, BOARD, south and LIGHT or DARK, light, x0, y, z0, x1, y, z1, x1, top, z1, x0, top, z0)
    for rail = 0, 1 do
        local low = y + 0.2 + rail * 0.3
        quad(builder, BOARD, BLACK, light, x0, low, z0 + 0.01, x1, low, z1 + 0.01, x1, low + 0.05, z1 + 0.01, x0, low + 0.05, z0 + 0.01)
    end
    -- Two timber heads to a piece, each with an iron bolt.
    for _, along in ipairs({ 0.02, 0.52 }) do
        local w = math.min(0.4, 0.16 / math.max(0.2, math.abs(x1 - x0)))
        local ax, az = x0 + (x1 - x0) * along, z0 + (z1 - z0) * along
        local bx, bz = x0 + (x1 - x0) * (along + w), z0 + (z1 - z0) * (along + w)
        quad(builder, WOOD, BLACK, light, ax - 0.02, y, az + 0.03, bx + 0.02, y, bz + 0.03, bx + 0.02, top, bz + 0.03, ax - 0.02, top, az + 0.03)
        quad(builder, WOOD, LIGHT, light, ax, y, az + 0.04, bx, y, bz + 0.04, bx, top, bz + 0.04, ax, top, az + 0.04)
        local mx, mz = (ax + bx) / 2, (az + bz) / 2 + 0.05
        quad(builder, IRON, BLACK, light, mx - 0.03, y + 0.44, mz, mx + 0.03, y + 0.44, mz, mx + 0.03, y + 0.54, mz, mx - 0.03, y + 0.54, mz)
    end
    -- The cap rail: a broad plank with a dark edge, over both faces.
    local ox0, oz0 = at(a, na, -0.08)
    local ox1, oz1 = at(b, nb, -0.08)
    local ix0, iz0 = at(a, na, BULWARK.thick + 0.06)
    local ix1, iz1 = at(b, nb, BULWARK.thick + 0.06)
    local up = builder:light((ox0 + ox1) / 2, top + 0.2, (oz0 + oz1) / 2)
    quad(builder, WOOD, WHITE, scaled(up, 0.94 + 0.08 * chance(a[1], a[2], 224)), ox0, top + BULWARK.cap, oz0, ox1, top + BULWARK.cap, oz1, ix1, top + BULWARK.cap, iz1, ix0, top + BULWARK.cap, iz0)
    local fx0, fz0, fx1, fz1 = ox0, oz0, ox1, oz1
    if not south then fx0, fz0, fx1, fz1 = ix0, iz0, ix1, iz1 end
    quad(builder, WOOD, DARK, up, fx0, top, fz0, fx1, top, fz1, fx1, top + BULWARK.cap, fz1, fx0, top + BULWARK.cap, fz0)
    -- A seam where two planks of the rail are scarfed together, and its dark outer line.
    quad(builder, WOOD, DARK, up, ox0, top + BULWARK.cap + 0.004, oz0, ox0 + 0.04, top + BULWARK.cap + 0.004, oz0, ix0 + 0.04, top + BULWARK.cap + 0.004, iz0, ix0, top + BULWARK.cap + 0.004, iz0)
end

-- One piece of the ship's side with its bulwark; `open` where the rail is broken for a ladder.
function StageShip.shipside(builder, piece)
    if piece.na[2] + piece.nb[2] > 0 then side(builder, piece) end
    if not piece.open then return bulwark(builder, piece) end
    -- Posts beside the way over the side, and a worn sill.
    local x0, x1, y, z = math.min(piece.a[1], piece.b[1]), math.max(piece.a[1], piece.b[1]), piece.y, piece.a[2]
    local light = builder:light((x0 + x1) / 2, y + 0.5, z + 0.3)
    quad(builder, IRON, DARK, light, x0, y + 0.01, z + 0.02, x1, y + 0.01, z + 0.02, x1, y + 0.01, z - 0.22, x0, y + 0.01, z - 0.22)
    for _, x in ipairs({ x0, x1 }) do
        quad(builder, WOOD, BLACK, light, x - 0.1, y - 0.1, z + 0.1, x + 0.1, y - 0.1, z + 0.1, x + 0.1, y + 1.15, z + 0.1, x - 0.1, y + 1.15, z + 0.1)
        quad(builder, WOOD, LIGHT, light, x - 0.07, y - 0.1, z + 0.11, x + 0.07, y - 0.1, z + 0.11, x + 0.07, y + 1.13, z + 0.11, x - 0.07, y + 1.13, z + 0.11)
        quad(builder, WOOD, WHITE, light, x - 0.1, y + 1.15, z + 0.11, x + 0.1, y + 1.15, z + 0.11, x + 0.1, y + 1.15, z - 0.12, x - 0.1, y + 1.15, z - 0.12)
    end
end

-- The bow's ornament: a long spar reaching out over the stem, stayed by a chain, with a gilded bird's head under it.
function StageShip.bowsprit(builder, spar)
    local x, y, z = spar.x + 0.8, spar.y + 0.5, spar.z + 0.5
    local far, high = 6.2, 2.2
    local light = builder:light(x, y + 1, z + 0.5)
    local function spine(part) return x + 0.9 - far * part, y + high * part end
    for part = 0, 11 do
        local ax, ay = spine(part / 12)
        local bx, by = spine((part + 1) / 12)
        local wide = 0.26 - 0.14 * part / 12
        for _, strip in ipairs({ { -1, 1.05, BLACK, 0 }, { -0.85, -0.1, DARK, 0.01 }, { -0.1, 0.5, LIGHT, 0.01 }, { 0.5, 0.9, WHITE, 0.01 } }) do
            quad(builder, WOOD, strip[3], light, bx, by + strip[1] * wide, z + 0.12 + strip[4], ax, ay + strip[1] * wide, z + 0.12 + strip[4], ax, ay + strip[2] * wide, z + 0.12 + strip[4], bx, by + strip[2] * wide, z + 0.12 + strip[4])
        end
        if part % 4 == 3 then
            quad(builder, IRON, DARK, light, bx, by - wide - 0.02, z + 0.14, bx + 0.12, by - wide - 0.02, z + 0.14, bx + 0.12, by + wide + 0.02, z + 0.14, bx, by + wide + 0.02, z + 0.14)
        end
    end
    -- The bird: neck, head and hooked beak.
    local bx, by = x - 0.75, y - 0.35
    local function plate(number, points)
        local out = {}
        for index, point in ipairs(points) do out[index] = { bx + point[1], by + point[2], z + 0.3 + (point[3] or 0) } end
        painted(builder, GOLD, number, light, out)
    end
    plate(BLACK, { { 0.8, -1.35 }, { 0.95, 0.35 }, { 0.2, 0.62 }, { -0.55, 0.45 }, { -1.1, -0.25 }, { -0.5, -0.15 }, { -0.1, -0.35 } })
    plate(LIGHT, { { 0.72, -1.15, 0.01 }, { 0.86, 0.28, 0.01 }, { 0.2, 0.52, 0.01 }, { -0.48, 0.36, 0.01 }, { -0.92, -0.14, 0.01 }, { -0.45, -0.06, 0.01 }, { 0, -0.28, 0.01 } })
    plate(DARK, { { 0.72, -1.15, 0.02 }, { 0.8, -0.3, 0.02 }, { 0.3, -0.2, 0.02 }, { 0.05, -0.3, 0.02 } })
    plate(WHITE, { { 0.6, 0.12, 0.02 }, { 0.2, 0.44, 0.02 }, { -0.35, 0.32, 0.02 }, { 0.1, 0.18, 0.02 } })
    plate(BLACK, { { -0.22, 0.1, 0.03 }, { -0.08, 0.1, 0.03 }, { -0.08, 0.24, 0.03 }, { -0.22, 0.24, 0.03 } })
end

-- The stern's great lantern on its iron arm.
function StageShip.lantern(builder, lantern)
    local x, y, z = lantern.x + 0.6, lantern.y + 0.8, lantern.z + 0.5
    local light = builder:light(x, y + 1, z + 0.4)
    quad(builder, IRON, BLACK, light, x - 0.06, y, z, x + 0.06, y, z, x + 0.06, y + 0.9, z, x - 0.06, y + 0.9, z)
    local full = { 1, 1, 1 }
    quad(builder, IRON, BLACK, light, x - 0.36, y + 0.8, z + 0.02, x + 0.36, y + 0.8, z + 0.02, x + 0.36, y + 1.9, z + 0.02, x - 0.36, y + 1.9, z + 0.02)
    for pane = -1, 1 do
        quad(builder, GOLD, pane == 0 and WHITE or LIGHT, full, x + pane * 0.22 - 0.09, y + 0.88, z + 0.03, x + pane * 0.22 + 0.09, y + 0.88, z + 0.03, x + pane * 0.22 + 0.09, y + 1.78, z + 0.03, x + pane * 0.22 - 0.09, y + 1.78, z + 0.03)
    end
    painted(builder, IRON, DARK, light, { { x - 0.44, y + 1.88, z + 0.04 }, { x + 0.44, y + 1.88, z + 0.04 }, { x, y + 2.5, z + 0.04 } })
    painted(builder, IRON, LIGHT, light, { { x - 0.3, y + 1.94, z + 0.05 }, { x, y + 1.94, z + 0.05 }, { x, y + 2.36, z + 0.05 } })
end

-- A cell of the gallery: slats laid from the hull outward with light between them, on a beam and a bracket.
local SLATS = 5
function StageShip.gallery(builder, gallery)
    local x, y, z = gallery.x, gallery.y, gallery.z
    local light = builder:light(x + 0.5, y + 0.1, z + 0.7)
    quad(builder, WOOD, BLACK, scaled(light, 0.6), x, y - 0.03, z + 0.98, x + 1, y - 0.03, z + 0.98, x + 1, y - 0.03, z - 0.35, x, y - 0.03, z - 0.35)
    for slat = 0, SLATS - 1 do
        local x0 = x + (slat + 0.12) / SLATS
        local x1 = x0 + 0.76 / SLATS
        local number = chance(x * SLATS + slat, z, 225) > 0.4 and LIGHT or WHITE
        quad(builder, WOOD, number, scaled(light, 0.86 + 0.16 * chance(x + slat, z, 226)), x0, y, z + 0.96, x1, y, z + 0.96, x1, y, z - 0.35, x0, y, z - 0.35)
    end
    quad(builder, WOOD, BLACK, light, x, y - 0.24, z + 0.97, x + 1, y - 0.24, z + 0.97, x + 1, y - 0.02, z + 0.97, x, y - 0.02, z + 0.97)
    quad(builder, WOOD, DARK, light, x, y - 0.2, z + 0.98, x + 1, y - 0.2, z + 0.98, x + 1, y - 0.05, z + 0.98, x, y - 0.05, z + 0.98)
    if (x - gallery.x0) % 3 == 0 or x == gallery.gallery_end then
        local at = x == gallery.gallery_end and x + 0.9 or x + 0.1
        local shade = builder:light(at, y - 0.6, z + 0.6)
        quad(builder, WOOD, BLACK, shade, at - 0.09, y - 1.25, z + 0.1, at + 0.09, y - 1.25, z + 0.1, at + 0.09, y - 0.2, z + 0.94, at - 0.09, y - 0.2, z + 0.94)
        quad(builder, WOOD, LIGHT, shade, at - 0.05, y - 1.2, z + 0.12, at + 0.05, y - 1.2, z + 0.12, at + 0.05, y - 0.22, z + 0.96, at - 0.05, y - 0.22, z + 0.96)
        -- A stanchion for the hand rope.
        quad(builder, IRON, BLACK, light, at - 0.035, y, z + 0.93, at + 0.035, y, z + 0.93, at + 0.035, y + 0.55, z + 0.93, at - 0.035, y + 0.55, z + 0.93)
    end
    local function sag(along) return y + 0.52 - 0.16 * math.sin(((x + along - gallery.x0) % 3) / 3 * math.pi) end
    for part = 0, 2 do
        local a, b = part / 3, (part + 1) / 3 - 0.0001
        quad(builder, WOOD, WHITE, light, x + a, sag(a) - 0.03, z + 0.95, x + b, sag(b) - 0.03, z + 0.95, x + b, sag(b) + 0.02, z + 0.95, x + a, sag(a) + 0.02, z + 0.95)
    end
end

-- A square port in the ship's side, its lid triced up over it and the hold dark behind.
function StageShip.port(builder, port)
    local x, y, z = port.x, port.y, port.z + 1.13
    local light = builder:light(x + 0.5, y + 0.6, z + 0.4)
    quad(builder, WOOD, BLACK, light, x + 0.04, y + 0.12, z, x + 0.96, y + 0.12, z, x + 0.96, y + 1.42, z, x + 0.04, y + 1.42, z)
    quad(builder, WOOD, LIGHT, light, x + 0.07, y + 0.15, z + 0.01, x + 0.93, y + 0.15, z + 0.01, x + 0.93, y + 1.39, z + 0.01, x + 0.07, y + 1.39, z + 0.01)
    quad(builder, BOARD, BLACK, { 0.12, 0.12, 0.16 }, x + 0.17, y + 0.26, z + 0.02, x + 0.83, y + 0.26, z + 0.02, x + 0.83, y + 1.3, z + 0.02, x + 0.17, y + 1.3, z + 0.02)
    quad(builder, WOOD, DARK, light, x + 0.02, y + 0.12, z + 0.1, x + 0.98, y + 0.12, z + 0.1, x + 0.98, y + 0.2, z + 0.02, x + 0.02, y + 0.2, z + 0.02)
    -- The lid leans out toward the camera.
    quad(builder, BOARD, BLACK, light, x + 0.08, y + 1.44, z + 0.22, x + 0.92, y + 1.44, z + 0.22, x + 0.92, y + 1.98, z, x + 0.08, y + 1.98, z)
    quad(builder, BOARD, LIGHT, light, x + 0.12, y + 1.49, z + 0.23, x + 0.88, y + 1.49, z + 0.23, x + 0.88, y + 1.96, z + 0.02, x + 0.12, y + 1.96, z + 0.02)
    for _, at in ipairs({ 0.26, 0.7 }) do
        quad(builder, IRON, DARK, light, x + at, y + 1.5, z + 0.24, x + at + 0.07, y + 1.5, z + 0.24, x + at + 0.07, y + 1.97, z + 0.03, x + at, y + 1.97, z + 0.03)
    end
end

-- The helm: a spoked wheel on its pedestal, facing the bow's way along the deck.
function StageShip.helm(builder, helm)
    local x, y, z = helm.x + 0.5, helm.y, helm.z + 0.6
    local light = builder:light(x, y + 0.9, z + 0.5)
    quad(builder, WOOD, BLACK, light, x - 0.2, y, z, x + 0.2, y, z, x + 0.14, y + 1.2, z, x - 0.14, y + 1.2, z)
    quad(builder, WOOD, LIGHT, light, x - 0.16, y, z + 0.01, x + 0.1, y, z + 0.01, x + 0.06, y + 1.2, z + 0.01, x - 0.1, y + 1.2, z + 0.01)
    local middle = y + 1.25
    local function at(angle, reach, out) return { x + math.cos(angle) * reach, middle + math.sin(angle) * reach * 1.5, z + out } end
    for spoke = 0, 7 do
        local angle = spoke * math.pi / 4
        painted(builder, WOOD, BLACK, light, { at(angle - 0.09, 0.62, 0.05), at(angle + 0.09, 0.62, 0.05), at(angle + 0.5, 0.1, 0.05), at(angle - 0.5, 0.1, 0.05) })
    end
    for step = 0, 11 do
        local a, b = step * math.pi / 6, (step + 1) * math.pi / 6
        painted(builder, WOOD, BLACK, light, { at(a, 0.5, 0.06), at(b, 0.5, 0.06), at(b, 0.32, 0.06), at(a, 0.32, 0.06) })
        painted(builder, WOOD, WHITE, light, { at(a, 0.47, 0.07), at(b, 0.47, 0.07), at(b, 0.36, 0.07), at(a, 0.36, 0.07) })
    end
    painted(builder, GOLD, LIGHT, light, { at(0, 0.1, 0.08), at(math.pi / 2, 0.1, 0.08), at(math.pi, 0.1, 0.08), at(-math.pi / 2, 0.1, 0.08) })
end

-- A hatch in the deck under a wooden grating, which is walked over.
function StageShip.grating(builder, hatch)
    local x, y, z = hatch.x, hatch.y + 0.008, hatch.z
    local light = builder:light(x + 0.5, y, z + 0.5)
    local function strip(number, x0, x1, z0, z1, over, lit) quad(builder, WOOD, number, lit or light, x0, y + over, z1, x1, y + over, z1, x1, y + over, z0, x0, y + over, z0) end
    strip(WHITE, x + 0.02, x + 0.98, z + 0.02, z + 0.98, 0)
    strip(BLACK, x + 0.1, x + 0.9, z + 0.1, z + 0.9, 0.002, scaled(light, 0.5))
    for bar = 0, 4 do
        local at = 0.13 + bar * 0.165
        strip(DARK, x + at, x + at + 0.08, z + 0.1, z + 0.9, 0.004)
        strip(LIGHT, x + 0.1, x + 0.9, z + at, z + at + 0.08, 0.006)
    end
end

-- A rope coiled down flat on the deck.
function StageShip.coil(builder, coil)
    local x, y, z = coil.x + 0.5, coil.y + 0.01, coil.z + 0.5
    local light = builder:light(x, y, z)
    for turn = 0, 3 do
        local reach = 0.4 - turn * 0.085
        for layer, number in ipairs({ BLACK, turn % 2 == 0 and WHITE or LIGHT }) do
            local points = {}
            for step = 0, 11 do points[#points + 1] = { x + math.cos(step * math.pi / 6) * (reach - layer * 0.02 + 0.02), y + turn * 0.03 + layer * 0.004, z + math.sin(step * math.pi / 6) * (reach - layer * 0.02 + 0.02) } end
            painted(builder, WOOD, number, light, points)
        end
    end
end

return StageShip
