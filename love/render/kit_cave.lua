-- The things only FFA's caves and mines have, each modelled as what it is (see love/render/kit_things.lua).
local Paint = require("love.render.kit_paint")

local Cave = {}

local LAYER, chance, scaled, plate, lie, box, polygon = Paint.LAYER, Paint.chance, Paint.scaled, Paint.plate, Paint.lie, Paint.box, Paint.polygon
local disc, bar = Paint.disc, Paint.bar

function Cave.boulder(self, x, z)
    Paint.boulder(self, "wall", x + 0.5, 0, z + 0.55, 0.44, 0.82, x * 3 + z, { 2, 1, 0 })
    Paint.boulder(self, "wall", x + 0.16, 0, z + 0.86, 0.13, 0.18, x + z * 5, { 2, 1, 0 })
end

-- A heap that a tool breaks: many lumps, one on another, with cracks running through them.
function Cave.rockpile(self, x, z)
    for index, at in ipairs({ { 0.26, 0.4, 0.26, 0.5 }, { 0.74, 0.42, 0.27, 0.55 }, { 0.5, 0.36, 0.24, 0.85 }, { 0.3, 0.76, 0.22, 0.34 }, { 0.7, 0.8, 0.23, 0.36 } }) do
        Paint.boulder(self, "wall", x + at[1], 0, z + at[2], at[3], at[4], x * 7 + z + index, { 2, 1, 0 })
    end
end

function Cave.stalagmite(self, x, z)
    local seed = x * 5 + z
    for index, at in ipairs({ { 0.38, 0.5, 0.24, 1.05 }, { 0.72, 0.62, 0.18, 0.66 }, { 0.2, 0.82, 0.13, 0.36 }, { 0.58, 0.86, 0.1, 0.26 } }) do
        local high = at[4] * (0.88 + 0.24 * chance(seed, index, 201))
        Paint.turned(self, "wall", x + at[1], 0, z + at[2], { { at[3], 0, 2 }, { at[3] * 0.72, high * 0.24, 1 }, { at[3] * 0.42, high * 0.62, 0 }, { 0.004, high } }, 9)
    end
end

-- Curved fangs of stone, as of some buried jaw.
function Cave.fang(self, x, z)
    for index, at in ipairs({ { 0.36, 0.56, 0.17, 0.95, 0.16 }, { 0.7, 0.7, 0.14, 0.62, 0.12 } }) do
        local cx, cz, light = x + at[1], z + at[2], self:light(x + at[1], 0.5, z + at[2] + 0.3)
        local last_x, last_wide, last_y = cx, at[3], 0
        for part = 1, 5 do
            local up = part / 5
            local nx, wide, y = cx + at[5] * up * up * 2.2 - at[5] * up, at[3] * (1 - up) ^ 0.8, at[4] * up
            polygon(self, "bone", 2, light, { { last_x - last_wide, last_y, cz }, { last_x + last_wide, last_y, cz }, { nx + wide + 0.003, y, cz }, { nx - wide - 0.003, y, cz } })
            polygon(self, "bone", 0, light, { { last_x - last_wide * 0.8, last_y, cz + LAYER }, { last_x + last_wide * 0.1, last_y, cz + LAYER }, { nx + wide * 0.1 + 0.002, y, cz + LAYER }, { nx - wide * 0.8 - 0.002, y, cz + LAYER } })
            last_x, last_wide, last_y = nx, wide, y
        end
        disc(self, "bone", 3, light, cx, LAYER * index, cz + 0.02, at[3] * 1.25, 10, 0.1)
    end
end

function Cave.pebbles(self, x, z)
    for index, at in ipairs({ { 0.36, 0.3, 0.17 }, { 0.7, 0.56, 0.14 }, { 0.3, 0.7, 0.12 }, { 0.66, 0.86, 0.09 } }) do
        Paint.boulder(self, "wall", x + at[1], 0, z + at[2], at[3], at[3] * 0.6, x + z * 3 + index, { 2, 1, 0 })
    end
end

-- A skull and what is left with it.
function Cave.bones(self, x, z)
    local light = self:light(x + 0.5, 0.1, z + 0.6)
    for index, at in ipairs({ { 0.14, 0.3, 0.6, 0.72 }, { 0.2, 0.84, 0.8, 0.5 }, { 0.5, 0.92, 0.9, 0.8 } }) do
        local y = LAYER * index * 3
        bar(self, "bone", 3, light, x + at[1], y, z + at[2], x + at[3], y, z + at[4], 0.12, true)
        bar(self, "bone", 0, light, x + at[1], y + LAYER, z + at[2], x + at[3], y + LAYER, z + at[4], 0.065, true)
        for _, tip in ipairs({ { at[1], at[2] }, { at[3], at[4] } }) do
            disc(self, "bone", 3, light, x + tip[1], y + LAYER, z + tip[2], 0.09, 8); disc(self, "bone", 0, light, x + tip[1], y + LAYER * 2, z + tip[2], 0.06, 8)
        end
    end
    local cx, cz = x + 0.64, z + 0.4
    Paint.skull(self, cx, 0.02, cz, 0.21, light)
end

-- Dry grass or matted fern on the floor, thick and leaning.
function Cave.straw(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    lie(self, "leaf", 2, light, x, x + 1, z, z + 1, LAYER * 2)
    for row = 0, 5 do
        for blade = 0, 7 do
            local cx, cz = x + (blade + 0.5 * (row % 2)) / 8 + 0.03, z + (row + 0.9) / 6
            local high, lean = 0.16 + 0.13 * chance(x * 8 + blade, z * 6 + row, 211), (chance(x * 8 + blade, z * 6 + row, 212) - 0.35) * 0.18
            local shade = chance(blade + x, row + z, 213) > 0.4 and 1 or 0
            polygon(self, "leaf", shade, light, { { cx - 0.05, 0.02, cz }, { cx + 0.05, 0.02, cz }, { cx + lean, high, cz - 0.02, 0.4 } })
        end
    end
end

function Cave.mud(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    lie(self, "earth", 3, light, x, x + 1, z, z + 1, 0)
    for clod = 0, 5 do
        local cx, cz = x + 0.2 + (clod % 3) * 0.3, z + 0.27 + math.floor(clod / 3) * 0.5
        disc(self, "earth", 2, light, cx + 0.05 * chance(x, clod, 221), LAYER, cz, 0.14 + 0.04 * chance(z, clod, 222), 6, 0.2)
        disc(self, "earth", 1, light, cx + 0.05 * chance(x, clod, 221) - 0.02, LAYER * 2, cz - 0.03, 0.08, 6, 0.12)
    end
end

-- Molten rock a little under the floor, crusted dark, with bright cracks and blisters.
function Cave.lava(self, x, z, cell_x, cell_z)
    local bright, deep = { 1, 1, 1 }, -0.12
    lie(self, "fire", 2, bright, x, x + 1, z, z + 1, deep)
    if self:kind(cell_x, cell_z - 1) ~= "lava" then plate(self, "wall", 2, { 1, 0.72, 0.5 }, x, deep, x + 1, 0, z) end
    for crust = 0, 4 do
        local cx, cz = x + 0.12 + 0.76 * chance(x, z + crust, 231), z + 0.12 + 0.76 * chance(z, x + crust, 232)
        disc(self, "fire", 3, bright, cx, deep + LAYER * (1 + crust % 2), cz, 0.1 + 0.12 * chance(x + z, crust, 233), 7, 0.08 + 0.07 * chance(x, crust, 234))
    end
    for blister = 0, 2 do
        local cx, cz = x + 0.15 + 0.7 * chance(x + blister, z, 235), z + 0.15 + 0.7 * chance(z + blister, x, 236)
        disc(self, "fire", 1, bright, cx, deep + LAYER * 3, cz, 0.07, 8); disc(self, "fire", 0, bright, cx - 0.01, deep + LAYER * 4, cz - 0.01, 0.035, 6)
    end
    bar(self, "fire", 1, bright, x, deep + LAYER * 3, z + chance(x, z, 237), x + 1, deep + LAYER * 3, z + chance(x + 1, z, 237), 0.045, true)
end

function Cave.ice(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    lie(self, "glass", 1, light, x, x + 1, z, z + 1, LAYER)
    lie(self, "glass", 0, light, x, x + 1, z, z + 0.94, LAYER * 2)
    for streak = 0, 2 do
        local a = x + 0.08 + 0.55 * chance(x + streak, z, 241)
        local c = z + 0.35 + 0.5 * chance(x, z + streak, 242)
        bar(self, "glass", 1, light, a, LAYER * 3, c, a + 0.3, LAYER * 3, c - 0.27, 0.045, true)
    end
    if chance(x, z, 243) > 0.7 then bar(self, "glass", 2, light, x + 0.2, LAYER * 3, z + 0.1, x + 0.75, LAYER * 3, z + 0.62, 0.02, true) end
end

-- A horned idol with fire in its bowl.
function Cave.idol_top() end
function Cave.idol(self, x, z)
    local cx, cz = x + 0.5, z + 0.3
    box(self, "trim", x + 0.06, x + 0.94, 0, 0.2, z - 0.3, z + 0.94, 1, 2)
    Paint.turned(self, "wall", cx, 0.2, cz, { { 0.36, 0, 2 }, { 0.4, 0.3, 2 }, { 0.36, 0.72, 1 }, { 0.26, 0.92 } }, 12)
    Paint.ball(self, "wall", cx, 0.92, cz, 0.3, { 2, 2, 1, 0 }, 14)
    local light = self:light(cx, 1, z + 1)
    for _, side in ipairs({ -1, 1 }) do
        local last = { cx + side * 0.2, 1.36, 0.1 }
        for part = 1, 4 do
            local angle = part * 0.42
            local point = { cx + side * (0.2 + math.sin(angle) * 0.3), 1.36 + (1 - math.cos(angle)) * 0.55 + part * 0.06, 0.1 * (1 - part / 4.2) }
            bar(self, "bone", 3, light, last[1], last[2], cz + 0.1, point[1], point[2], cz + 0.1, last[3] * 2); bar(self, "bone", 0, light, last[1], last[2], cz + 0.11, point[1], point[2], cz + 0.11, last[3])
            last = point
        end
        Paint.round(self, "fire", 1, { 1, 1, 1 }, cx + side * 0.11, 1.24, cz + 0.31, 0.05, 6)
        Paint.ball(self, "wall", cx + side * 0.33, 0.3, cz + 0.24, 0.13, { 2, 1, 1 }, 10)
    end
    for tooth = -2, 2 do polygon(self, "bone", 0, light, { { cx + tooth * 0.06 - 0.028, 1.1, cz + 0.33 }, { cx + tooth * 0.06, 1.01, cz + 0.33 }, { cx + tooth * 0.06 + 0.028, 1.1, cz + 0.33 } }) end
    Paint.turned(self, "iron", cx, 0.2, z + 0.7, { { 0.1, 0, 2 }, { 0.24, 0.16, 1 }, { 0.24, 0.2 } }, 12)
    Paint.flame(self, cx, 0.4, z + 0.74, 0.62)
end

-- A switch for the rails: a lever in its slotted box, leaning one way or the other.
function Cave.lever(self, x, z, cell_x, cell_z)
    local lean = self:tile(cell_x, cell_z) == 0x73 and 1 or -1
    local cx, cz = x + 0.5, z + 0.62
    box(self, "iron", x + 0.16, x + 0.84, 0, 0.2, cz - 0.2, cz + 0.22, 1, 2)
    local light = self:light(cx, 0.6, cz + 0.4)
    bar(self, "iron", 3, light, cx, 0.16, cz + 0.05, cx + lean * 0.32, 0.86, cz + 0.05, 0.13); bar(self, "iron", 0, light, cx, 0.2, cz + 0.06, cx + lean * 0.32, 0.86, cz + 0.06, 0.055)
    Paint.ball(self, "cloth", cx + lean * 0.33, 0.8, cz + 0.05, 0.12, { 2, 1, 0 }, 12)
end

-- Rails on their sleepers. FFA's picture says which sides a cell's track runs to: its rails are the lightest pixels there.
local function runs(self, tile)
    local pixels = self.metatiles[tile + 1]
    local function bright(first, step) local count = 0; for index = 4, 11 do if pixels[first + index * step + 1] == 0 then count = count + 1 end end return count >= 2 end
    return { north = bright(0, 1), south = bright(240, 1), west = bright(0, 16), east = bright(15, 16) }
end
local GAUGE = 0.2
function Cave.rail(self, x, z, cell_x, cell_z)
    local to = runs(self, self:tile(cell_x, cell_z))
    local light, y = self:light(x + 0.5, 0.05, z + 0.5), LAYER * 3
    local function strip(role, shade, points, lift, thick)
        for index = 1, #points - 1 do
            local a, b = points[index], points[index + 1]
            bar(self, role, shade, light, x + a[1], y + lift, z + a[2], x + b[1], y + lift, z + b[2], thick, true)
        end
    end
    local function track(points)
        -- Sleepers first, then the two rails either side of the middle line.
        for index = 1, #points - 1 do
            local a, b = points[index], points[index + 1]
            local dx, dz = b[1] - a[1], b[2] - a[2]
            local length = math.sqrt(dx * dx + dz * dz)
            local nx, nz = -dz / length, dx / length
            local count = math.max(1, math.floor(length * 4 + 0.5))
            for tie = 0, count - 1 do
                local mx, mz = a[1] + dx * (tie + 0.5) / count, a[2] + dz * (tie + 0.5) / count
                strip("wood", 3, { { mx - nx * 0.36, mz - nz * 0.36 }, { mx + nx * 0.36, mz + nz * 0.36 } }, 0, 0.13)
                strip("wood", 1, { { mx - nx * 0.33, mz - nz * 0.33 }, { mx + nx * 0.33, mz + nz * 0.33 } }, LAYER, 0.075)
            end
            for _, side in ipairs({ -GAUGE, GAUGE }) do
                local rail = { { a[1] + nx * side, a[2] + nz * side }, { b[1] + nx * side, b[2] + nz * side } }
                strip("iron", 3, rail, LAYER * 3, 0.1); strip("iron", 0, rail, LAYER * 4, 0.045)
            end
        end
    end
    local function bend(ex, ez)
        local points = {}
        for step = 0, 5 do
            local angle = step / 5 * math.pi / 2
            points[#points + 1] = { ex + (0.5 - ex) * 2 * 0.5 * math.cos(angle), ez + (0.5 - ez) * 2 * 0.5 * math.sin(angle) }
        end
        track(points)
    end
    local across, down = to.west and to.east, to.north and to.south
    if across then track({ { 0, 0.5 }, { 1, 0.5 } }) end
    if down then track({ { 0.5, 0 }, { 0.5, 1 } }) end
    if not across or not down then
        if to.north and to.west and not (across or down) then bend(0, 0) elseif to.north and to.east and not (across or down) then bend(1, 0)
        elseif to.south and to.west and not (across or down) then bend(0, 1) elseif to.south and to.east and not (across or down) then bend(1, 1)
        elseif across and to.north then track({ { 0.5, 0 }, { 0.5, 0.5 } }) elseif across and to.south then track({ { 0.5, 0.5 }, { 0.5, 1 } })
        elseif down and to.west then track({ { 0, 0.5 }, { 0.5, 0.5 } }) elseif down and to.east then track({ { 0.5, 0.5 }, { 1, 0.5 } })
        elseif not across and not down then track((to.north or to.south) and { { 0.5, 0 }, { 0.5, 1 } } or { { 0, 0.5 }, { 1, 0.5 } }) end
    end
end

-- Bridges of planks on ropes over the dark or the water below: `across` runs west to east.
local function bridge(self, x, z, cell_x, cell_z, across)
    local light = self:light(x + 0.5, 0.1, z + 0.5)
    local beside = across and self:kind(cell_x, cell_z - 1) or self:kind(cell_x - 1, cell_z)
    if beside == "water" then self.water_tops[#self.water_tops + 1] = { x = x, z = z, cell = { area = { level = -0.2, kind = "water" } }, area = { level = -0.2, kind = "water" } }
    else lie(self, "wall", 3, { 0, 0, 0 }, x, x + 1, z, z + 1, -1.7) end
    for plank = 0, 3 do
        local a, b = plank / 4 + 0.02, (plank + 1) / 4 - 0.02
        local lit = scaled(light, 0.9 + 0.2 * chance(x * 4 + plank, z, 251))
        if across then
            lie(self, "wood", 3, lit, x + a - 0.02, x + b + 0.01, z + 0.06, z + 0.94, 0); lie(self, "wood", 1, lit, x + a, x + b, z + 0.09, z + 0.91, LAYER)
        else
            lie(self, "wood", 3, lit, x + 0.06, x + 0.94, z + a - 0.02, z + b + 0.01, 0); lie(self, "wood", 1, lit, x + 0.09, x + 0.91, z + a, z + b, LAYER)
        end
    end
    if across then
        for _, cz in ipairs({ z + 0.08, z + 0.95 }) do
            plate(self, "wood", 2, light, x + 0.44, 0, x + 0.54, 0.5, cz)
            bar(self, "bone", 2, light, x, 0.36, cz + 0.01, x + 0.5, 0.46, cz + 0.01, 0.06); bar(self, "bone", 2, light, x + 0.5, 0.46, cz + 0.01, x + 1, 0.36, cz + 0.01, 0.06)
        end
        plate(self, "wood", 3, light, x, -0.1, x + 1, 0, z + 0.94)
    else
        for _, cx in ipairs({ x + 0.08, x + 0.92 }) do bar(self, "bone", 2, light, cx, 0.3, z + 1, cx, 0.3, z, 0.06, true); box(self, "wood", cx - 0.05, cx + 0.05, 0, 0.42, z + 0.4, z + 0.5, 1, 2, 0.015) end
    end
end
function Cave.bridge_across(self, x, z, cell_x, cell_z) bridge(self, x, z, cell_x, cell_z, true) end
function Cave.bridge_down(self, x, z, cell_x, cell_z) bridge(self, x, z, cell_x, cell_z, false) end

return Cave
