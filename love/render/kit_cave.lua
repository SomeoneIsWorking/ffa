-- The things only FFA's caves and mines have, each modelled as what it is (see love/render/kit_things.lua).
local Paint = require("love.render.kit_paint")
local Rock = require("love.render.kit_rock")
local StageMarsh = require("love.render.stage_marsh")
local StageRemains = require("love.render.stage_remains")

local Cave = {}

local LAYER, chance, scaled, plate, lie, box, polygon = Paint.LAYER, Paint.chance, Paint.scaled, Paint.plate, Paint.lie, Paint.box, Paint.polygon
local disc, bar = Paint.disc, Paint.bar

-- Pits. FFA draws a pit's sides with the pictures of its walls, turned to face the hole: which of them lie so, and to
-- which side the hole is.
Cave.PIT = 0.95
local SUNKEN = { chasm = true, water = true, lava = true }
local TOWARD = { [0x16] = { 1, 1 }, [0x01] = { 0, 1 }, [0x04] = { 0, 1 }, [0x05] = { -1, 1 }, [0x10] = { 1, 0 }, [0x40] = { 1, 0 }, [0x15] = { -1, 0 }, [0x45] = { -1, 0 },
    [0x50] = { 1, -1 }, [0x51] = { 0, -1 }, [0x54] = { 0, -1 }, [0x55] = { -1, -1 } }
-- By the cell's number in the room: "side" where rock goes down, "well" what it goes down to, bridges over it included.
function Cave.pits(self, width, depth)
    local pits, reached = {}, {}
    local function side(x, z)
        if x < 1 or z < 1 or x > width - 2 or z > depth - 2 then return nil end
        return self:kind(x, z) == "wall" and TOWARD[self:tile(x, z)] or nil
    end
    for z = 1, depth - 2 do
        for x = 1, width - 2 do
            local to = side(x, z)
            if to and SUNKEN[self:kind(x + to[1], z + to[2])] then pits[z * width + x] = "side"; reached[#reached + 1] = { x + to[1], z + to[2] } end
        end
    end
    while #reached > 0 do
        local x, z = unpack(table.remove(reached))
        local kind, at = self:kind(x, z), z * width + x
        if not pits[at] and (SUNKEN[kind] or kind == "bridge_across" or kind == "bridge_down") then
            pits[at] = "well"
            for _, step in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do reached[#reached + 1] = { x + step[1], z + step[2] } end
        end
    end
    return pits
end

function Cave.pitside(self, x, z, cell_x, cell_z)
    local to = TOWARD[self:tile(cell_x, cell_z)]
    Rock.side(self, "wall", x, z, Cave.PIT, function(u, v)
        local across, down = to[1] > 0 and u or to[1] < 0 and 1 - u or 1, to[2] > 0 and v or to[2] < 0 and 1 - v or 1
        return math.min(across, down)
    end, { 1, 2, 2, 2 })
end

-- Whether a cell beside this one goes on with the same thing, or is past the room's edge.
local function joining(self, cell_x, cell_z, kind)
    return function(dx, dz)
        local beside = self:kind(cell_x + dx, cell_z + dz)
        return beside == kind or beside == "outside"
    end
end

function Cave.boulder(self, x, z)
    Paint.boulder(self, "wall", x + 0.5, 0, z + 0.55, 0.44, 0.82, x * 3 + z, { 2, 1, 0 })
    Paint.boulder(self, "wall", x + 0.16, 0, z + 0.86, 0.13, 0.18, x + z * 5, { 2, 1, 0 })
end

-- The broad-leaved plant a sickle cuts, the marsh's own.
function Cave.bigleaf(self, x, z) StageMarsh.marshleaf(self, { x = x, y = 0, z = z }) end

-- Two worn lumps of rock, a tall one behind and a low one before it, round-headed.
function Cave.outcrop(self, x, z)
    local seed = x * 5 + z
    Paint.boulder(self, "wall", x + 0.63, 0, z + 0.48, 0.25, 0.96, seed, { 2, 1, 0 })
    Paint.boulder(self, "wall", x + 0.34, 0, z + 0.7, 0.28, 0.54, seed + 3, { 2, 1, 0 })
    Paint.boulder(self, "wall", x + 0.8, 0, z + 0.82, 0.13, 0.22, seed + 5, { 2, 1, 0 })
end

-- A limb along { x, height, z, thickness } points of the cell.
local function limb(self, role, x, z, inks, points)
    local spine = {}
    for index, point in ipairs(points) do spine[index] = { x + point[1], point[2], z + point[3], point[4] } end
    StageRemains.limb(self, Paint.SWATCH[role], scaled(self:light(x + 0.5, 0.5, z + 0.9), 1.1), spine, inks)
end

-- Two tusks out of the ground, a great one and a small, curving toward each other.
function Cave.fang(self, x, z)
    limb(self, "bone", x, z, { 0, 0, 2 }, { { 0.68, -0.05, 0.72, 0.17 }, { 0.76, 0.24, 0.7, 0.155 }, { 0.75, 0.5, 0.66, 0.12 }, { 0.65, 0.76, 0.62, 0.075 }, { 0.5, 0.96, 0.58, 0.008 } })
    limb(self, "bone", x, z, { 0, 0, 2 }, { { 0.28, -0.04, 0.78, 0.12 }, { 0.22, 0.16, 0.77, 0.105 }, { 0.23, 0.34, 0.75, 0.075 }, { 0.32, 0.54, 0.72, 0.008 } })
end

function Cave.pebbles(self, x, z)
    for index, at in ipairs({ { 0.36, 0.3, 0.17 }, { 0.7, 0.56, 0.14 }, { 0.3, 0.7, 0.12 }, { 0.66, 0.86, 0.09 } }) do
        Paint.boulder(self, "wall", x + at[1], 0, z + at[2], at[3], at[3] * 0.6, x + z * 3 + index, { 2, 1, 0 })
    end
end

-- A creeper an axe cuts through: a thick stem along the ground from the south-west, its shoots reaching up out of it.
local SHOOTS = {
    { 0.09, { 0.12, 0.05, 0.86 }, { 0.4, 0.14, 0.68 }, { 0.68, 0.3, 0.5 }, { 0.92, 0.6, 0.4 } }, { 0.06, { 0.4, 0.14, 0.66 }, { 0.34, 0.45, 0.56 }, { 0.44, 0.72, 0.5 }, { 0.3, 0.92, 0.48 } },
    { 0.055, { 0.3, 0.1, 0.72 }, { 0.14, 0.3, 0.64 }, { 0.16, 0.5, 0.58 }, { 0.05, 0.62, 0.56 } }, { 0.055, { 0.58, 0.24, 0.56 }, { 0.6, 0.55, 0.48 }, { 0.74, 0.74, 0.44 }, { 0.68, 0.98, 0.42 } },
    { 0.05, { 0.5, 0.16, 0.66 }, { 0.68, 0.14, 0.8 }, { 0.82, 0.24, 0.84 }, { 0.95, 0.16, 0.9 } }, { 0.045, { 0.34, 0.1, 0.74 }, { 0.42, 0.1, 0.9 }, { 0.56, 0.14, 0.95 }, { 0.64, 0.05, 0.98 } },
}
function Cave.creeper(self, x, z)
    local turned = chance(x, z, 217) < 0.4
    for shoot, look in ipairs(SHOOTS) do
        local points = {}
        for joint = 2, #look do
            local at, stray = look[joint], 0.08 * (chance(x + shoot, z + joint, 218) - 0.5)
            points[joint - 1] = { (turned and 1 - at[1] or at[1]) + stray, at[2], at[3], joint == #look and 0.006 or look[1] * (1.15 - 0.2 * (joint - 2)) }
        end
        limb(self, "leaf", x, z, { 0, 1, 2 }, points)
    end
end

-- Dry grass or matted fern on the floor, thick and leaning, thinning out at its edge.
function Cave.straw(self, x, z, cell_x, cell_z)
    local light, joins = self:light(x + 0.5, 0, z + 0.5), joining(self, cell_x, cell_z, "straw")
    Rock.lay(self, "leaf", 3, 1, Rock.patch(x, z, LAYER * 2, joins))
    Rock.lay(self, "leaf", 2, 1, Rock.patch(x, z, LAYER * 3, joins, 0.04))
    for row = 0, 5 do
        for blade = 0, 7 do
            local seed_x, seed_z = x * 8 + blade, z * 6 + row
            local cx, cz = x + (blade + 0.5 * (row % 2)) / 8 + 0.06 * chance(seed_x, seed_z, 214), z + (row + 0.6 + 0.4 * chance(seed_x, seed_z, 215)) / 6
            local high, lean = 0.12 + 0.2 * chance(seed_x, seed_z, 211), (chance(math.floor(seed_x / 3), math.floor(seed_z / 2), 212) - 0.4) * 0.3
            polygon(self, "leaf", chance(seed_x, seed_z, 213) > 0.4 and 1 or 0, light, { { cx - 0.045, 0.02, cz }, { cx + 0.045, 0.02, cz }, { cx + lean, high, cz - 0.02, 0.4 } })
        end
    end
end

-- A drift of pale sand, or of snow, blown into the cave.
function Cave.sand(self, x, z, cell_x, cell_z)
    local light, joins = self:light(x + 0.5, 0, z + 0.5), joining(self, cell_x, cell_z, "sand")
    for index, look in ipairs({ { 2, 0, 0.96 }, { 1, 0.03, 0.78 }, { 1, 0.1, 0.86 } }) do
        Rock.lay(self, "bone", look[1], look[3], Rock.patch(x, z, LAYER * (1 + index), joins, look[2]))
    end
    for ripple = 0, 2 do
        local a, c = x + 0.1 + 0.4 * chance(x + ripple, z, 216), z + 0.24 + ripple * 0.27
        bar(self, "bone", 2, scaled(light, 1.1), a, LAYER * 5, c, a + 0.2, LAYER * 5, c - 0.03, 0.03, true); bar(self, "bone", 2, scaled(light, 1.1), a + 0.2, LAYER * 5, c - 0.03, a + 0.42, LAYER * 5, c + 0.02, 0.03, true)
        bar(self, "bone", 1, light, a, LAYER * 5, c + 0.03, a + 0.2, LAYER * 5, c, 0.02, true)
    end
end

-- Molten rock a little under the floor: dark plates of crust adrift on it, the fire showing between them.
function Cave.lava(self, x, z, cell_x, cell_z)
    local bright, y = { 1, 1, 1 }, self:sunk(cell_x, cell_z, -0.1)
    lie(self, "fire", 1, bright, x, x + 1, z, z + 1, y)
    for crust = 0, 3 do
        local seed_x, seed_z = x * 2 + crust % 2, z * 2 + math.floor(crust / 2)
        local cx, cz = x + 0.25 + (crust % 2) * 0.5, z + 0.25 + math.floor(crust / 2) * 0.5
        for ring, look in ipairs({ { 2, 0.3, 1 }, { 3, 0.235, 1.6 } }) do
            local points = {}
            for step = 0, 6 do
                local angle, out = -step * 2 * math.pi / 7, look[2] * (0.72 + 0.42 * chance(seed_x + step, seed_z, 231))
                points[#points + 1] = { cx + math.cos(angle) * out, y + LAYER * ring, cz + math.sin(angle) * out * 0.9 }
            end
            polygon(self, "fire", look[1], scaled(bright, look[3]), points)
        end
    end
    if chance(x, z, 235) > 0.5 then
        local cx, cz = x + 0.5, z + 0.5 * chance(z, x, 236) + 0.25
        disc(self, "fire", 1, bright, cx, y + LAYER * 3, cz, 0.08, 8); disc(self, "fire", 0, bright, cx - 0.01, y + LAYER * 4, cz - 0.01, 0.045, 6)
    end
    if y > -0.2 then Rock.crumbs(self, x, z, joining(self, cell_x, cell_z, "lava")) end
end

-- A sheet of ice over the floor, scored by whatever has slid on it.
function Cave.ice(self, x, z, cell_x, cell_z)
    local light, joins = self:light(x + 0.5, 0, z + 0.5), joining(self, cell_x, cell_z, "ice")
    Rock.lay(self, "glass", 2, 1, Rock.patch(x, z, LAYER, joins)); Rock.lay(self, "glass", 1, 1.06, Rock.patch(x, z, LAYER * 2, joins, 0.035))
    local cx, cz = x + 0.3 + 0.4 * chance(x, z, 244), z + 0.3 + 0.4 * chance(z, x, 244)
    if chance(x, z, 245) > 0.72 then disc(self, "glass", 0, scaled(light, 0.92), cx, LAYER * 3, cz, 0.16 + 0.14 * chance(x, z, 246), 7, 0.13) end
    for streak = 0, 1 do
        local a, c = x + 0.08 + 0.55 * chance(x + streak, z, 241), z + 0.35 + 0.5 * chance(x, z + streak, 242)
        local long = 0.14 + 0.2 * chance(x + streak, z + streak, 247)
        bar(self, "glass", 0, light, a, LAYER * 4, c, a + long, LAYER * 4, c - long * 0.9, 0.05, true)
    end
    if chance(x, z, 243) > 0.75 then
        bar(self, "glass", 2, light, x + 0.2, LAYER * 4, z + 0.2, x + 0.5, LAYER * 4, z + 0.42, 0.025, true); bar(self, "glass", 2, light, x + 0.5, LAYER * 4, z + 0.42, x + 0.62, LAYER * 4, z + 0.8, 0.02, true)
        bar(self, "glass", 2, light, x + 0.5, LAYER * 4, z + 0.42, x + 0.82, LAYER * 4, z + 0.36, 0.018, true)
    end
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

-- Flowers of the dark: round heads of petals over a few leaves.
function Cave.blossoms(self, x, z)
    local light = self:light(x + 0.5, 0.2, z + 0.7)
    for index, at in ipairs({ { 0.72, 0.24, 0.17 }, { 0.26, 0.42, 0.19 }, { 0.72, 0.62, 0.18 }, { 0.28, 0.82, 0.16 } }) do
        local cx, cz, size, y = x + at[1], z + at[2], at[3], 0.16 + 0.1 * chance(x + index, z, 263)
        for _, side in ipairs({ -1, 1 }) do
            polygon(self, "leaf", 2, light, { { cx, LAYER, cz + 0.04 }, { cx + side * size * 1.5, 0.05, cz + 0.12 }, { cx + side * size * 0.8, 0.07, cz - 0.06 } })
        end
        bar(self, "leaf", 2, light, cx, 0, cz, cx, y, cz, 0.05)
        for petal = 0, 4 do
            local angle = (petal + 0.3 * index) * 2 * math.pi / 5
            local px, pz = cx + math.cos(angle) * size * 0.6, cz + math.sin(angle) * size * 0.55
            disc(self, "bone", 3, light, px, y, pz, size * 0.56, 9)
            disc(self, "bone", 0, light, px, y + LAYER, pz, size * 0.42, 9)
        end
        disc(self, "gold", 1, light, cx, y + LAYER * 2, cz, size * 0.32, 8)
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
    local function bright(first, step) local count = 0; for index = 0, 15 do if pixels[first + index * step + 1] == 0 then count = count + 1 end end return count >= 2 end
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
    -- Where it ends against a rail that runs past, it goes on to meet that.
    for _, way in ipairs({ { "west", -1, 0, "east" }, { "east", 1, 0, "west" }, { "north", 0, -1, "south" }, { "south", 0, 1, "north" } }) do
        if to[way[1]] and self:kind(cell_x + way[2], cell_z + way[3]) == "rail" and not runs(self, self:tile(cell_x + way[2], cell_z + way[3]))[way[4]] then
            track({ { 0.5 + way[2] * 0.5, 0.5 + way[3] * 0.5 }, { 0.5 + way[2] * 0.76, 0.5 + way[3] * 0.76 } })
        end
    end
end

-- Bridges of planks on ropes over the dark or the water below: `across` runs west to east.
local function bridge(self, x, z, cell_x, cell_z, across)
    local light = self:light(x + 0.5, 0.1, z + 0.5)
    local beside = across and self:kind(cell_x, cell_z - 1) or self:kind(cell_x - 1, cell_z)
    local deep = self:sunk(cell_x, cell_z, 0)
    if beside == "water" then
        local area = { level = deep < 0 and deep + 0.12 or -0.2, kind = "water" }
        self.water_tops[#self.water_tops + 1] = { x = x, z = z, cell = { area = area }, area = area }
    elseif deep < 0 and beside == "lava" then Cave.lava(self, x, z, cell_x, cell_z)
    else lie(self, "wall", 3, { 0, 0, 0 }, x, x + 1, z, z + 1, deep < 0 and deep or -1.7) end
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
