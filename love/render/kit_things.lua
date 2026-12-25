-- The things that stand in FFA's castles, towers and houses, each modelled as what it is. A model is given the room, the
-- cell's north-west corner in the world and its place in the room, by which it finds what it joins on to. Those the caves
-- share are here too; what only a cave has is love/render/kit_cave.lua.
local Paint = require("love.render.kit_paint")
local Rock = require("love.render.kit_rock")
local StageFelling = require("love.render.stage_felling")
local StageFurniture = require("love.render.stage_furniture")
local StageModels = require("love.render.stage_models")

-- The way the camera looks.
local FORWARD = require("love.render.projection").FORWARD

local Things = {}

local LAYER, chance, scaled, plate, lie, box, polygon = Paint.LAYER, Paint.chance, Paint.scaled, Paint.plate, Paint.lie, Paint.box, Paint.polygon
local turned, disc, bar = Paint.turned, Paint.disc, Paint.bar

-- The indoor pictures whose colours the furniture of the villages' houses borrows, as the kit's roles.
Things.RECOLOUR = { [0x17] = Paint.SWATCH.wood, [0x38] = Paint.SWATCH.cloth, [0x12] = Paint.SWATCH.glass, [0x16] = Paint.SWATCH.gold, [0x3B] = Paint.SWATCH.leaf,
    [0x28] = Paint.SWATCH.trim, [0x2A] = Paint.SWATCH.wood, [0x37] = Paint.SWATCH.leaf, [0x45] = Paint.SWATCH.leaf }

local function borrowed(kind, on)
    return function(self, x, z) StageFurniture[kind](self, { x = x, y = on or 0, z = z, width = 1, length = 1 }) end
end
Things.stool, Things["table"], Things.bed, Things.bedfoot = borrowed("stool"), borrowed("table"), borrowed("bed"), borrowed("bedfoot")

local GLAZED = setmetatable({ [0x17] = Paint.SWATCH.bone }, { __index = Things.RECOLOUR })
function Things.pot(self, x, z)
    self.recolour = GLAZED
    StageFurniture.jar(self, { x = x, y = 0, z = z })
    self.recolour = nil
    self.recolour = Things.RECOLOUR
end

-- Ways up and down ------------------------------------------------------------------------------------

-- Which way stairs run: into the wall beside them, as FFA draws them, so that one walks on from the open room.
local function beside(self, cell_x, cell_z)
    return self:walled(cell_x + 1, cell_z) and 1 or self:walled(cell_x - 1, cell_z) and -1 or nil
end

-- The west and east ends of piece `step` of `steps` between two sides, counted toward the wall.
local function slice(x0, x1, step, steps, way)
    local wide = (x1 - x0) / steps
    if way > 0 then return x0 + step * wide, x0 + (step + 1) * wide end
    return x1 - (step + 1) * wide, x1 - step * wide
end

local function kerb(self, light, sides)
    for _, side in ipairs(sides) do
        lie(self, "trim", 3, light, side[1], side[2], side[3], side[4], 0.06)
        lie(self, "trim", 1, light, side[1] + 0.02, side[2] - 0.02, side[3] + 0.02, side[4] - 0.02, 0.06 + LAYER)
    end
end

-- Steps sinking under the floor in a kerb of dressed stone: sideways into the wall beside them, or to the south.
function Things.stairs_down(self, x, z, cell_x, cell_z)
    local light, way = self:light(x + 0.5, 0, z + 1.1), beside(self, cell_x, cell_z)
    lie(self, "wall", 3, { 0.1, 0.1, 0.12 }, x, x + 1, z, z + 1, -1.3)
    if way then
        for step = 0, 4 do
            local x0, x1 = slice(x + 0.06, x + 0.94, step, 5, way)
            local depth, lit = -0.1 - step * 0.2, scaled(light, 1.08 - step * 0.21)
            -- The shaft's far side over the step, then the step with a lit lip where one treads on it.
            plate(self, "wall", 2, scaled(lit, 0.7), x0, depth, x1, 0, z + 0.08)
            lie(self, "trim", 3, lit, x0, x1, z + 0.08, z + 1, depth)
            lie(self, "trim", 1, lit, x0 + 0.015, x1 - 0.015, z + 0.1, z + 1, depth + LAYER)
            local lip = way > 0 and x1 - 0.055 or x0 + 0.015
            lie(self, "trim", 0, lit, lip, lip + 0.04, z + 0.1, z + 1, depth + LAYER * 2)
        end
        local far = way > 0 and { x + 0.94, x + 1, z, z + 1 } or { x, x + 0.06, z, z + 1 }
        return kerb(self, light, { far, { x, x + 1, z, z + 0.08 }, { x, x + 1, z + 0.92, z + 1 } })
    end
    for step = 0, 4 do
        local depth, z0 = -0.12 - step * 0.21, z + 0.06 + step * 0.17
        local lit = scaled(light, 1.05 - step * 0.24)
        plate(self, "trim", 3, scaled(lit, 0.8), x + 0.08, depth, x + 0.92, depth + 0.21, z0)
        plate(self, "trim", 2, scaled(lit, 0.8), x + 0.1, depth + 0.02, x + 0.9, depth + 0.19, z0 + LAYER)
        lie(self, "trim", 3, lit, x + 0.08, x + 0.92, z0, z0 + 0.18, depth)
        lie(self, "trim", 0, lit, x + 0.1, x + 0.9, z0 + 0.02, z0 + 0.15, depth + LAYER)
    end
    kerb(self, light, { { x, x + 0.1, z, z + 1 }, { x + 0.9, x + 1, z, z + 1 } })
    lie(self, "trim", 3, light, x, x + 1, z + 0.94, z + 1, LAYER)
end

-- Steps climbing sideways into the wall beside them, each a block of stone taller than the last.
local function climbing(self, x, z, way)
    for step = 0, 4 do
        local x0, x1 = slice(x + 0.02, x + 1, step, 5, way)
        local y, z0, z1 = 0.16 + step * 0.2, z + 0.1, z + 0.94
        local lit = scaled(self:light(x0, y + 0.3, z1 + 0.3), 0.8 + step * 0.075)
        plate(self, "trim", 3, lit, x0, 0, x1, y, z1)
        plate(self, "trim", 2, lit, x0 + 0.015, 0.03, x1 - 0.015, y - 0.02, z1 + LAYER)
        lie(self, "trim", 3, lit, x0, x1, z0, z1, y)
        lie(self, "trim", 1, lit, x0 + 0.015, x1 - 0.015, z0 + 0.02, z1 - 0.02, y + LAYER)
        -- The lit lip is the edge one steps up over.
        local lip = way > 0 and x0 + 0.015 or x1 - 0.065
        lie(self, "trim", 0, lit, lip, lip + 0.05, z0 + 0.02, z1 - 0.02, y + LAYER * 2)
    end
end

-- Steps going up: north through a dark doorway in the far wall, sideways into a wall beside them, elsewhere to a hatch in the vault above.
function Things.stairs_up(self, x, z, cell_x, cell_z)
    local wall = self:walled(cell_x, cell_z - 1)
    local way = not wall and beside(self, cell_x, cell_z)
    if way then return climbing(self, x, z, way) end
    local steps, rise = 6, wall and 0.2 or 0.19
    for step = 0, steps - 1 do
        local z1, y = z + 1 - step / steps * 0.96, step * rise
        local light = scaled(self:light(x + 0.5, y + 0.3, z1 + 0.3), 1.04)
        plate(self, "trim", 3, light, x + 0.06, y, x + 0.94, y + rise, z1)
        plate(self, "trim", 2, light, x + 0.09, y + 0.02, x + 0.91, y + rise - 0.03, z1 + LAYER)
        lie(self, "trim", 3, light, x + 0.06, x + 0.94, z1 - 0.18, z1, y + rise)
        lie(self, "trim", 0, light, x + 0.09, x + 0.91, z1 - 0.15, z1 - 0.01, y + rise + LAYER)
    end
    local high = steps * rise
    if wall then
        local light = self:light(x + 0.5, high, z + 0.6)
        local top = math.min(self.high - 0.12, high + 1.05)
        plate(self, "trim", 3, light, x - 0.02, 0, x + 1.02, top + 0.12, z + 0.2)
        plate(self, "trim", 1, light, x + 0.01, 0, x + 0.99, top + 0.09, z + 0.2 + LAYER)
        plate(self, "trim", 3, { 0.1, 0.1, 0.12 }, x + 0.1, 0, x + 0.9, top, z + 0.2 + LAYER * 2)
        lie(self, "trim", 0, light, x - 0.02, x + 1.02, z, z + 0.2, top + 0.12)
    else
        for _, side in ipairs({ x + 0.02, x + 0.9 }) do
            for step = 0, steps - 1 do box(self, "trim", side, side + 0.08, 0, step * rise + 0.34, z + 0.98 - (step + 1) / steps * 0.96, z + 1 - step / steps * 0.96, 1, 2, 0.015) end
        end
    end
end

function Things.steps(self, x, z)
    for step = 0, 3 do
        local a = z + step / 4
        local light = self:light(x + 0.5, 0.1, a + 0.2)
        lie(self, "trim", 3, light, x, x + 1, a, a + 0.25, LAYER)
        lie(self, "trim", 1, light, x, x + 1, a, a + 0.17, LAYER * 2)
        lie(self, "trim", 0, light, x, x + 1, a + 0.13, a + 0.17, LAYER * 3)
    end
end

-- Holes ----------------------------------------------------------------------------------------------

-- Nothing under it: the northern side is seen going down into the dark, and the kerb round it is broken stone.
function Things.chasm(self, x, z, cell_x, cell_z)
    lie(self, "wall", 3, { 0, 0, 0 }, x, x + 1, z, z + 1, self:sunk(cell_x, cell_z, 0) < 0 and self:sunk(cell_x, cell_z, 0) or -1.7)
    if self:sunk(cell_x, cell_z, 0) < 0 then return end
    if self.rough then
        -- Living rock going down, crumbling at the edge.
        if self:kind(cell_x, cell_z - 1) ~= "chasm" then
            Rock.face(self, self.rough, x, -1.7, 0, z - 0.02, function(at_x, y) return scaled(self:light(at_x, 0, z - 0.2), math.max(0.05, 0.95 + y * 0.6)) end, false, { 1, 1, 2, 2 })
        end
        return Rock.crumbs(self, x, z, function(dx, dz) return self:kind(cell_x + dx, cell_z + dz) == "chasm" end)
    end
    if self:kind(cell_x, cell_z - 1) ~= "chasm" then
        for course = 0, 3 do
            local light = scaled(self:light(x + 0.5, 0, z - 0.2), 0.75 - course * 0.21)
            plate(self, "wall", 3, light, x, -0.42 * (course + 1), x + 1, -0.42 * course, z)
            for block = 0, 2 do
                local a = x + block / 3 + (course % 2) * 0.1
                plate(self, "wall", 2, scaled(light, 0.85 + 0.3 * chance(x * 3 + block, course, 101)), a + 0.02, -0.42 * (course + 1) + 0.02, math.min(x + 1, a + 0.31), -0.42 * course - 0.02, z + LAYER)
            end
        end
    end
    local light = self:light(x + 0.5, 0, z + 0.5)
    local function kerb(a, b, c, d)
        lie(self, "trim", 3, light, a, b, c, d, LAYER * 2)
        lie(self, "trim", 1, light, a, b, c, d, LAYER * 3)
    end
    for _, side in ipairs({ { 0, -1, x, x + 1, z - 0.07, z }, { 0, 1, x, x + 1, z + 1, z + 1.07 }, { -1, 0, x - 0.07, x, z, z + 1 }, { 1, 0, x + 1, x + 1.07, z, z + 1 } }) do
        local beside = self:kind(cell_x + side[1], cell_z + side[2])
        if beside ~= "chasm" and beside ~= "wall" then kerb(side[3], side[4], side[5], side[6]) end
    end
end

-- An iron grating over the dark, which carries whoever walks on it.
function Things.grating(self, x, z)
    lie(self, "wall", 3, { 0.05, 0.05, 0.07 }, x, x + 1, z, z + 1, -0.9)
    plate(self, "wall", 3, scaled(self:light(x + 0.5, 0, z + 0.5), 0.3), x, -0.9, x + 1, 0, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    for ring, look in ipairs({ { 0.17, 3 }, { 0.1, 2 }, { 0.035, 0 } }) do
        local y = ring * LAYER
        bar(self, "iron", look[2], light, x, y, z, x + 1, y, z + 1, look[1], true)
        bar(self, "iron", look[2], light, x, y, z + 1, x + 1, y, z, look[1], true)
        local half = look[1] / 2
        lie(self, "iron", look[2], light, x, x + 1, z, z + half, y); lie(self, "iron", look[2], light, x, x + 1, z + 1 - half, z + 1, y)
        lie(self, "iron", look[2], light, x, x + half, z, z + 1, y); lie(self, "iron", look[2], light, x + 1 - half, x + 1, z, z + 1, y)
    end
    disc(self, "iron", 3, light, x + 0.5, LAYER * 4, z + 0.5, 0.15, 10)
    disc(self, "iron", 1, light, x + 0.5, LAYER * 5, z + 0.5, 0.1, 10)
end

-- A hole knocked through the floor, its edge cracked away.
function Things.hole(self, x, z)
    lie(self, "earth", 2, self:light(x + 0.5, 0, z + 0.5), x, x + 1, z, z + 1, 0)
    for ring, look in ipairs({ { "earth", 3, 0.5, 1 }, { "wall", 3, 0.4, 0 } }) do
        local points = {}
        for step = 0, 11 do
            local angle, out = -step * math.pi / 6, look[3] * (0.8 + 0.25 * chance(step, x, 111))
            points[#points + 1] = { x + 0.5 + math.cos(angle) * out, ring * LAYER, z + 0.5 + math.sin(angle) * out }
        end
        polygon(self, look[1], look[2], { look[4], look[4], look[4] }, points)
    end
end

function Things.water(self, x, z, cell_x, cell_z)
    local level = self:sunk(cell_x, cell_z, Things.POOL.area.level)
    if level < Things.POOL.area.level then
        local area = { level = level + 0.12, kind = "water" }
        self.water_tops[#self.water_tops + 1] = { x = x, z = z, cell = { area = area }, area = area }
        return
    end
    self.water_tops[#self.water_tops + 1] = { x = x, z = z, cell = Things.POOL, area = Things.POOL.area }
    -- The basin's northern side.
    if self:height(x + 0.5, z - 0.5) >= 0 then plate(self, "wall", 2, scaled(self:light(x + 0.5, 0, z + 0.3), 0.8), x, -0.3, x + 1, 0, z) end
end
Things.POOL = { area = { level = -0.2, kind = "water" } }

-- Statues, pillars, stones -----------------------------------------------------------------------------

-- A winged fiend crouched on a plinth. FFA's picture of it is two cells tall; both are its foot.
function Things.statue_top() end
function Things.statue(self, x, z)
    local cx, back = x + 0.5, z - 0.35
    box(self, "trim", x + 0.06, x + 0.94, 0, 0.16, back - 0.1, z + 0.94, 1, 2)
    box(self, "trim", x + 0.14, x + 0.86, 0.16, 0.66, back, z + 0.84, 1, 2)
    box(self, "trim", x + 0.08, x + 0.92, 0.66, 0.78, back - 0.06, z + 0.9, 0, 1)
    local light = self:light(cx, 0.4, z + 1)
    Paint.round(self, "trim", 3, light, cx, 0.41, z + 0.87, 0.17, 4)
    Paint.round(self, "trim", 0, light, cx, 0.41, z + 0.88, 0.1, 4)
    local y, front = 0.78, z + 0.5
    -- Wings half spread behind it.
    for _, side in ipairs({ -1, 1 }) do
        local function wing(shade, inset, at)
            local points = { { cx + side * 0.1, y + 0.3 + inset, at }, { cx + side * (0.34 - inset), y + 0.12 + inset, at }, { cx + side * (0.5 - inset), y + 0.55, at },
                { cx + side * (0.46 - inset), y + 1.2 - inset, at }, { cx + side * (0.26), y + 0.98 - inset, at }, { cx + side * 0.1, y + 0.86 - inset, at } }
            if side < 0 then local turned_round = {}; for index = #points, 1, -1 do turned_round[#turned_round + 1] = points[index] end; points = turned_round end
            polygon(self, "wall", shade, light, points)
        end
        wing(3, 0, front - 0.16); wing(1, 0.045, front - 0.15)
        for rib = 0, 1 do bar(self, "wall", 3, light, cx + side * 0.12, y + 0.8, front - 0.13, cx + side * (0.3 + rib * 0.12), y + 0.25 + rib * 0.32, front - 0.13, 0.025) end
        -- Knees and claws.
        Paint.ball(self, "wall", cx + side * 0.19, y, front + 0.08, 0.13, { 3, 2, 1 }, 10)
        box(self, "wall", cx + side * 0.19 - 0.08, cx + side * 0.19 + 0.08, y, y + 0.08, front + 0.1, front + 0.3, 1, 2, 0.02)
        -- Horns.
        Paint.spike(self, "bone", cx + side * 0.13, y + 0.86, front + 0.03, 0.05, 0.27, side * 0.12, 0, { 0, 1, 2 }, 5)
    end
    turned(self, "wall", cx, y, front, { { 0.2, 0, 2 }, { 0.24, 0.2, 2 }, { 0.2, 0.44, 1 }, { 0.1, 0.56 } }, 12)
    Paint.ball(self, "wall", cx, y + 0.54, front + 0.04, 0.19, { 2, 1, 1, 0 }, 12)
    polygon(self, "wall", 1, light, { { cx - 0.08, y + 0.62, front + 0.24 }, { cx + 0.08, y + 0.62, front + 0.24 }, { cx, y + 0.76, front + 0.2 } })
    for _, side in ipairs({ -1, 1 }) do Paint.round(self, "fire", 1, { 1, 1, 1 }, cx + side * 0.075, y + 0.77, front + 0.235, 0.032, 6) end
end

-- A column that carries a pale globe.
function Things.pillar_top() end
function Things.pillar(self, x, z)
    local cx, cz = x + 0.5, z + 0.42
    box(self, "trim", x + 0.12, x + 0.88, 0, 0.14, cz - 0.38, cz + 0.42, 1, 2)
    turned(self, "trim", cx, 0.14, cz, { { 0.33, 0, 1 }, { 0.33, 0.07, 3 }, { 0.26, 0.1, 1 }, { 0.23, 1.02, 3 }, { 0.3, 1.07, 0 }, { 0.36, 1.2, 2 }, { 0.36, 1.27, 1 } }, 16)
    local light = self:light(cx, 0.6, cz + 0.5)
    for flute = -2, 2 do
        local dx = math.sin(flute * 0.5) * 0.23
        plate(self, "trim", 2, scaled(light, 1.05 - flute * 0.09), cx + dx - 0.018, 0.27, cx + dx + 0.018, 1.12, cz + math.cos(flute * 0.5) * 0.245 + 0.015)
    end
    Paint.ball(self, "bone", cx, 1.38, cz, 0.34, { 2, 1, 1, 0, 0, 0 }, 20)
    Paint.round(self, "bone", 0, { 1, 1, 1 }, cx - 0.12, 1.88, cz + 0.33, 0.06, 8)
end

-- A crystal ball in a claw of iron.
function Things.orb(self, x, z)
    local cx, cz = x + 0.5, z + 0.55
    turned(self, "iron", cx, 0, cz, { { 0.36, 0, 2 }, { 0.32, 0.08, 1 }, { 0.17, 0.13, 2 }, { 0.2, 0.26, 1 }, { 0.3, 0.33, 1 } }, 12)
    Paint.ball(self, "glow", cx, 0.27, cz, 0.36, { 3, 3, 2, 2, 1 }, 18)
    Paint.round(self, "glow", 0, { 1, 1, 1 }, cx - 0.12, 0.78, cz + 0.3, 0.075, 8)
    Paint.round(self, "glow", 1, { 1, 1, 1 }, cx + 0.12, 0.52, cz + 0.36, 0.05, 8)
end

-- A pyramid of crystal, faceted: the lit half of its front and the shaded one meet in a ridge, as FFA draws it.
function Things.obelisk(self, x, z)
    local light, tip = self:light(x + 0.5, 0.5, z + 1), { x + 0.5, 1.3, z + 0.5 }
    local a, ridge, b, c, d = { x + 0.08, 0, z + 0.86 }, { x + 0.6, 0, z + 0.97 }, { x + 0.94, 0, z + 0.78 }, { x + 0.88, 0, z + 0.14 }, { x + 0.12, 0, z + 0.14 }
    polygon(self, "glass", 1, light, { d, a, tip }); polygon(self, "glass", 3, light, { b, c, tip })
    -- A face with its edge dark round it, and a band and a gleam within.
    local function between(from, to, part) return { from[1] + (to[1] - from[1]) * part, from[2] + (to[2] - from[2]) * part, from[3] + (to[3] - from[3]) * part } end
    local function before(point, step) return { point[1], point[2] + LAYER * step * 0.5, point[3] + LAYER * step } end
    local function face(left, right, shade, band)
        polygon(self, "glass", 3, light, { left, right, tip })
        local p, q = between(between(left, right, 0.06), tip, 0.04), between(between(left, right, 0.94), tip, 0.04)
        local top = between(between(left, right, 0.5), tip, 0.94)
        polygon(self, "glass", shade, light, { before(p, 1), before(q, 1), before(top, 1) })
        polygon(self, "glass", band, light, { before(between(p, top, 0.3), 2), before(between(q, top, 0.12), 2), before(between(q, top, 0.3), 2), before(between(p, top, 0.52), 2) })
    end
    face(a, ridge, 0, 1); face(ridge, b, 2, 1)
end

-- A block one may stand behind but not cross: bevelled, with a boss on its top.
function Things.block(self, x, z)
    local high, light, front = 0.72, self:light(x + 0.5, 0.75, z + 0.5), self:light(x + 0.5, 0.4, z + 1.2)
    plate(self, "wall", 3, front, x + 0.02, 0, x + 0.98, high - 0.1, z + 0.98)
    plate(self, "wall", 2, front, x + 0.06, 0.04, x + 0.94, high - 0.12, z + 0.98 + LAYER)
    plate(self, "wall", 3, front, x + 0.2, 0.15, x + 0.8, high - 0.24, z + 0.98 + LAYER * 2)
    plate(self, "wall", 1, front, x + 0.23, 0.15, x + 0.8, high - 0.27, z + 0.98 + LAYER * 3)
    local function ring(role, shade, lit, out, low, inner, top)
        local a, b, c, d = x + out, x + 1 - out, z + out, z + 1 - out
        local e, f, g, h = x + inner, x + 1 - inner, z + inner, z + 1 - inner
        polygon(self, role, shade[1], lit, { { a, low, d }, { b, low, d }, { f, top, h }, { e, top, h } })
        polygon(self, role, shade[2], lit, { { a, low, c }, { a, low, d }, { e, top, h }, { e, top, g } })
        polygon(self, role, shade[3], lit, { { b, low, d }, { b, low, c }, { f, top, g }, { f, top, h } })
        polygon(self, role, shade[2], lit, { { b, low, c }, { a, low, c }, { e, top, g }, { f, top, g } })
    end
    ring("wall", { 2, 1, 3 }, light, 0.02, high - 0.1, 0.16, high)
    lie(self, "wall", 3, light, x + 0.16, x + 0.84, z + 0.16, z + 0.84, high)
    lie(self, "wall", 1, light, x + 0.19, x + 0.81, z + 0.19, z + 0.81, high + LAYER)
    ring("wall", { 2, 0, 3 }, light, 0.28, high + LAYER, 0.36, high + 0.09)
    lie(self, "wall", 0, light, x + 0.36, x + 0.64, z + 0.36, z + 0.64, high + 0.09)
end

-- A coffin lying with its head to the west: broad at the shoulders, narrow at the foot, a plate on its lid. Of the one
-- that is walked over only the lid lies in the floor.
local function coffin(self, x, z, high)
    local cz, light = z + 0.52, self:light(x + 0.5, high, z + 0.5)
    local front = self:light(x + 0.5, high / 2, z + 1.1)
    local function outline(inset, y)
        return { { x + 0.03 + inset, y, cz + 0.2 - inset * 0.7 }, { x + 0.3, y, cz + 0.38 - inset }, { x + 0.97 - inset, y, cz + 0.2 - inset * 0.7 },
            { x + 0.97 - inset, y, cz - 0.2 + inset * 0.7 }, { x + 0.3, y, cz - 0.38 + inset }, { x + 0.03 + inset, y, cz - 0.2 + inset * 0.7 } }
    end
    if high > LAYER * 2 then
        local foot, rim = outline(0, 0), outline(0, high)
        for side = 1, 2 do
            polygon(self, "wood", 3, front, { foot[side], foot[side + 1], rim[side + 1], rim[side] })
            local function on(point, y) return { point[1], y, point[3] + LAYER } end
            polygon(self, "wood", 2, front, { on(foot[side], 0.05), on(foot[side + 1], 0.05), on(rim[side + 1], high - 0.05), on(rim[side], high - 0.05) })
        end
    end
    for ring, look in ipairs({ { "wood", 3, 0 }, { "wood", 0, 0.03 }, { "wood", 3, 0.07 }, { "wood", 1, 0.095 } }) do polygon(self, look[1], look[2], light, outline(look[3], high + LAYER * ring)) end
    lie(self, "gold", 3, light, x + 0.27, x + 0.41, cz - 0.17, cz + 0.17, high + LAYER * 5); lie(self, "gold", 0, light, x + 0.29, x + 0.39, cz - 0.15, cz + 0.15, high + LAYER * 6)
end
function Things.coffin(self, x, z) coffin(self, x, z, 0.36) end
function Things.coffin_lid(self, x, z) coffin(self, x, z, LAYER) end

-- An inscribed stone, round-shouldered. FFA has one on a cell and one that stands across two, half on each.
function Things.tablet(self, x, z)
    local x0, x1, front, high = x + 0.1, x + 0.9, z + 0.72, 0.96
    box(self, "trim", x + 0.02, x + 0.98, 0, 0.14, z + 0.3, z + 0.92, 1, 2)
    local light = scaled(self:light((x0 + x1) / 2, 0.6, front + 0.3), 1.05)
    local function face(shade, inset, at)
        local a, b, top = x0 + inset, x1 - inset, high - inset
        polygon(self, "wall", shade, light, { { a, 0.14 + inset, at }, { b, 0.14 + inset, at }, { b, top - 0.16, at }, { b - 0.14, top, at }, { a + 0.14, top, at }, { a, top - 0.16, at } })
    end
    -- Its thickness, seen along the top and down both shoulders.
    local lid, back = self:light(x + 0.5, high, z + 0.5), front - 0.13
    for _, edge in ipairs({ { x0, high - 0.16, x0 + 0.14, high }, { x0 + 0.14, high, x1 - 0.14, high }, { x1 - 0.14, high, x1, high - 0.16 } }) do
        polygon(self, "wall", 0, lid, { { edge[1], edge[2], front }, { edge[3], edge[4], front }, { edge[3], edge[4], back }, { edge[1], edge[2], back } })
    end
    face(3, 0, front); face(1, 0.035, front + LAYER); face(2, 0.11, front + LAYER * 2)
    for line = 0, 3 do
        local a = x0 + 0.17
        while a < x1 - 0.2 do
            local long = 0.05 + 0.13 * chance(math.floor(a * 40), line, 121)
            plate(self, "wall", 3, light, a, 0.3 + line * 0.13, math.min(x1 - 0.17, a + long), 0.355 + line * 0.13, front + LAYER * 3)
            a = a + long + 0.05
        end
    end
end
function Things.tablet_left(self, x, z) Things.tablet(self, x + 0.5, z) end
function Things.tablet_right() end

-- A round wooden post, for a chain to catch.
function Things.post(self, x, z)
    local cx, cz = x + 0.45, z + 0.55
    turned(self, "wood", cx, 0, cz, { { 0.2, 0, 3 }, { 0.2, 0.05, 2 }, { 0.2, 0.86, 3 }, { 0.2, 0.9, 3 } }, 14)
    local light, front = self:light(cx, 0.9, cz), self:light(cx, 0.5, z + 1)
    for ring, look in ipairs({ { 0.17, 0 }, { 0.11, 1 }, { 0.08, 0 } }) do disc(self, "wood", look[2], light, cx, 0.9 + LAYER * ring, cz, look[1], 14) end
    -- Its lit side, and cracks down the grain.
    plate(self, "wood", 1, front, cx - 0.14, 0.05, cx - 0.02, 0.86, cz + 0.2 + LAYER)
    for _, crack in ipairs({ { -0.08, 0.2, 0.55 }, { 0.05, 0.4, 0.8 }, { 0.1, 0.08, 0.3 } }) do plate(self, "wood", 3, front, cx + crack[1], crack[2], cx + crack[1] + 0.018, crack[3], cz + 0.2 + LAYER * 2) end
end

-- What hurts ----------------------------------------------------------------------------------------------

-- Three iron spikes standing out of sockets.
function Things.spikes(self, x, z)
    for index, at in ipairs({ { 0.27, 0.36 }, { 0.72, 0.42 }, { 0.46, 0.8 } }) do
        local cx, cz = x + at[1], z + at[2]
        disc(self, "earth", 3, self:light(cx, 0, cz), cx, LAYER, cz, 0.18, 10, 0.14)
        Paint.spike(self, "iron", cx, 0, cz, 0.13, 0.52 + 0.05 * (index % 2), 0, 0, { 0, 1, 3 }, 8)
    end
end

-- The magic between crystal pyramids: a four-pointed star and a small eight-pointed one over the floor, white with a dark edge. FFA has
-- two pictures of it side by side; here both are in every cell and take turns (`StageModels.TURNS`), so that they twinkle.
local STARS = { { { 0.16, 0.5, 0.33, 0.085, 4 }, { -0.26, 0.3, 0.2, 0.1, 8 } }, { { -0.14, 0.32, 0.33, 0.085, 4 }, { 0.26, 0.56, 0.2, 0.1, 8 } } }

function Things.sparks(self, x, z, cell_x, cell_z)
    local cx, cz = x + 0.5, z + 0.72
    for _, at in ipairs({ -0.2, 0.2 }) do disc(self, "earth", 3, self:light(cx, 0, cz), cx + at, LAYER, cz, 0.16, 10, 0.035) end
    for turn = 1, 2 do
        local picture = (cell_x + cell_z + turn) % 2 + 1
        for _, star in ipairs(STARS[picture]) do
            -- It faces the camera, whatever that looks down from.
            local function point(angle, reach, step)
                local across, up = math.sin(angle) * reach, star[2] + math.cos(angle) * reach
                return { cx + star[1] + across, 0.2 + up * -FORWARD[3] - FORWARD[2] * step * LAYER, cz - up * -FORWARD[2] - FORWARD[3] * step * LAYER, StageModels.TURNS[turn] }
            end
            for step, look in ipairs({ { 1, 3 }, { 0.72, 0 }, { 0.3, 1 } }) do
                for ray = 0, star[5] - 1 do
                    local angle, half = ray * 2 * math.pi / star[5], math.pi / star[5]
                    local valley = star[4] * (step == 1 and 1 or look[1] * 0.8)
                    polygon(self, "glass", look[2], { 1, 1, 1 }, { point(0, 0, step), point(angle - half, valley, step), point(angle, star[3] * look[1], step), point(angle + half, valley, step) })
                end
            end
        end
    end
end

-- Laid in or on the floor -----------------------------------------------------------------------------------

-- A plate that sinks when it is stepped on.
function Things.plate(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    lie(self, "trim", 3, light, x + 0.03, x + 0.97, z + 0.03, z + 0.97, LAYER * 2)
    lie(self, "trim", 1, light, x + 0.07, x + 0.93, z + 0.07, z + 0.93, 0.05)
    plate(self, "trim", 2, light, x + 0.07, 0, x + 0.93, 0.05, z + 0.93)
    for _, at in ipairs({ { 0.2, 0.2 }, { 0.8, 0.2 }, { 0.2, 0.8 }, { 0.8, 0.8 } }) do disc(self, "trim", 3, light, x + at[1], 0.05 + LAYER, z + at[2], 0.05, 6) end
    disc(self, "trim", 3, light, x + 0.5, 0.05 + LAYER, z + 0.5, 0.21, 14)
    turned(self, "gold", x + 0.5, 0.05 + LAYER, z + 0.5, { { 0.16, 0, 2 }, { 0.12, 0.06, 1 } }, 12)
end

-- A tile with a sign burning in it.
function Things.rune(self, x, z)
    local light = self:light(x + 0.5, 0, z + 0.5)
    lie(self, "trim", 3, light, x + 0.02, x + 0.98, z + 0.02, z + 0.98, LAYER * 2)
    lie(self, "trim", 2, light, x + 0.06, x + 0.94, z + 0.06, z + 0.94, LAYER * 3)
    for ring, look in ipairs({ { 0.4, 3 }, { 0.34, 1 }, { 0.24, 3 }, { 0.17, 0 } }) do
        disc(self, "glow", look[2], { 1, 1, 1 }, x + 0.5, LAYER * (3 + ring), z + 0.5, look[1], ring % 2 == 0 and 8 or 4)
    end
end

local function carpet(self, x, z, cell_x, cell_z, shade)
    local function rug(dx, dz) local kind = self:kind(cell_x + dx, cell_z + dz) return kind == "carpet" or kind == "border" or kind == "diamond" or kind:match("^throne") or kind == "bed" or kind == "bedfoot" end
    local light = self:light(x + 0.5, 0, z + 0.5)
    local a, b = rug(-1, 0) and 0 or 0.04, rug(1, 0) and 1 or 0.96
    local c, d = rug(0, -1) and 0 or 0.04, rug(0, 1) and 1 or 0.96
    lie(self, "cloth", 3, light, x + a, x + b, z + c, z + d, LAYER * 4)
    lie(self, "cloth", shade, light, x + (a == 0 and 0 or 0.07), x + (b == 1 and 1 or 0.93), z + (c == 0 and 0 or 0.07), z + (d == 1 and 1 or 0.93), LAYER * 5)
    if d ~= 1 then for tassel = 0, 6 do lie(self, "gold", 1, light, x + 0.06 + tassel * 0.13, x + 0.1 + tassel * 0.13, z + d, z + d + 0.06, LAYER * 4) end end
    return light
end

function Things.carpet(self, x, z, cell_x, cell_z)
    local light = carpet(self, x, z, cell_x, cell_z, 2)
    for row = 0, 1 do for column = 0, 1 do disc(self, "cloth", 1, light, x + 0.25 + column / 2, LAYER * 6, z + 0.25 + row / 2, 0.05, 4) end end
end

-- The woven border of a carpet: a gold line and a flower.
function Things.border(self, x, z, cell_x, cell_z)
    local light = carpet(self, x, z, cell_x, cell_z, 1)
    for ring, look in ipairs({ { "gold", 1, 0.4 }, { "cloth", 2, 0.35 }, { "cloth", 3, 0.24 }, { "gold", 0, 0.12 } }) do
        disc(self, look[1], look[2], light, x + 0.5, LAYER * (5 + ring), z + 0.5, look[3], ring == 3 and 8 or 4)
    end
end

-- A carpet woven in lozenges.
function Things.diamond(self, x, z, cell_x, cell_z)
    local light = carpet(self, x, z, cell_x, cell_z, 1)
    for ring, look in ipairs({ { "cloth", 3, 0.47 }, { "cloth", 2, 0.42 }, { "gold", 1, 0.2 }, { "cloth", 3, 0.15 } }) do disc(self, look[1], look[2], light, x + 0.5, LAYER * (5 + ring), z + 0.5, look[3], 4) end
end

-- A quarter of the great magic circle: rings, and the five-pointed star that spans all four cells.
local function circle(dx, dz)
    return function(self, x, z)
        local cx, cz = x + dx, z + dz
        local bright = { 1, 1, 1 }
        for ring, look in ipairs({ { 0.97, 3 }, { 0.92, 0 }, { 0.86, 3 }, { 0.72, 1 }, { 0.68, 3 } }) do
            local points = { { cx, LAYER * (1 + ring), cz } }
            local first = math.atan2(-(z + 0.5 - cz), x + 0.5 - cx) - math.pi / 4
            for step = 0, 8 do
                local angle = first + step * math.pi / 16
                points[#points + 1] = { cx + math.cos(angle) * look[1], LAYER * (1 + ring), cz - math.sin(angle) * look[1] }
            end
            polygon(self, "glow", look[2], bright, points)
        end
        if dx ~= 1 or dz ~= 1 then return end
        for point = 0, 4 do
            local function tip(index) local angle = math.pi / 2 + index * 4 * math.pi / 5; return cx + math.cos(angle) * 0.86, cz - math.sin(angle) * 0.86 end
            local ax, az = tip(point); local bx, bz = tip(point + 1)
            bar(self, "glow", 1, bright, ax, LAYER * 8, az, bx, LAYER * 8, bz, 0.07, true)
            bar(self, "glow", 0, bright, ax, LAYER * 9, az, bx, LAYER * 9, bz, 0.03, true)
        end
        disc(self, "glow", 0, bright, cx, LAYER * 10, cz, 0.1, 10)
    end
end
Things.circle_nw, Things.circle_ne, Things.circle_sw, Things.circle_se = circle(1, 1), circle(0, 1), circle(1, 0), circle(0, 0)

function Things.rubble(self, x, z)
    for stone = 0, 8 do
        local cx, cz = x + 0.12 + 0.76 * chance(x + stone, z, 141), z + 0.2 + 0.7 * chance(x, z + stone, 142)
        Paint.boulder(self, "wall", cx, 0, cz, 0.08 + 0.1 * chance(stone, x, 143), 0.07 + 0.15 * chance(stone, z, 144), stone + x, { 2, 1, 0 })
    end
end

-- Things people made ---------------------------------------------------------------------------------------

-- A fence of posts and two rails, running on into its neighbours. A piece on its own runs the way of the fence it was left of,
-- beyond a gap one cell wide; else from west to east.
function Things.fence(self, x, z, cell_x, cell_z)
    local cz = z + 0.6
    local function fenced(dx, dz) return self:kind(cell_x + dx, cell_z + dz) == "fence" end
    local east, south, west, north = fenced(1, 0), fenced(0, 1), fenced(-1, 0), fenced(0, -1)
    local lone = not (east or south or west or north)
    local down = north or south or lone and (fenced(0, 2) or fenced(0, -2)) and not (fenced(2, 0) or fenced(-2, 0))
    local across = east or west or not down
    if down then
        local light, from, to = self:light(x + 0.5, 0.6, cz + 0.5), north and cz or cz - 0.42, south and cz + 1 or cz + 0.34
        for _, y in ipairs({ 0.36, 0.68 }) do
            lie(self, "iron", 3, light, x + 0.41, x + 0.59, across and not north and cz or from, across and not south and cz or to, y)
            lie(self, "iron", 1, light, x + 0.45, x + 0.55, across and not north and cz or from, across and not south and cz or to, y + LAYER)
        end
    end
    if across then
        local a, b = west and x or x + 0.08, east and x + 1 or x + 0.92
        for _, y in ipairs({ 0.3, 0.62 }) do box(self, "iron", a, b, y, y + 0.09, cz - 0.03, cz + 0.03, 1, 2, 0.02) end
    end
    local posts = across and { { 0.25, 0 }, { 0.75, 0 } } or { { 0.5, -0.3 }, { 0.5, 0.2 } }
    for _, post in ipairs(posts) do
        local cx, cz = x + post[1], cz + post[2]
        box(self, "iron", cx - 0.05, cx + 0.05, 0, 0.84, cz - 0.05, cz + 0.05, 1, 2, 0.02)
        Paint.spike(self, "iron", cx, 0.84, cz, 0.085, 0.22, 0, 0, { 0, 1, 3 }, 4)
    end
end

-- A trader's counter: thick boards over a panelled front.
function Things.counter(self, x, z, cell_x, cell_z)
    local function joined(dx, dz) return self:kind(cell_x + dx, cell_z + dz) == "counter" end
    local a, b = joined(-1, 0) and x or x + 0.04, joined(1, 0) and x + 1 or x + 0.96
    local c, d = joined(0, -1) and z or z + 0.12, joined(0, 1) and z + 1 or z + 0.9
    local light, front = self:light(x + 0.5, 0.75, z + 0.5), self:light(x + 0.5, 0.4, z + 1.2)
    lie(self, "wood", 3, light, a, b, c, d, 0.72)
    for board = 0, 3 do
        local z0 = c + (d - c) * board / 4
        local lit = scaled(light, 0.93 + 0.14 * chance(math.floor(x / 2), z * 4 + board, 151))
        lie(self, "wood", 1, lit, a + (a == x and 0 or 0.02), b - (b == x + 1 and 0 or 0.02), z0 + 0.015, z0 + (d - c) / 4 - 0.015, 0.72 + LAYER)
        lie(self, "wood", 0, lit, a + (a == x and 0 or 0.02), b - (b == x + 1 and 0 or 0.02), z0 + 0.015, z0 + 0.045, 0.72 + LAYER * 2)
    end
    if d == z + 1 then return end
    plate(self, "wood", 3, front, a, 0, b, 0.72, d)
    plate(self, "wood", 1, front, a, 0.62, b, 0.7, d + LAYER)
    plate(self, "wood", 2, front, a + 0.05, 0.08, b - 0.05, 0.56, d + LAYER)
    plate(self, "wood", 3, front, a + 0.13, 0.15, b - 0.13, 0.49, d + LAYER * 2)
    plate(self, "wood", 2, scaled(front, 1.1), a + 0.15, 0.15, b - 0.13, 0.47, d + LAYER * 3)
end

-- A box of planks with a brace across its front and its lid.
function Things.crate(self, x, z)
    local x0, x1, z0, z1, high = x + 0.07, x + 0.93, z + 0.12, z + 0.92, 0.82
    local light, front = self:light(x + 0.5, high, z + 0.5), self:light(x + 0.5, 0.4, z + 1.2)
    plate(self, "wood", 3, front, x0, 0, x1, high, z1); lie(self, "wood", 3, light, x0, x1, z0, z1, high)
    for plank = 0, 3 do
        local a, b = x0 + (x1 - x0) * plank / 4 + 0.015, x0 + (x1 - x0) * (plank + 1) / 4 - 0.015
        plate(self, "wood", 2, front, a, 0.02, b, high - 0.02, z1 + LAYER); lie(self, "wood", 2, light, a, b, z0 + 0.02, z1 - 0.02, high + LAYER)
    end
    bar(self, "wood", 3, front, x0 + 0.08, 0.08, z1 + LAYER * 2, x1 - 0.08, high - 0.08, z1 + LAYER * 2, 0.17)
    bar(self, "wood", 1, front, x0 + 0.08, 0.08, z1 + LAYER * 3, x1 - 0.08, high - 0.08, z1 + LAYER * 3, 0.11)
    for _, band in ipairs({ { x0, 0, x1, 0.13 }, { x0, high - 0.13, x1, high }, { x0, 0, x0 + 0.12, high }, { x1 - 0.12, 0, x1, high } }) do
        plate(self, "wood", 3, front, band[1], band[2], band[3], band[4], z1 + LAYER * 4)
        plate(self, "wood", 1, front, band[1] + 0.02, band[2] + 0.02, band[3] - 0.02, band[4] - 0.02, z1 + LAYER * 5)
    end
    for _, band in ipairs({ { x0, x1, z0, z0 + 0.12 }, { x0, x1, z1 - 0.12, z1 }, { x0, x0 + 0.12, z0, z1 }, { x1 - 0.12, x1, z0, z1 } }) do
        lie(self, "wood", 3, light, band[1], band[2], band[3], band[4], high + LAYER * 2)
        lie(self, "wood", 1, light, band[1] + 0.02, band[2] - 0.02, band[3] + 0.02, band[4] - 0.02, high + LAYER * 3)
    end
end

-- A standing brazier: a flared bronze cup with a pointed rim on a slim dark column, a tall flame in it.
-- Its drawn flame's outline as { across, up }, a main tongue drawn aside and a small one on either side.
local FLAME = { { -0.5, 0 }, { 0.5, 0 }, { 0.95, 0.2 }, { 0.92, 0.5 }, { 0.62, 0.36 }, { 0.6, 0.62 }, { 0.3, 1 }, { 0.12, 0.72 }, { -0.35, 0.58 }, { -0.5, 0.38 }, { -0.9, 0.52 }, { -0.95, 0.2 } }

function Things.brazier(self, x, z)
    local cx, cz, bright = x + 0.5, z + 0.6, { 1, 1, 1 }
    turned(self, "gold", cx, 0, cz, { { 0.21, 0, 3 }, { 0.21, 0.05, 1 }, { 0.14, 0.1, 2 }, { 0.08, 0.19, 2 }, { 0.08, 0.22 } }, 14)
    turned(self, "iron", cx, 0.18, cz, { { 0.075, 0, 2 }, { 0.06, 0.25, 2 }, { 0.075, 0.54 } }, 10)
    turned(self, "gold", cx, 0.7, cz, { { 0.1, 0, 1 }, { 0.1, 0.05, 3 }, { 0.12, 0.09, 2 }, { 0.22, 0.17, 3 }, { 0.225, 0.19, 1 }, { 0.24, 0.27, 0 }, { 0.255, 0.3 } }, 14)
    local rim, light = 1, self:light(cx, 0.7, cz + 0.4)
    disc(self, "gold", 3, light, cx, rim, cz, 0.255, 14); disc(self, "fire", 2, bright, cx, rim + LAYER, cz, 0.21, 14)
    -- A point at the front of the rim and one at either side.
    for _, at in ipairs({ { 0, 0.262, 0.1 }, { -0.235, 0.06, 0.055 }, { 0.235, 0.06, 0.055 } }) do
        for ring, look in ipairs({ { 1, 3 }, { 0.66, 0 } }) do
            local wide, px, front = at[3] * look[1], cx + at[1], cz + at[2] + ring * LAYER
            polygon(self, "gold", look[2], light, { { px - wide, rim - 0.03, front }, { px, rim - 0.03 - at[3] * look[1], front }, { px + wide, rim - 0.03, front }, { px, rim + 0.12 * look[1], front } })
        end
    end
    if Paint.burns(self, cx, rim + 0.09, cz + 0.13, 1, 0.22) then return end
    for ring, look in ipairs({ { 1, 3 }, { 0.86, 2 }, { 0.62, 1 }, { 0.36, 0 } }) do
        local front, base = cz + 0.04 + ring * 0.02, { cx, rim + 0.25 * look[1], cz + 0.04 + ring * 0.02 }
        for index, from in ipairs(FLAME) do
            local to = FLAME[index % #FLAME + 1]
            local function at(point) return { cx + point[1] * 0.25 * look[1], rim + 0.01 + point[2] * 0.9 * look[1], front, 0.55 * point[2] * look[1] } end
            polygon(self, "fire", look[2], bright, { base, at(from), at(to) })
        end
    end
end

-- A high-backed throne on a step. `wide` is one cell, or two for a pair of rulers.
local function throne(self, x, z, wide)
    local cx, back = x + wide / 2, z - 0.25
    local half = wide == 1 and 0.4 or 0.72
    box(self, "trim", cx - half - 0.12, cx + half + 0.12, 0, 0.12, back - 0.1, z + 0.97, 1, 2)
    local light = self:light(cx, 1, z + 0.8)
    -- The back: gilt frame, a peak over it, red cushion.
    local function panel(role, shade, inset, at)
        polygon(self, role, shade, light, { { cx - half + inset, 0.12, at }, { cx + half - inset, 0.12, at }, { cx + half - inset, 1.35 - inset, at }, { cx + half * 0.45, 1.6 - inset, at },
            { cx, 1.8 - inset * 1.4, at }, { cx - half * 0.45, 1.6 - inset, at }, { cx - half + inset, 1.35 - inset, at } })
    end
    panel("gold", 3, 0, back + 0.1); panel("gold", 1, 0.03, back + 0.1 + LAYER); panel("cloth", 3, 0.12, back + 0.1 + LAYER * 2); panel("cloth", 2, 0.15, back + 0.1 + LAYER * 3)
    for row = 0, 2 do for column = -1, 1 do Paint.round(self, "gold", 0, light, cx + column * half * 0.45, 0.72 + row * 0.24, back + 0.1 + LAYER * 4, 0.028, 6) end end
    box(self, "gold", cx - half, cx + half, 0.12, 0.5, back + 0.12, z + 0.72, 2, 2)
    Paint.lie(self, "cloth", 3, light, cx - half + 0.12, cx + half - 0.12, back + 0.14, z + 0.72, 0.55); plate(self, "cloth", 2, light, cx - half + 0.12, 0.42, cx + half - 0.12, 0.55, z + 0.73)
    Paint.lie(self, "cloth", 1, light, cx - half + 0.16, cx + half - 0.16, back + 0.2, z + 0.68, 0.55 + LAYER)
    for _, side in ipairs({ -1, 1 }) do
        local arm = cx + side * (half - 0.05)
        box(self, "gold", arm - 0.08, arm + 0.08, 0.12, 0.78, back + 0.12, z + 0.76, 0, 1, 0.02)
        Paint.ball(self, "gold", arm, 0.74, z + 0.68, 0.085, { 2, 1, 0 }, 10)
    end
end
function Things.throne(self, x, z) throne(self, x, z, 1) end
function Things.throne_left(self, x, z) throne(self, x, z, 2) end
local function none() end
Things.throne_right = none
-- What lies under a throne's back is what lies beside it.
function Things.throne_top(self, x, z, cell_x, cell_z)
    if self:kind(cell_x - 1, cell_z) == "carpet" or self:kind(cell_x + 1, cell_z) == "carpet" or self:kind(cell_x - 1, cell_z) == "border" then Things.carpet(self, x, z, cell_x, cell_z) end
end
Things.throne_top_left, Things.throne_top_right = Things.throne_top, Things.throne_top

-- The counter, crate and brazier of the villages' houses (love/render/stage_furniture.lua), which are single things of a plan there.
Things.HOUSE = {}
for name, model in pairs({ bench = "counter", crate = "crate", brazier = "brazier" }) do
    Things.HOUSE[name] = function(builder, thing)
        -- Pieces that touch are one piece.
        local function kind(_, x, z)
            x, z = thing.x + x, thing.z + z
            for _, other in ipairs(builder.stage.things) do
                if other.kind == name and x >= other.x and x < other.x + other.width and z >= other.z and z < other.z + other.length then return model end
            end
            return "floor"
        end
        local room = setmetatable({ kind = kind }, { __index = builder })
        for z = 0, thing.length - 1 do for x = 0, thing.width - 1 do Things[model](room, thing.x + x, thing.z + z, x, z) end end
    end
end

-- What grows, and what is no thing at all ------------------------------------------------------------------------

-- A fir, and the stump an axe leaves of it.
function Things.fir(self, x, z)
    local cx, cz, size = x + 0.5, z + 0.58, 0.9 + 0.16 * chance(x, z, 161)
    turned(self, "wood", cx, 0, cz, { { 0.1, 0, 3 }, { 0.09, 0.3, 3 } }, 8)
    for tier, bough in ipairs({ { 0.14, 0.44, 0.7 }, { 0.46, 0.36, 1 }, { 0.78, 0.26, 1.36 } }) do
        local sides, light = 14, self:light(cx, bough[1] * size, cz + 0.4)
        for step = 0, sides - 1 do
            local function rim(index)
                local angle, out = -(index + tier * 0.5) * 2 * math.pi / sides, (index % 2 == 0 and 1 or 0.74) * bough[2] * size
                return { cx + math.cos(angle) * out, (bough[1] + (index % 2 == 0 and 0 or 0.08)) * size, cz + math.sin(angle) * out }
            end
            local across = math.cos(-(step + 0.5 + tier * 0.5) * 2 * math.pi / sides)
            polygon(self, "leaf", across < -0.3 and 1 or across < 0.55 and 2 or 3, light, { rim(step), rim(step + 1), { cx, bough[3] * size, cz } })
        end
    end
end
function Things.stump(self, x, z) StageFelling.trunk(self, { x = x, y = 0, z = z }) end

-- Ice hung across the way, from vault to floor.
function Things.icicles(self, x, z)
    for index = 0, 4 do Paint.spike(self, "glass", x + 0.12 + index * 0.19, 0, z + 0.4 + 0.3 * chance(x + index, z, 162), 0.09, 0.8 + 0.5 * chance(x, index, 163), 0, 0, { 0, 0, 1 }) end
end

-- Mist lying in billows: FFA draws it as rows of scallops, one lapping over the next.
function Things.haze(self, x, z)
    local light = scaled(self:light(x + 0.5, 0.2, z + 0.5), 0.92)
    lie(self, "glow", 0, light, x, x + 1, z, z + 1, LAYER * 2)
    for row = 0, 1 do
        for puff = 0, 1 do
            local cx, cz = x + 0.25 + puff * 0.5, z + 0.3 + row * 0.46
            local across, deep = 0.25, 0.17 + 0.04 * chance(x * 2 + puff, z * 2 + row, 171)
            disc(self, "glow", 2, scaled(light, 1.05), cx, LAYER * 3, cz + 0.05, across, 12, deep); disc(self, "glow", 1, light, cx, LAYER * 4, cz + 0.015, across * 0.98, 12, deep)
            disc(self, "glow", 0, light, cx, LAYER * 5, cz - 0.05, across * 0.94, 12, deep)
        end
    end
end

return Things
