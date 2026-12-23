-- The four ways out of a dungeon room, open or shut as FFA's live door tiles say: an arch in the far wall, gaps in the side walls,
-- and a gate in the near one.
local Paint = require("love.render.kit_paint")
local StageFurniture = require("love.render.stage_furniture")

local KitDoors = {}

local LAYER = Paint.LAYER

-- Both cells of a way out: the first one's column and row, and the step to the second.
local WAYS = { north = { 4, 0, 1, 0 }, south = { 4, 7, 1, 0 }, west = { 0, 3, 0, 1 }, east = { 9, 3, 0, 1 } }

local function dark_floor(self, x0, x1, z0, z1, from, to, along_x)
    for step = 0, 3 do
        local a, b = step / 4, (step + 1) / 4
        local light = from + (to - from) * (step + 0.5) / 4
        if along_x then Paint.lie(self, "earth", 2, { light, light, light }, x0 + (x1 - x0) * a, x0 + (x1 - x0) * b, z0, z1, LAYER * 3)
        else Paint.lie(self, "earth", 2, { light, light, light }, x0, x1, z0 + (z1 - z0) * a, z0 + (z1 - z0) * b, LAYER * 3) end
    end
end

-- A way on through living rock: a ragged mouth, dark inside, with stones round it.
local function mouth(self, x, z, role, narrow)
    narrow = narrow or 1
    local light = self:light(x + 1, 1, z + 1.4)
    for ring, look in ipairs({ { role, 2, 0.86, 1.92 }, { role, 1, 0.8, 1.84 }, { role, 3, 0.7, 1.7 } }) do
        local points = { { x + 1 - look[3] * narrow, 0, z + 1.16 + ring * LAYER }, { x + 1 + look[3] * narrow, 0, z + 1.16 + ring * LAYER } }
        for step = 1, 7 do
            local angle = step * math.pi / 8
            local out = 0.9 + 0.14 * Paint.chance(x, step, 95)
            points[#points + 1] = { x + 1 + math.cos(angle) * look[3] * narrow * out * 1.04, look[4] * 0.45 + math.sin(angle) * look[4] * 0.55 * out, z + 1.16 + ring * LAYER }
        end
        Paint.polygon(self, role, look[2], ring == 3 and { 0.08, 0.08, 0.1 } or light, points)
    end
    for _, side in ipairs({ -1, 1 }) do
        Paint.boulder(self, role, x + 1 + side * 0.84 * narrow, 0, z + 1.2, 0.2, 0.36, x + side, { 2, 1, 0 })
        Paint.boulder(self, role, x + 1 + side * (0.84 * narrow - 0.22), 0, z + 1.26, 0.11, 0.14, x + side * 3, { 2, 1, 0 })
    end
end

-- A mine's track runs out through the far wall in a tunnel of its own, one cell wide and framed in timber.
local function tunnel(self, x, z, role)
    mouth(self, x - 0.5, z, role, 0.56)
    local light = self:light(x + 0.5, 1, z + 1.5)
    local function beam(x0, x1, y0, y1, out)
        Paint.plate(self, "wood", 3, light, x0, y0, x1, y1, z + 1.24 + out); Paint.plate(self, "wood", 2, light, x0 + 0.02, y0 + 0.02, x1 - 0.02, y1 - 0.02, z + 1.24 + out + LAYER)
        Paint.plate(self, "wood", 1, light, x0 + 0.02, y1 - 0.06, x1 - 0.02, y1 - 0.02, z + 1.24 + out + LAYER * 2)
    end
    beam(x - 0.02, x + 0.16, 0, 1.6, 0); beam(x + 0.84, x + 1.02, 0, 1.6, 0); beam(x - 0.18, x + 1.18, 1.52, 1.76, 0.05)
end

function KitDoors.north(self, open, rough)
    local x, z = self.x0 + 4, self.z0
    if open and rough then return mouth(self, x, z, rough) end
    StageFurniture.shutter(self, { x = x, y = 0, z = z, width = 2 }, open)
    if open then
        -- Daylight's end on the threshold.
        Paint.lie(self, "earth", 2, self:light(x + 1, 0, z + 1.2), x + 0.3, x + 1.7, z + 1, z + 1.14, LAYER * 2)
    end
end

-- A gate in the near wall, seen over: two leaves of planks between posts.
function KitDoors.south(self, open)
    local x0, x1, z = self.x0 + 4, self.x0 + 6, self.z0 + 7
    for _, x in ipairs({ x0, x1 }) do Paint.box(self, "trim", x - 0.13, x + 0.13, -0.22, 0.78, z + 0.3, z + 0.72, 1, 2) end
    if open then
        dark_floor(self, x0 + 0.13, x1 - 0.13, z + 0.72, z + 1, 0.8, 0.5, false)
        return
    end
    for leaf = 0, 1 do
        local a, b = x0 + 0.13 + leaf * 0.87, x0 + 1 + leaf * 0.87
        for plank = 0, 2 do
            local wide = (b - a) / 3
            Paint.box(self, "wood", a + plank * wide, a + (plank + 1) * wide, 0, 0.68 + 0.05 * (leaf == 0 and plank or 2 - plank), z + 0.44, z + 0.6, 1, 2, 0.02)
        end
        local light = self:light((a + b) / 2, 0.5, z + 1)
        for _, y in ipairs({ 0.14, 0.44 }) do
            Paint.plate(self, "iron", 3, light, a + 0.02, y, b - 0.02, y + 0.12, z + 0.63)
            Paint.plate(self, "iron", 2, light, a + 0.02, y + 0.05, b - 0.02, y + 0.1, z + 0.63 + LAYER)
        end
    end
end

-- A door in a side wall leans a little out of the wall's line, so that its planks are seen from above.
local function side(self, x, inward, open)
    local z0, z1 = self.z0 + 3, self.z0 + 5
    local outer = inward > 0 and x or x + 1
    local function at(depth) return outer + inward * depth end
    if open then
        dark_floor(self, math.min(at(0), at(0.5)), math.max(at(0), at(0.5)), z0, z1, inward > 0 and 0.5 or 1, inward > 0 and 1 or 0.5, true)
        return
    end
    local top, foot, head = 1.45, 0.98, 0.42
    local function board(role, shade, light, z_a, z_b, low, high, lift)
        local function point(z, y) return { at(foot + (head - foot) * y / top) + inward * lift, y + lift * 0.4, z } end
        local points = inward > 0 and { point(z_b, low), point(z_a, low), point(z_a, high), point(z_b, high) } or { point(z_a, low), point(z_b, low), point(z_b, high), point(z_a, high) }
        Paint.polygon(self, role, shade, light, points)
    end
    -- The wall goes on over the door.
    local above = self:light(at(1.4), 2, (z0 + z1) / 2)
    Paint.lie(self, "wall", 3, { 0.72, 0.68, 0.7 }, math.min(at(0), at(0.36)), math.max(at(0), at(0.36)), z0, z1, top + 0.06)
    for stone = 0, 5 do Paint.lie(self, "wall", 2, { 0.36, 0.34, 0.36 }, math.min(at(0.03), at(0.24)), math.max(at(0.03), at(0.24)), z0 + stone / 3 + 0.03, z0 + stone / 3 + 0.3, top + 0.06 + LAYER) end
    Paint.lie(self, "trim", 3, above, math.min(at(0.26), at(0.45)), math.max(at(0.26), at(0.45)), z0, z1, top + 0.08)
    Paint.lie(self, "trim", 1, above, math.min(at(0.29), at(0.42)), math.max(at(0.29), at(0.42)), z0, z1, top + 0.08 + LAYER)
    local light = Paint.scaled(self:light(at(1.4), 0.7, (z0 + z1) / 2), 1.5)
    board("wood", 3, light, z0, z1, 0, top, 0)
    for plank = 0, 5 do
        local a = z0 + plank / 3
        board("wood", 2, light, a + 0.02, a + 0.31, 0.03, top - 0.03, LAYER)
        board("wood", 1, light, a + 0.02, a + 0.06, 0.03, top - 0.03, LAYER * 2)
    end
    for _, y in ipairs({ 0.3, 1.02 }) do
        board("iron", 3, light, z0 + 0.04, z1 - 0.04, y, y + 0.17, LAYER * 3)
        board("iron", 1, light, z0 + 0.04, z1 - 0.04, y + 0.06, y + 0.1, LAYER * 4)
    end
    board("iron", 3, light, z0 + 0.985, z0 + 1.015, 0, top, LAYER * 3)
end

function KitDoors.west(self, open) side(self, self.x0, 1, open) end
function KitDoors.east(self, open) side(self, self.x0 + 9, -1, open) end

function KitDoors.draw(self, rough)
    for x = 1, 8 do if rough and self:kind(x, 0) == "rail" then tunnel(self, self.x0 + x, self.z0, rough) end end
    for way, at in pairs(WAYS) do
        local first, second = self:kind(at[1], at[2]), self:kind(at[1] + at[3], at[2] + at[4])
        -- A track or a frozen river that runs out through the far wall leaves a way through it.
        if way == "north" and first ~= "wall" and first ~= "shut" then first, second = "open", "open" end
        if first == second and (first == "open" or first == "shut") then KitDoors[way](self, first == "open", rough) end
    end
end

return KitDoors
