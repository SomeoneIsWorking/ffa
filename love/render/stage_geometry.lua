-- The mesh of a hand-designed stage (love/world/stage.lua): one tile block per cell showing FFA's own
-- pictures, with sunlight baked into the vertices. The camera looks due north and down, so only tops,
-- south faces and angled faces are built. A stage is built in chunks, which share one field: its heights,
-- pictures and light. What stands on it is love/render/stage_models.lua.
local Stage = require("love.world.stage")
local StageRecords = require("love.world.stage_records")
local StageSlopes = require("love.world.stage_slopes")
local StageBends = require("love.render.stage_bends")
local StageChasm = require("love.render.stage_chasm")
local StageCastle = require("love.render.stage_castle")
local StageCave = require("love.render.stage_cave")
local StageCrag = require("love.render.stage_crag")
local StageFelling = require("love.render.stage_felling")
local StageForest = require("love.render.stage_forest")
local StageFootbridge = require("love.render.stage_footbridge")
local StageLogBridge = require("love.render.stage_log_bridge")
local StageFringe = require("love.render.stage_fringe")
local StageFrost = require("love.render.stage_frost")
local StageFurniture = require("love.render.stage_furniture")
local StageGangway = require("love.render.stage_gangway")
local StageGrove = require("love.render.stage_grove")
local StageHeights = require("love.render.stage_heights")
local StageHighland = require("love.render.stage_highland")
local StageMarsh = require("love.render.stage_marsh")
local StageMire = require("love.render.stage_mire")
local StageMoat = require("love.render.stage_moat")
local StageModels = require("love.render.stage_models")
local StageSands = require("love.render.stage_sands")
local StageSkull = require("love.render.stage_skull")
local StageShore = require("love.render.stage_shore")
local StageSnow = require("love.render.stage_snow")
local StageTown = require("love.render.stage_town")
local StageRoom = require("love.render.stage_room")
local StageVillage = require("love.render.stage_village")
local StageMasonry = require("love.render.stage_masonry")
local StageVine = require("love.render.stage_vine")
local KitThings = require("love.render.kit_things")
local StageWorks = require("love.render.stage_works")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local StageGeometry = {}

-- A house's furniture: the kit's counters, crates and braziers, and the rest its own.
local FURNITURE = setmetatable(KitThings.HOUSE, { __index = StageFurniture })

local PICTURES = StageModels.PICTURES
StageGeometry.PICTURES = PICTURES
-- Pictures laid over something else, without the ground FFA draws round them.
StageGeometry.CUTOUTS = { PICTURES.door }
-- The top of rock is its face's picture one shade lighter, so what is high and what is a wall part at a
-- glance; so is the sunny side of trees and shrubs.
StageGeometry.LIGHTENED = { PICTURES.rock, PICTURES.tree, PICTURES.bush }
-- One picture pixel of dark outline along rock's edge above a drop, lifted off the top it lies on.
local OUTLINE, OUTLINE_LIFT = 1 / 16, 1 / 256
local HEM = 1 / 16
-- The row of a picture a brink is lined with.
local BRINK_ROW = 10.5 / 16

-- Each cell's top is this many squares across, so a shadow can cross it.
local SQUARES = 4
-- The diorama's block reaches this far below its lowest ground.
local BLOCK_DEPTH = 2
-- Sunlight comes from the west and a little from the camera's side, as FFA shades its cliffs: per unit
-- travelled toward the sun, and how far it climbs. Several nearby suns soften the shadow's edge.
local SUNS = { { -0.92, 0.30, 0.95 }, { -0.90, 0.40, 1.05 }, { -0.94, 0.22, 1.15 }, { -0.88, 0.34, 1.30 } }
local SUN_STEP, SUN_STEPS = 0.2, 45
local SAMPLES = 8
-- A chunk is this many cells square: small enough to build in a few frames, large enough to draw few of them.
local CHUNK = 8
local TALLEST_ROOF = 4
-- How far the stones of a cliff stand out of it, and how many steps a tile of it is modelled in.
local RELIEF, STONES = 0.13, 4
local SHADOW = { 0.62, 0.65, 0.70 }
local CORNER_DARKNESS, CORNER_REACH = 0.30, 0.3
local PLANT_SHADE, PLANT_RADIUS = 0.35, 0.5

local Builder = {}
Builder.__index = Builder

-- The ground's height at a world point, -math.huge off the plan.
function Builder:height(x, z)
    local cell_x, cell_z = math.floor(x), math.floor(z)
    local bend = self:bend(cell_x, cell_z)
    local area = bend and StageBends.area(bend, x - cell_x, z - cell_z) or self.stage:half(cell_x, cell_z, x - cell_x - 0.5, z - cell_z - 0.5)
    if not area then return -math.huge end
    local hut = self.huts[Stage.key(cell_x, cell_z)]
    local roof = hut and (StageWorks.ROOFED[hut.kind] or StageModels).roof_height(hut.z + 1 - z, hut)
    if roof then return area.level + roof end
    local castle = self.castles[Stage.key(cell_x, cell_z)]
    local wall = castle and StageCastle.height(castle, x, z)
    if wall then return area.level + wall end
    return StageMasonry.height(self.masses[Stage.key(cell_x, cell_z)], x, z) or area.level + self.stage:rise(x, z)
end

-- The ground's height where water may lap at it: what hangs in the air over the water is no bank.
function Builder:bank(x, z)
    local cell = self.stage.cells[Stage.key(math.floor(x), math.floor(z))]
    return cell and cell.area.growth == "hull" and -math.huge or self:height(x, z)
end

-- Whether a cell lies before a hut's door, where feet have worn the grass.
function Builder:doorstep(x, z)
    local hut = self.huts[Stage.key(x, z - 1)]
    return hut ~= nil and hut.door == x
end

function Builder:stairs_at(x, z)
    return self.stairs[Stage.key(x, z)] ~= nil
end

-- A cell's heights at SAMPLES points a side, for the many rays sunlight takes; false off the plan.
function Builder:sampled(cell_x, cell_z)
    local at = Stage.key(cell_x, cell_z)
    local heights = self.samples[at]
    if heights == nil then
        heights = self.stage.cells[at] ~= nil and {}
        for index = 0, heights and SAMPLES * SAMPLES - 1 or -1 do
            heights[index + 1] = self:height(cell_x + (index % SAMPLES + 0.5) / SAMPLES,
                cell_z + (math.floor(index / SAMPLES) + 0.5) / SAMPLES)
        end
        self.samples[at] = heights
    end
    return heights
end

-- Whether nothing stands between a point and one of the suns.
function Builder:sunlit(x, y, z, sun)
    local floor, highest = math.floor, self.highest
    local last_x, last_z, heights
    for step = 1, SUN_STEPS do
        local travelled = step * SUN_STEP
        local ray = y + sun[3] * travelled + 0.02
        if ray >= highest then return true end
        local at_x, at_z = x + sun[1] * travelled, z + sun[2] * travelled
        local cell_x, cell_z = floor(at_x), floor(at_z)
        if cell_x ~= last_x or cell_z ~= last_z then
            last_x, last_z, heights = cell_x, cell_z, self:sampled(cell_x, cell_z)
            if not heights then return true end
        end
        if heights[floor((at_z - cell_z) * SAMPLES) * SAMPLES + floor((at_x - cell_x) * SAMPLES) + 1] > ray then return false end
    end
    return true
end

-- How light a point is, as a colour: open sky, sun, corners and plants.
function Builder:light(x, y, z)
    if self.stage.indoors then return StageFurniture.light(self, x, y, z) end
    if self.stage.gloom then return StageHeights.gloom(self, x, y, z) end
    y = y + self.stage:rise(x, z)
    local lit = 0
    for _, sun in ipairs(SUNS) do
        if self:sunlit(x, y, z, sun) then lit = lit + 1 / #SUNS end
    end
    local walls = 0
    for step = 0, 7 do
        local angle = step * math.pi / 4
        local height = self:height(x + math.cos(angle) * CORNER_REACH, z + math.sin(angle) * CORNER_REACH)
        if height > y + 0.3 then walls = walls + 1 / 8 end
    end
    local shade = (1 - CORNER_DARKNESS * walls * 2) * StageChasm.daylight(y, self:height(x, z))
    -- A plant shades the ground at its foot, so only the cells just north-west of the point matter.
    local plants = self.stage.plant_cells
    for plant_z = math.floor(z - 0.8 - PLANT_RADIUS), math.floor(z - 0.8 + PLANT_RADIUS) do
        for plant_x = math.floor(x - 0.6 - PLANT_RADIUS), math.floor(x - 0.6 + PLANT_RADIUS) do
            local plant = plants[Stage.key(plant_x, plant_z)]
            if plant and math.abs(plant.y - y) < 0.1 then
                local dx, dz = x - (plant.x + 0.6), z - (plant.z + 0.8)
                local distance = math.sqrt(dx * dx + 3 * dz * dz)
                if distance < PLANT_RADIUS then shade = shade * (1 - PLANT_SHADE * (1 - distance / PLANT_RADIUS)) end
            end
        end
    end
    local colour = {}
    for channel = 1, 3 do colour[channel] = shade * (SHADOW[channel] + (1 - SHADOW[channel]) * lit) end
    return colour
end

-- `sway` is how far the wind moves the vertex, 0 to 1.
function Builder:vertex(id, x, y, z, u, v, light, vertices, sway)
    local atlas_u, atlas_v = TerrainArtGeometry.uv(self.atlas, id, u, v)
    vertices = vertices or self.solid
    vertices[#vertices + 1] = { x, y, z, atlas_u, atlas_v, light[1], light[2], light[3], 1 - (sway or 0) }
end

function Builder:bend(x, z) return StageBends.at(self, x, z) end
function Builder:top(x, z, cell, area)
    -- The brink and the foot of a fall the hero is dropped down are ground to the story and water to the eye.
    if area.kind == "water" or area.growth == "flood" then
        self.water_tops[#self.water_tops + 1] = { x = x, z = z, cell = cell, area = area }
        return
    end
    local bend = self:bend(x, z)
    for _, polygon in ipairs(StageBends.polygons(cell, area, bend and 2 * SQUARES or SQUARES, bend)) do
        for _, point in ipairs(polygon) do
            -- Light is read just inside the area, not on the wall that bounds it.
            local lit_x, lit_z = x + 0.5 + (point[1] - 0.5) * 0.98, z + 0.5 + (point[2] - 0.5) * 0.98
            if bend then
                lit_x, lit_z = StageBends.inside(polygon, point)
                lit_x, lit_z = x + lit_x, z + lit_z
            end
            self:vertex(self.atlas.light_slots[area.top] or area.top, x + point[1],
                area.level + StageSlopes.rise(cell, area, point[1], point[2]), z + point[2], point[1], point[2],
                self:light(lit_x, area.level, lit_z))
        end
    end
end

-- The picture of one tile-high course of a cliff, counted from its top.
local function course_picture(area, course, whole_last, face)
    if area.face then return area.face end
    if face.shade then return PICTURES.rock_shade end
    if course == 1 then return area.top == PICTURES.grass and PICTURES.grass_lip or PICTURES.rock_lip end
    return whole_last and PICTURES.rock_foot or PICTURES.rock
end

-- How far rock stands out toward the camera at a point of its face: FFA's stones, read from its rock
-- picture's own light and dark, on slow swells of the whole cliff. It depends on the place alone, so
-- faces that meet still meet.
function Builder:relief(x, y, id)
    local column, row = math.floor((x % 1) * 16 + 0.5), math.floor((-y % 1) * 16 + 0.5)
    local pixels, sum = self.metatiles[id + 1], 0
    for dy = -1, 1 do
        for dx = -1, 1 do sum = sum + pixels[(row + dy) % 16 * 16 + (column + dx) % 16 + 1] end
    end
    local stones = 1 - sum / 27
    local swell = 0.5 + 0.25 * math.sin(x * 1.9 + y * 0.6) + 0.25 * math.sin(x * 0.7 - y * 1.3)
    return RELIEF * (0.7 * stones + 0.3 * swell)
end

-- A vertical face from (x0, z0) to (x1, z1), left to right as seen, between two levels; along `face.path` if it bends. A face
-- narrower than a cell has the part of the picture from `face.from` to `face.to`.
function Builder:face(area, x0, z0, x1, z1, top, bottom, face)
    local courses = math.ceil(top - bottom)
    local out_x, out_z = (z0 - z1) * -0.06, (x1 - x0) * 0.06
    local path = face.path or function(along) return x0 + (x1 - x0) * along, z0 + (z1 - z0) * along end
    local from, across, columns = face.from or 0, (face.to or 1) - (face.from or 0), face.path and 2 * STONES or STONES
    for course = 1, courses do
        local y1, y0 = top - course + 1, math.max(bottom, top - course)
        local id = course_picture(area, course, course == courses and course > 1 and y0 == top - course, face)
        local lights = {}
        for part = 0, 2 do
            local inset = 0.5 + (part / 2 - 0.5) * 0.98
            local x, z = path(inset)
            x, z = x + out_x, z + out_z
            lights[part] = { self:light(x, y0, z), self:light(x, y1, z) }
        end
        local function light(along, up)
            local left = math.min(1, math.floor(along * 2))
            local a, mixed = along * 2 - left, {}
            for channel = 1, 3 do
                local low = lights[left][1][channel] * (1 - a) + lights[left + 1][1][channel] * a
                local high = lights[left][2][channel] * (1 - a) + lights[left + 1][2][channel] * a
                mixed[channel] = low * (1 - up) + high * up
            end
            return mixed
        end
        local function point(column, row)
            local along, up = column / columns, row / STONES
            local x, z = path(along)
            local y = y0 + (y1 - y0) * up
            -- The rim stays sharp: it is the edge of the ground above.
            local out = (course == 1 and row == STONES) and 0 or self:relief(x, y, area.face or PICTURES.rock)
            return { x, y, z + out, from + along * across, y1 - y }
        end
        for row = 0, STONES - 1 do
            for column = 0, columns - 1 do
                local along, up = (column + 0.5) / columns, (row + 0.5) / STONES
                local cave = face.cave or face.fills
                local open = cave and StageCave.open(cave, x0 + (x1 - x0) * along, y0 + (y1 - y0) * up) or false
                if open == (face.fills ~= nil) then
                    StageModels.polygon(self, id, light(along, up),
                        { point(column, row), point(column + 1, row), point(column + 1, row + 1), point(column, row + 1) })
                end
            end
        end
    end
    local pieces = face.path and 3 or 1
    local light = self:light((x0 + x1) / 2 + out_x, top, (z0 + z1) / 2 + out_z)
    for piece = 1, pieces do
        local ax, az = path((piece - 1) / pieces)
        local bx, bz = path(piece / pieces)
        if area.top == PICTURES.grass and not self.stage.indoors then StageModels.turf(self, ax, az, bx, bz, top, light, across / pieces)
        elseif area.top == StageSnow.GROUND then StageFrost.lip(self, ax, az, bx, bz, top, light, across / pieces) end
    end
end

-- Where the face of a cell ends at the ground beside it. One slope has no face in it, and a slope's own edge or foot leaves none open.
function Builder:foot(x, z, own, beside_x, beside_z, beside)
    local cell, other = self.stage.cells[Stage.key(x, z)], self.stage:cell_beyond(beside_x, beside_z)
    if StageSlopes.joined(own, beside) then return own.level end
    if other.rises and other.rises[beside] then return beside.level - StageSlopes.MOST end
    if cell.rises and cell.rises[own] and beside.level < own.level + StageSlopes.MOST then return math.min(beside.level, own.level - 1) end
    return beside.level
end

-- Lays what was built on the level at a cell on the slope there: what is a level or more under the ground stays.
function Builder:lean(vertices, first, x, z, area)
    local cell = self.stage.cells[Stage.key(x, z)]
    if not cell.rises or not cell.rises[area] then return end
    for index = first, #vertices do
        local vertex = vertices[index]
        local part = math.max(0, math.min(1, 1 + vertex[2] - area.level))
        vertex[2] = vertex[2] + part * StageSlopes.rise(cell, area, vertex[1] - x, vertex[3] - z)
    end
end

-- The sides of a drop, east and west, seen only while the camera leans: the same rock, a strip to each row of its stones so
-- that it meets the relief of the faces beside it.
function Builder:side_faces(x, z, cell)
    local stage = self.stage
    if self.castles[Stage.key(x, z)] then return end
    for side = -1, 1, 2 do
        local own, beside = stage:half(x, z, side * 0.5, 0), stage:half_beyond(x + side, z, side * -0.5, 0)
        local bottom = beside and self:foot(x, z, own, x + side, z, beside) or stage.walls[1] and own.level or self.block_bottom
        if own.kind ~= "water" and own.level > bottom then
            local edge, courses = side < 0 and x or x + 1, math.ceil(own.level - bottom)
            for course = 1, courses do
                local y1, y0 = own.level - course + 1, math.max(bottom, own.level - course)
                local id = course_picture(own, course, course == courses and course > 1 and y0 == own.level - course, { shade = side > 0 })
                local low, high = self:light(edge + side * 0.06, y0, z + 0.5), self:light(edge + side * 0.06, y1, z + 0.5)
                for row = 0, STONES - 1 do
                    local function point(along, step)
                        local up = step / STONES
                        local y = y0 + (y1 - y0) * up
                        local out = (course == 1 and step == STONES) and 0 or self:relief(edge, y, own.face or PICTURES.rock)
                        return { edge, y, z + along + out, along, y1 - y }
                    end
                    local up, light = (row + 0.5) / STONES, {}
                    for channel = 1, 3 do light[channel] = low[channel] * (1 - up) + high[channel] * up end
                    StageModels.polygon(self, id, light, { point(0, row), point(1, row), point(1, row + 1), point(0, row + 1) })
                end
            end
        end
    end
end

-- The picture a brink is lined with: turf ends in dark leaf, rough rock in its own broken dark, dressed stone in one dark line.
function Builder:brink(area)
    if area.top == PICTURES.grass then return PICTURES.tree end
    if area.top == PICTURES.rock or StageCrag.GROWTHS[area.growth] then return PICTURES.rock_shade end
    return self.atlas.contour_slot
end

-- A side that drops away unseen, east or west, still shows where the ground ends.
function Builder:side_rims(x, z, cell)
    local stage, full = self.stage, { 1, 1, 1 }
    if cell.area.kind == "water" or self.huts[Stage.key(x, z)] then return end
    for side = -1, 1, 2 do
        local own, beside = stage:half(x, z, side * 0.5, 0), stage:half_beyond(x + side, z, side * -0.5, 0)
        if beside and own.level - beside.level > 0.5 then
            local edge = side < 0 and x or x + 1
            local y, id = own.level + OUTLINE_LIFT, self:brink(own)
            local function corner(at_x, at_z) self:vertex(id, at_x, y, at_z, (at_z - z) * 0.98 + 0.01, BRINK_ROW, full) end
            local inner, from, to = edge - side * OUTLINE, StageBends.side(self, x, z, side, 0)
            from, to = z + from, z + to
            corner(edge, from); corner(inner, from); corner(inner, to); corner(edge, from); corner(inner, to); corner(edge, to)
        end
    end
end

-- The line that parts a cell: the area south of it, the one north of it, its way from west to east, and how many pieces draw it.
function Builder:angle(x, z, cell)
    local bend = self:bend(x, z)
    if not bend and not cell.corner then return end
    local area, cut, corner = cell.area, cell.cut, bend and bend.corner or Stage.CORNERS[cell.corner]
    if bend then cut = bend.cut end
    local rising = corner[1] == corner[2]
    local path = bend and StageBends.path(bend, x, z) or function(along) return x + along, z + (rising and 1 - along or along) end
    local south, north = corner[2] > 0 and cut or area, corner[2] > 0 and area or cut
    return south, north, path, bend and 8 or 1, rising, bend
end

-- The far edge of ground, where it drops away to the north and only this line tells.
function Builder:back_rim(x, z, cell)
    local function line(area, beyond, x0, z0, x1, z1)
        if not beyond or area.kind == "water" or area.level - beyond.level <= 0.5 then return end
        local y, id, full = area.level + OUTLINE_LIFT, self:brink(area), { 1, 1, 1 }
        local function corner(at_x, at_z) self:vertex(id, at_x, y, at_z, (at_x - x) * 0.98 + 0.01, BRINK_ROW, full) end
        corner(x0, z0); corner(x1, z1); corner(x1, z1 + OUTLINE); corner(x0, z0); corner(x1, z1 + OUTLINE); corner(x0, z0 + OUTLINE)
    end
    if self.huts[Stage.key(x, z)] then return end
    local from, to = StageBends.side(self, x, z, 0, -1)
    line(self.stage:half(x, z, 0, -0.5), self.stage:half_beyond(x, z - 1, 0, 0.5), x + from, z, x + to, z)
    local south, north, path, pieces = self:angle(x, z, cell)
    for piece = 1, pieces or 0 do
        local x0, z0 = path((piece - 1) / pieces)
        local x1, z1 = path(piece / pieces)
        line(south, north, x0, z0, x1, z1)
    end
end

function Builder:outline(area, x0, z0, x1, z1)
    if not self.atlas.light_slots[area.top] then return end
    local y, id, full = area.level + OUTLINE_LIFT, self:brink(area), { 1, 1, 1 }
    local function corner(x, z) self:vertex(id, x, y, z, (x - x0) * 0.98 + 0.01, BRINK_ROW, full) end
    corner(x0, z0); corner(x1, z1); corner(x1, z1 - OUTLINE)
    corner(x0, z0); corner(x1, z1 - OUTLINE); corner(x0, z0 - OUTLINE)
end

-- Over the edge of the round overworld the ground goes on a hair lower (love/world/round_world.lua): its last row hangs down that far.
function Builder:hem(x, z, area)
    local id, light = self.atlas.light_slots[area.top] or area.top, self:light(x + 0.5, area.level, z - 0.01)
    local function corner(along, y) self:vertex(id, x + along, y, z, along * 0.98 + 0.01, 0.97, light) end
    local high, low = area.level, area.level - HEM
    corner(0, high); corner(1, high); corner(1, low); corner(0, high); corner(1, low); corner(0, low)
end

function Builder:cell_faces(x, z, cell)
    local stage = self.stage
    local own = stage:half(x, z, 0, 0.5)
    local below = stage:half_beyond(x, z + 1, 0, -0.5)
    local bottom = below and self:foot(x, z, own, x, z + 1, below) or stage.walls[1] and own.level - StageRoom.SOLE or self.block_bottom
    local at = Stage.key(x, z)
    if bottom == own.level and stage:cell_beyond(x, z + 1) ~= stage.cells[Stage.key(x, z + 1)] then self:hem(x, z + 1, own) end
    if own.level > bottom then
        if self.fall_faces[at] then
            self.water_falls[#self.water_falls + 1] = { x = x, z0 = z + 1, z1 = z + 1, top = own.level, bottom = bottom }
        else
            local from, to = StageBends.side(self, x, z, 0, 1)
            self:outline(own, x + from, z + 1, x + to, z + 1)
            self:face(own, x + from, z + 1, x + to, z + 1, own.level, bottom,
                { shade = stage.shaded[at], cave = self.caves[at], from = from, to = to })
        end
    end
    -- An angled side faces the camera when the southern half is the lower one.
    local south, north, path, pieces, rising, bend = self:angle(x, z, cell)
    if south and north.level > south.level then
        local x0, z0 = path(0)
        local x1, z1 = path(1)
        if north.kind == "water" and south.kind == "water" then
            self.water_falls[#self.water_falls + 1] = { x = x, z0 = z0, z1 = z1, top = north.level, bottom = south.level }
        else
            for piece = 1, pieces do
                local ax, az = path((piece - 1) / pieces)
                local bx, bz = path(piece / pieces)
                self:outline(north, ax, az, bx, bz)
            end
            self:face(north, x0, z0, x1, z1, north.level, south.level - (cell.rises and cell.rises[south] and StageSlopes.MOST or 0),
                { shade = rising, path = bend and path, from = 0, to = bend and bend.size or 1 })
        end
    end
end

-- What the running game changes: the plants whose FFA tiles still stand in the map's live rooms, and the
-- ground tiles a story or an attack has replaced. The key names those tiles, so an unchanged chunk is kept.
function Builder:dressing_key(art)
    local tiles = {}
    for _, plant in ipairs(self.plants) do
        tiles[#tiles + 1] = plant.row and TerrainArtGeometry.source_metatile(art, plant.x, plant.row) or "-"
    end
    self:each_walked(function(x, row)
        local tile = art.base and TerrainArtGeometry.source_metatile(art, x, row)
        if tile and tile ~= TerrainArtGeometry.source_metatile(art.base, x, row) then
            tiles[#tiles + 1] = x .. "," .. row .. "=" .. tile
        end
    end)
    return table.concat(tiles, " ")
end

-- Invented ground past the stage's rooms, such as the foot of a stair, is in no picture.
function Builder:each_walked(visit)
    for _, at in ipairs(self.cells) do
        local area = at.cell.area
        if area.kind == "walk" and not at.cell.corner and self.stage:has_room(math.floor(at.x / 10), math.floor((at.z - area.row) / 8)) then
            visit(at.x, at.z - area.row, at.z, area)
        end
    end
end

-- The files that model plants, each kind in one of them.
local PLANT_MODELS = { StageModels, StageGrove, StageSnow, StageFrost, StageHighland, StageMarsh, StageMire, StageShore, StageVillage, StageTown, StageWorks,
    StageHeights, StageMasonry.SEALS, { leaves = StageFurniture.leaves, slab = StageCave.slab, mouth = StageCave.mouth } }

function Builder:plant(plant, vertices)
    for _, models in ipairs(PLANT_MODELS) do
        if models[plant.kind] then return models[plant.kind](self, plant, vertices) end
    end
    error("nothing models a " .. plant.kind)
end

-- Lifts a thing that stands on a slope to the ground under its middle.
function Builder:stand_on(vertices, first, x, z)
    local rise = self.stage:rise(x, z)
    if rise == 0 then return end
    for index = first, #vertices do vertices[index][2] = vertices[index][2] + rise end
end

function Builder:dressing(art)
    local vertices = {}
    for _, plant in ipairs(self.plants) do
        local tile = plant.row and TerrainArtGeometry.source_metatile(art, plant.x, plant.row)
        if not tile or tile == (plant.tile or self.stage.drawn[plant.kind] or PICTURES[plant.kind]) then
            local first = #vertices + 1
            self:plant(plant, vertices)
            self:stand_on(vertices, first, plant.x + 0.5, plant.z + 0.5)
        end
    end
    if art.base then
        self:each_walked(function(x, row, z, area)
            local tile = TerrainArtGeometry.source_metatile(art, x, row)
            if tile == TerrainArtGeometry.source_metatile(art.base, x, row) then return end
            local rises, felled = StageMasonry.changed(self, tile), StageFelling.stump_of(self.stage, x, z, tile)
            if rises then rises(self, { x = x, z = z, y = area.level }, vertices)
            elseif felled then StageFelling.stump(self, felled, vertices)
            elseif not StageMasonry.sealed(self.stage, x, z) then
                local function corner(along, down)
                    self:vertex(self.own + tile, x + along, area.level + 1 / 128, z + down, along, down,
                        self:light(x + 0.5, area.level, z + 0.5), vertices)
                end
                local first = #vertices + 1
                corner(0, 0); corner(1, 0); corner(1, 1); corner(0, 0); corner(1, 1); corner(0, 1)
                self:lean(vertices, first, x, z, area)
            end
        end)
    end
    return vertices
end

-- What the chunks of a stage in a map's ROM art share.
function StageGeometry.field(stage, art)
    -- The outdoor pictures are map $00's own; a room's furniture uses its whole pictures.
    local atlas = stage.indoors and TerrainArtGeometry.atlas(art) or TerrainArtGeometry.atlas(art, StageGeometry.CUTOUTS,
        StageGeometry.LIGHTENED)
    local field = { stage = stage, atlas = atlas, metatiles = art.metatiles, samples = {}, huts = {}, castles = {}, masses = StageMasonry.masses(stage), stairs = {},
        fall_faces = {}, falls = {}, caves = {}, inks = {}, bends = {}, own = art.own or 0 }
    field.works = StageBends.works(field)
    local lowest, highest = math.huge, -math.huge
    for _, area in pairs(stage.named) do
        lowest, highest = math.min(lowest, area.level), math.max(highest, area.level)
    end
    field.lowest, field.block_bottom = lowest, math.floor(lowest) - BLOCK_DEPTH
    -- Nothing on the ground that casts a shadow by its height is taller than a hut's roof.
    field.highest = highest + (#stage.huts + #stage.town > 0 and TALLEST_ROOF or 0)
    for _, hut in ipairs(stage.huts) do
        for x = hut.x0, hut.x1 do
            field.huts[Stage.key(x, hut.z)], field.huts[Stage.key(x, hut.z - 1)] = hut, hut
        end
    end
    for _, house in ipairs(stage.town) do
        if StageWorks.ROOFED[house.kind] then
            house.y1 = house.area.level + StageWorks.ROOFED[house.kind].top(house)
            field.highest = math.max(field.highest, house.y1)
            for z = house.z - house.depth + 1, house.z do
                for x = house.x0, house.x1 do field.huts[Stage.key(x, z)] = house end
            end
        end
    end
    for _, castle in ipairs(stage.castles) do
        castle.y1 = castle.area.level + StageCastle.top(castle)
        field.highest = math.max(field.highest, castle.y1)
        for x = castle.x0, castle.x1 do
            for z = castle.z - castle.depth + 1, castle.z + 1 do field.castles[Stage.key(x, z)] = castle end
        end
    end
    for _, work in ipairs(stage.masonry) do field.highest = math.max(field.highest, work.y1) end
    for _, cave in ipairs(stage.caves) do
        for x = cave.x, cave.x + cave.width - 1 do field.caves[Stage.key(x, cave.z)] = cave end
    end
    for _, climb in ipairs(stage.climbs) do
        if climb.kind == "stairs" then field.stairs[Stage.key(climb.x, climb.z)] = climb end
    end
    for _, fall in ipairs(stage.falls) do
        for x = fall.x0, fall.x1 do
            field.fall_faces[Stage.key(x, fall.z)] = not fall.mouth
            field.falls[#field.falls + 1] = { x = x, z = fall.z + (fall.mouth or 1), bottom = fall.bottom.level }
        end
    end
    return setmetatable(field, Builder)
end

-- The chunks of a stage: the cells of one sheet inside one CHUNK square, and what stands on them.
function StageGeometry.chunks(field)
    local stage, chunks, by_key = field.stage, {}, {}
    local function chunk_at(x, z)
        local cell = stage.cells[Stage.key(x, z)]
        if not cell then return nil end
        local at = string.format("%s:%d:%d", cell.sheet.name, math.floor(x / CHUNK), math.floor(z / CHUNK))
        local chunk = by_key[at]
        if not chunk then
            chunk = setmetatable({ sheet = cell.sheet, cells = {}, plants = {}, standing = {}, x0 = x, x1 = x + 1, z0 = z, z1 = z + 1,
                low = math.huge, high = -math.huge }, { __index = field })
            by_key[at], chunks[#chunks + 1] = chunk, chunk
        end
        return chunk, cell
    end
    for z = stage.z0, stage.z1 - 1 do
        for x = stage.x0, stage.x1 - 1 do
            local chunk, cell = chunk_at(x, z)
            if chunk then
                chunk.cells[#chunk.cells + 1] = { x = x, z = z, cell = cell }
                chunk.x0, chunk.x1, chunk.z1 = math.min(chunk.x0, x), math.max(chunk.x1, x + 1), z + 1
                local below = stage:area_at(x, z + 1)
                chunk.low = math.min(chunk.low, cell.area.level, below and below.level or field.block_bottom)
                chunk.high = math.max(chunk.high, cell.area.level, cell.cut and cell.cut.level or cell.area.level)
            end
        end
    end
    for _, plant in ipairs(stage.plants) do table.insert(chunk_at(plant.x, plant.z).plants, plant) end
    local function stand(things, models, kind, x)
        for _, thing in ipairs(things) do
            local chunk = assert(chunk_at(math.floor(thing[x]), math.floor(thing.z or thing.z0)), "a thing stands off the plan")
            table.insert(chunk.standing, { model = models[kind or thing.kind], thing = thing })
            -- What is wider or taller than its chunk is drawn as long as any of it shows.
            if thing.y1 then chunk.x1, chunk.high = math.max(chunk.x1, thing.x1 + 1), math.max(chunk.high, thing.y1) end
            if thing.kind == "pool" then
                chunk.x0, chunk.x1 = math.min(chunk.x0, thing.x - thing.width), math.max(chunk.x1, thing.x + thing.width)
                chunk.z0, chunk.z1 = math.min(chunk.z0, thing.z - thing.length), math.max(chunk.z1, thing.z + thing.length)
            end
        end
    end
    stand(stage.huts, StageModels, "hut", "x0")
    stand(stage.castles, StageCastle, "castle", "x0")
    for _, climb in ipairs(stage.climbs) do
        -- What a story can take away stands or falls by its FFA tile, as a plant does.
        if climb.look then
            table.insert(chunk_at(climb.x, climb.z).plants, { kind = climb.look, x = climb.x, z = climb.z, row = climb.first_row, tile = climb.tile, climb = climb })
        else
            stand({ climb }, climb.kind == "vine" and StageVine or StageModels, nil, "x")
        end
    end
    stand(stage.things, FURNITURE, nil, "x")
    for _, thing in ipairs(stage.things) do
        if thing.shut then table.insert(chunk_at(thing.x, thing.z).plants, { kind = "leaves", x = thing.x, z = thing.z, row = thing.row, tile = thing.shut[1], door = thing }) end
    end
    stand(stage.walls, StageRoom, "walls", "x")
    stand(stage.bridges, { bridge = StageLogBridge.bridge, gangway = StageGangway.gangway }, nil, "x")
    stand(stage.moats, StageMoat, nil, "x")
    stand(stage.vaults, StageShore, "vault", "x")
    stand(stage.village, StageVillage, nil, "x")
    for _, thing in ipairs(stage.town) do stand({ thing }, StageTown[thing.kind] and StageTown or StageWorks, nil, thing.x and "x" or "x0") end
    stand(stage.stones, StageModels, "stone", "x")
    stand(stage.works, StageWorks, nil, "x")
    stand(stage.highland, StageHighland, nil, "x")
    stand(stage.heights, StageHeights, nil, "x")
    stand(stage.sands, StageSands, nil, "x")
    stand(stage.vapours, StageChasm, "vapour", "x")
    stand(stage.pools, StageMarsh, "pool", "x")
    for _, cave in ipairs(stage.caves) do
        if cave.behind then
            local plants, area = chunk_at(cave.x, cave.z).plants, stage:area_at(cave.x, cave.z)
            table.insert(plants, { kind = "slab", x = cave.x, z = cave.z, row = cave.row, tile = cave.behind, cave = cave, area = area })
            table.insert(plants, { kind = "mouth", x = cave.x, z = cave.z, row = cave.row, tile = StageCave.TILE, cave = cave })
        else stand({ cave }, StageCave, "cave", "x") end
    end
    stand(stage.skulls, StageSkull, "skull", "x")
    stand(stage.masonry, StageMasonry.MODELS, nil, "x")
    stand(stage.footbridges, StageFootbridge, "footbridge", "x0")
    return chunks
end

-- One cell's ground, its faces and what grows on it.
local function draw_cell(chunk, x, z, cell)
    local stage = chunk.stage
    -- A ship's deck hangs over water (love/render/stage_ship.lua).
    if cell.area.growth == "hull" then
        chunk.water_tops[#chunk.water_tops + 1] = { x = x, z = z, cell = cell, area = stage.hull.water }
        return StageWorks.deck(chunk, x, z, cell.area)
    end
    chunk:top(x, z, cell, cell.area)
    if cell.corner then chunk:top(x, z, cell, cell.cut) end
    local first = #chunk.solid + 1
    chunk:cell_faces(x, z, cell)
    chunk:side_rims(x, z, cell)
    chunk:side_faces(x, z, cell)
    chunk:back_rim(x, z, cell)
    if cell.area.top == PICTURES.grass and not stage.indoors and not cell.corner and not chunk.huts[Stage.key(x, z)] then
        StageModels.grass(chunk, x, z, cell.area.level, chunk:light(x + 0.5, cell.area.level, z + 0.6))
    end
    local grow = cell.area.growth and not cell.corner and (StageMarsh.GROWTHS[cell.area.growth] or StageMire.GROWTHS[cell.area.growth]
        or StageShore.GROWTHS[cell.area.growth] or StageForest.GROWTHS[cell.area.growth] or StageHeights.GROWTHS[cell.area.growth]
        or StageMasonry.GROWTHS[cell.area.growth])
    if grow then grow(chunk, x, z, cell.area.level) end
    StageFringe.edge(chunk, x, z, cell)
    if cell.area.top == StageSnow.GROUND and not cell.corner then StageSnow.ground(chunk, x, z, cell.area.level) end
    -- The faces of an angled cell are those of its higher half.
    chunk:lean(chunk.solid, first, x, z, cell.cut and cell.cut.level > cell.area.level and cell.cut or cell.area)
end

-- Fills a chunk: its solid vertices, water_tops and water_falls. `pause` is called between cells, for a
-- caller that spreads the work over frames.
function StageGeometry.build(chunk, pause)
    local stage = chunk.stage
    chunk.solid, chunk.water_tops, chunk.water_falls, chunk.pools_wet = {}, {}, {}, {}
    for _, at in ipairs(chunk.cells) do
        -- A room's walls are modelled whole (love/render/stage_room.lua).
        if not (stage.walls[1] and at.cell.area.kind == "rock") then draw_cell(chunk, at.x, at.z, at.cell) end
        if pause then pause() end
    end
    for _, standing in ipairs(chunk.standing) do
        local thing, first = standing.thing, #chunk.solid + 1
        standing.model(chunk, thing)
        if thing.x and thing.z and not thing.x1 then
            chunk:stand_on(chunk.solid, first, math.floor(thing.x) + 0.5, math.floor(thing.z) + 0.5)
        end
        if pause then pause() end
    end
    return chunk
end

return StageGeometry
