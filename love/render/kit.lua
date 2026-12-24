-- The room kit: a dungeon room (love/world/dungeon.lua) built from FFA's live tiles. This owner knows the room's cells,
-- its heights and its light, builds the shell, walls that are dark on top and lit on the side one looks at and the four ways out, and
-- hands every other tile to the model of the thing it shows (love/render/kit_things.lua, kit_cave.lua).
local KitCave = require("love.render.kit_cave")
local KitDoors = require("love.render.kit_doors")
local KitDressing = require("love.render.kit_dressing")
local KitFloors = require("love.render.kit_floors")
local KitHangings = require("love.render.kit_hangings")
local KitRock = require("love.render.kit_rock")
local KitThings = require("love.render.kit_things")
local KitWalls = require("love.render.kit_walls")
local Paint = require("love.render.kit_paint")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local Kit = {}

local WIDTH, DEPTH = 10, 8
-- The near wall is low so that the room is seen over it; the far one is high, and the side walls run down between them.
local LOW, SOLE, INNER, RIM = 0.42, 0.22, 0.95, 0.17
local HEIGHTS = { ashlar = 2.6, brick = 2.6, panel = 2.6, hull = 2.6, marble = 2.7, rock = 2.3, ice = 2.3, crystal = 2.3, bark = 2.5 }
local WATER, CHASM = -0.2, -1.7
local LAYER = Paint.LAYER
-- Walls with no masonry on top but their own stuff, and the colour of it.
local ROUGH = { rock = "wall", crystal = "wall", ice = "bone", bark = "wood" }
-- How bright a room is away from every flame, by the hour its look names.
local AMBIENT = { day = { 0.90, 0.88, 0.86 }, dusk = { 0.78, 0.75, 0.76 }, dark = { 0.66, 0.64, 0.70 } }
local GLOW = { brazier = { 0.30, 0.24, 0.10, height = 1, reach = 5.5 }, torch = { 0.30, 0.24, 0.10, height = 1.5, reach = 4.5, before = 0.9 },
    ooze = { 0.05, 0.12, 0.03, height = 0.1, reach = 2 }, candles = { 0.2, 0.16, 0.06, height = 0.8, reach = 3, before = 0.8 }, window = { 0.15, 0.18, 0.22, height = 0.4, reach = 3.6, before = 1.3 },
    lava = { 0.34, 0.12, 0, height = 0.1, reach = 2.6 }, obelisk = { 0.06, 0.14, 0.2, height = 0.5, reach = 2.4 }, sparks = { 0.24, 0.2, 0.06, height = 0.4, reach = 2 },
    fissure = { 0.3, 0.13, 0.02, height = 1.1, reach = 3.4, before = 0.8 }, embers = { 0.24, 0.09, 0, height = 0.1, reach = 1.9 }, gems = { 0.05, 0.12, 0.17, height = 0.9, reach = 2.6, before = 0.8 },
    runes = { 0.12, 0.06, 0.2, height = 1.1, reach = 3, before = 0.8 }, circle_nw = { 0.08, 0.1, 0.24, height = 0.1, reach = 3 } }
for kind, glow in pairs(KitHangings.glow) do GLOW[kind] = glow end
-- What stands on the floor and shades it round its foot.
local STANDING = { statue = true, pillar = true, pot = true, stool = true, ["table"] = true, bed = true, bedfoot = true, brazier = true, counter = true, crate = true,
    throne = true, throne_left = true, throne_right = true, obelisk = true, post = true, tablet = true, tablet_left = true, tablet_right = true, block = true,
    coffin = true, orb = true, idol = true, boulder = true, bigleaf = true, creeper = true, outcrop = true, fang = true, fir = true }
local BLOCKING = { wall = true, shut = true }
local CORNER, CORNER_REACH = 0.24, 0.45
Kit.LOW, Kit.WATER, Kit.CHASM = LOW, WATER, CHASM

Kit.ROUGH = ROUGH

local Builder = {}
Builder.__index = Builder

-- The tile and the thing of a cell of the room, counted from its north-west corner; nothing outside it.
-- The pools of a room keep the shape of their tiles (love/render/stage_bends.lua).
function Builder:bend() return false end

function Builder:tile(x, z)
    if x < 0 or z < 0 or x >= WIDTH or z >= DEPTH then return nil end
    return self.live[z * WIDTH + x + 1]
end

function Builder:kind(x, z)
    local tile = self:tile(x, z)
    if not tile then return "outside" end
    local kind = self.pits[z * WIDTH + x] == "side" and "pitside" or self.kit.tiles[tile] or "floor"
    -- What stands in a sump (`mire`), and what burns whoever walks on it (`burn`), is the dungeon's own: mud, molten rock or ooze.
    return kind == "mud" and self.kit.look.mire or kind == "lava" and self.kit.look.burn or kind
end

-- Whether a cell is wall from floor to top: a door in the far wall is an arch in it, the others stand in gaps.
function Builder:walled(x, z)
    return z == 0 or self:kind(x, z) == "wall"
end

-- How high the wall stands at a row of a cell; between the far wall and the near one it runs down.
function Builder:wall_height(x, z, down)
    if z == 0 then return self.high end
    if z == DEPTH - 1 then return LOW end
    if x == 0 or x == WIDTH - 1 then return self.high + (LOW - self.high) * (z - 1 + down) / (DEPTH - 2) end
    return INNER
end

-- In world coordinates, for light and for the water's banks.
function Builder:height(x, z)
    local cell_x, cell_z = math.floor(x) - self.x0, math.floor(z) - self.z0
    local kind = self:kind(cell_x, cell_z)
    if self.pits[cell_z * WIDTH + cell_x] == "well" then return -KitCave.PIT end
    if BLOCKING[kind] then return self:wall_height(cell_x, cell_z, z % 1) end
    return kind == "water" and WATER or kind == "chasm" and CHASM or 0
end

-- How deep something sunken lies: `level` in an open floor, further down in a pit with sides of its own.
function Builder:sunk(x, z, level)
    return self.pits[z * WIDTH + x] == "well" and math.min(level, -KitCave.PIT) or level
end

function Builder:light(x, y, z)
    local glow = { 0, 0, 0 }
    for _, lamp in ipairs(self.lamps) do
        local dx, dy, dz = x - lamp.x, (y - lamp.y) * 0.8, z - lamp.z
        local near = 1 - math.sqrt(dx * dx + dy * dy + dz * dz) / lamp.glow.reach
        for channel = 1, 3 do glow[channel] = math.max(glow[channel], lamp.glow[channel] * near) end
    end
    local shade = 1
    for step = 0, 7 do
        local angle = step * math.pi / 4
        local at_x, at_z = x + math.cos(angle) * CORNER_REACH, z + math.sin(angle) * CORNER_REACH
        local height = self:height(at_x, at_z)
        local kind = self:kind(math.floor(at_x) - self.x0, math.floor(at_z) - self.z0)
        if STANDING[kind] and math.abs(at_x % 1 - 0.5) < 0.42 and at_z % 1 > 0.1 then height = math.max(height, 0.5) end
        if height > y + 0.3 then shade = shade - CORNER / 4 end
    end
    local light = {}
    for channel = 1, 3 do light[channel] = math.min(1.05, shade * (self.ambient[channel] + glow[channel])) end
    return light
end

-- The dark top of one wall cell, with a lit rim along every side that has the room beyond it.
local function wall_top(self, x, z)
    local wx, wz = self.x0 + x, self.z0 + z
    local function y(down) return self:wall_height(x, z, down) end
    local function lie(role, shade, light, a, b, c, d, lift)
        Paint.polygon(self, role, shade, light, { { wx + a, y(d) + lift, wz + d }, { wx + b, y(d) + lift, wz + d }, { wx + b, y(c) + lift, wz + c }, { wx + a, y(c) + lift, wz + c } })
    end
    local rough = ROUGH[self.kit.look.wall]
    if rough then
        KitRock.top(self, rough, wx, wz, y, function(u, v)
            -- Only rock with rock all round it, and as high, rises.
            for _, side in ipairs({ { -0.1, -0.1 }, { 0.1, -0.1 }, { -0.1, 0.1 }, { 0.1, 0.1 } }) do
                local at_x, at_z = x + u + side[1], z + v + side[2]
                local near_x, near_z = math.floor(at_x), math.floor(at_z)
                if self:kind(near_x, near_z) == "outside" or not self:walled(near_x, near_z) then return false end
                if math.abs(self:wall_height(near_x, near_z, at_z % 1) - y(v)) > 0.15 then return false end
            end
            return true
        end)
    else lie("wall", 3, { 0.72, 0.68, 0.7 }, 0, 1, 0, 1, 0) end
    for row = 0, rough and -1 or 2 do
        for column = 0, 1 do
            local shade = 0.33 + 0.1 * Paint.chance(wx * 2 + column, wz * 3 + row, 76)
            local a = column / 2 + (row % 2) * 0.12
            lie("wall", 2, { shade, shade * 0.95, shade }, a + 0.03, math.min(1, a + 0.45), row / 3 + 0.03, row / 3 + 0.31, LAYER)
        end
    end
    local function room(dx, dz)
        local kind = self:kind(x + dx, z + dz)
        return kind ~= "outside" and z + dz >= 0 and not self:walled(x + dx, z + dz)
    end
    local north, south, west, east = room(0, -1), room(0, 1), room(-1, 0), room(1, 0)
    local light = self:light(wx + 0.5, 3.2, wz + 0.5)
    local function rim(a, b, c, d, along)
        if rough then
            local first, low = along and wx + a or wz + c, along and (c > 0 or d >= 1) or not along and a > 0
            local salt = along and wz * 2 + (low and 1 or 0) or wx * 2 + (low and 1 or 0) + 500
            local span = along and b - a or d - c
            KitRock.brow(self, rough, light, first, salt, function(run, out, lift)
                local px, pz
                if along then px, pz = a + run * span, low and d + out or c - out else px, pz = low and b + out or a - out, c + run * span end
                return { wx + px, y(math.max(0, math.min(1, pz))) + LAYER * (1 + lift), wz + pz }
            end, RIM)
            return
        end
        lie("trim", 3, light, a, b, c, d, LAYER * 2)
        if along then lie("trim", 2, light, a, b, c + 0.03, d - 0.03, LAYER * 3); lie("trim", 1, light, a, b, c + 0.03, c + 0.07, LAYER * 4)
        else lie("trim", 2, light, a + 0.03, b - 0.03, c, d, LAYER * 3); lie("trim", 1, light, a + 0.03, a + 0.07, c, d, LAYER * 4) end
    end
    if north then rim(0, 1, 0, RIM, true) end
    if south then rim(0, 1, 1 - RIM, 1, true) end
    if west then rim(0, RIM, 0, 1, false) end
    if east then rim(1 - RIM, 1, 0, 1, false) end
    for _, corner in ipairs({ { -1, -1, 0, 0, north or west }, { 1, -1, 1 - RIM, 0, north or east }, { -1, 1, 0, 1 - RIM, south or west }, { 1, 1, 1 - RIM, 1 - RIM, south or east } }) do
        if not corner[5] and room(corner[1], corner[2]) then rim(corner[3], corner[3] + RIM, corner[4], corner[4] + RIM, true) end
    end
end

local function wall_face(self, x, z, low)
    local wx, wz = self.x0 + x, self.z0 + z + 1
    local high, broad = self:wall_height(x, z, 1), z == 0
    local dim = z == DEPTH - 1 and 0.5 or 1
    local function lit(at_x, y)
        local near = broad and math.max(self.x0 + 1.6, math.min(self.x0 + WIDTH - 1.6, at_x)) or at_x
        return Paint.scaled(self:light(near, y, wz + 0.6), dim * (broad and y > self.high - 0.45 and 0.86 or 1.08))
    end
    KitWalls[self.kit.look.wall](self, wx, low, high, wz, lit, broad and low == 0)
end

-- The floor of a cell, or what is instead of one.
local SUNKEN = { chasm = true, water = true, lava = true, ooze = true, stairs_down = true, grating = true, bridge_across = true, mud = true, hole = true, pitside = true }
local function ground(self, x, z, kind)
    local wx, wz = self.x0 + x, self.z0 + z
    if not SUNKEN[kind] then KitFloors[self.kit.look.floor](self, wx, wz) end
    if z == DEPTH - 1 then
        Paint.plate(self, "earth", 3, self:light(wx + 0.5, 0, wz + 0.5), wx, -SOLE, wx + 1, 0, wz + 1)
    end
end

-- Fills a chunk's solid vertices and its water from the live tiles of `art`.
function Kit.build(chunk, art, pause)
    chunk.solid, chunk.water_tops, chunk.water_falls, chunk.pools_wet = {}, {}, {}, {}
    chunk.live, chunk.pits = Kit.tiles(chunk, art), {}
    chunk.pits = KitCave.pits(chunk, WIDTH, DEPTH)
    chunk.lamps = {}
    local function lamp(kind, x, z)
        local glow = GLOW[kind]
        if glow then chunk.lamps[#chunk.lamps + 1] = { x = x + 0.5, y = glow.height, z = z + 0.5 + (glow.before or 0), glow = glow } end
    end
    for z = 0, DEPTH - 1 do
        for x = 0, WIDTH - 1 do lamp(chunk:kind(x, z), chunk.x0 + x, chunk.z0 + z) end
    end
    for _, thing in ipairs(chunk.kit.dressing) do lamp(thing.kind, chunk.x0 + thing.x + (thing.width - 1) / 2, chunk.z0 + thing.z) end
    for z = 0, DEPTH - 1 do
        for x = 0, WIDTH - 1 do
            local kind = chunk:kind(x, z)
            if chunk:walled(x, z) then
                wall_top(chunk, x, z)
                -- Down to the floor, or to the top of a lower wall that joins it.
                local low = z == DEPTH - 1 and -SOLE or chunk:walled(x, z + 1) and chunk:wall_height(x, z + 1, 0) or 0
                if chunk:wall_height(x, z, 1) - low > 0.03 then wall_face(chunk, x, z, low) end
            else
                ground(chunk, x, z, kind)
                local model = KitThings[kind] or KitCave[kind]
                if model then model(chunk, chunk.x0 + x, chunk.z0 + z, x, z) else assert(kind == "floor" or kind == "open" or kind == "shut", "nothing models a " .. kind) end
            end
            if pause then pause() end
        end
    end
    KitDoors.draw(chunk, ROUGH[chunk.kit.look.wall])
    for _, thing in ipairs(chunk.kit.dressing) do KitDressing.draw(chunk, thing) end
    return chunk
end

-- The room's live tiles, and the key that tells one state of them from another.
function Kit.tiles(chunk, art)
    local tiles = {}
    for z = 0, DEPTH - 1 do
        for x = 0, WIDTH - 1 do tiles[#tiles + 1] = TerrainArtGeometry.source_metatile(art, chunk.x0 + x, chunk.z0 + z) end
    end
    return tiles
end

function Kit.key(chunk, art) return table.concat(Kit.tiles(chunk, art), " ") end

-- The room's one chunk. `field` is what love/render/stage_geometry.lua shares with every chunk.
function Kit.chunk(field)
    local stage, sheet = field.stage, field.stage.sheets[1]
    local look = stage.kit.look
    local chunk = setmetatable({ pits = {}, sheet = sheet, kit = stage.kit, plants = {}, cells = {}, standing = {}, x0 = stage.x0, x1 = stage.x1, z0 = stage.z0, z1 = stage.z1,
        low = CHASM, high = HEIGHTS[look.wall], rough = ROUGH[look.wall], ambient = AMBIENT[look.hour or "dusk"], recolour = KitThings.RECOLOUR },
        { __index = function(_, name)
            local own = Builder[name]
            if own ~= nil then return own end
            return field[name]
        end })
    return chunk
end

-- The colours of a room's art: its look's palette for each role, and for the floor in FFA's own picture.
local PALETTES = { wall = "masonry", trim = "stone", wood = "timber", iron = "steel", gold = "spark", fire = "spark", cloth = "clay", bone = "ivory", glass = "lake", leaf = "ivy",
    earth = "stone", glow = "venom" }
function Kit.swatches(own)
    local colours = {}
    for role, id in pairs(Paint.SWATCH) do colours[id] = own[role] or PALETTES[role] end
    return colours
end

function Kit.colours(stage)
    local colours = {}
    for id = 0, Paint.FIRST - 1 do colours[id] = stage.kit.colours.floor or stage.kit.colours.earth or PALETTES.earth end
    for id, palette in pairs(Kit.swatches(stage.kit.colours)) do colours[id] = palette end
    for role in pairs(stage.kit.colours) do assert(role == "floor" or role == "water" or Paint.SWATCH[role], stage.name .. ": nothing is coloured as " .. role) end
    return colours
end

return Kit
