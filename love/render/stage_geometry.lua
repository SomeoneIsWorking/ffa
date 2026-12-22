-- The mesh of a hand-designed stage (love/world/stage.lua): one tile block per cell showing FFA's own
-- pictures, with sunlight baked into the vertices. The camera looks due north and down, so only tops,
-- south faces and angled faces are built. What stands on it is
-- love/render/stage_models.lua.
local Stage = require("love.world.stage")
local StageFurniture = require("love.render.stage_furniture")
local StageModels = require("love.render.stage_models")
local StageVillage = require("love.render.stage_village")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local StageGeometry = {}

local PICTURES = StageModels.PICTURES
StageGeometry.PICTURES = PICTURES
-- Pictures laid over something else, without the ground FFA draws round them.
StageGeometry.CUTOUTS = { PICTURES.door }
-- The vine without the rock FFA draws behind it.
StageGeometry.MASKED = { [PICTURES.vine] = StageModels.VINE_MASK }
-- The top of rock is its face's picture one shade lighter, so what is high and what is a wall part at a
-- glance; so is the sunny side of trees and shrubs.
StageGeometry.LIGHTENED = { PICTURES.rock, PICTURES.tree, PICTURES.bush }
-- One picture pixel of dark outline along rock's edge above a drop, lifted off the top it lies on.
local OUTLINE, OUTLINE_LIFT = 1 / 16, 1 / 256

-- Each cell's top is this many squares across, so a shadow can cross it.
local SQUARES = 4
-- The diorama's block reaches this far below its lowest ground.
local BLOCK_DEPTH = 2
-- Sunlight comes from the west and a little from the camera's side, as FFA shades its cliffs: per unit
-- travelled toward the sun, and how far it climbs. Several nearby suns soften the shadow's edge.
local SUNS = { { -0.92, 0.30, 0.95 }, { -0.90, 0.40, 1.05 }, { -0.94, 0.22, 1.15 }, { -0.88, 0.34, 1.30 } }
local SUN_STEP, SUN_STEPS = 0.2, 45
local SAMPLES = 8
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
    local area = self.stage:half(cell_x, cell_z, x - cell_x - 0.5, z - cell_z - 0.5)
    if not area then return -math.huge end
    local hut = self.huts[Stage.key(cell_x, cell_z)]
    local roof = hut and StageModels.roof_height(hut.z + 1 - z)
    if roof then return area.level + roof end
    return area.level
end

-- Whether a cell lies before a hut's door, where feet have worn the grass.
function Builder:doorstep(x, z)
    local hut = self.huts[Stage.key(x, z - 1)]
    return hut ~= nil and hut.door == x
end

function Builder:stairs_at(x, z)
    for _, climb in ipairs(self.stage.climbs) do
        if climb.kind == "stairs" and climb.x == x and climb.z == z then return true end
    end
    return false
end

-- The heights at SAMPLES points a cell, for the many rays sunlight takes.
function Builder:sample_heights()
    local stage, heights = self.stage, {}
    local columns, rows = (stage.x1 - stage.x0) * SAMPLES, (stage.z1 - stage.z0) * SAMPLES
    local highest = -math.huge
    for row = 0, rows - 1 do
        for column = 0, columns - 1 do
            local height = self:height(stage.x0 + (column + 0.5) / SAMPLES, stage.z0 + (row + 0.5) / SAMPLES)
            heights[row * columns + column + 1] = height
            highest = math.max(highest, height)
        end
    end
    self.heights, self.columns, self.rows, self.highest = heights, columns, rows, highest
end

-- Whether nothing stands between a point and one of the suns.
function Builder:sunlit(x, y, z, sun)
    local floor, heights, columns, rows, highest = math.floor, self.heights, self.columns, self.rows, self.highest
    local left, top = self.stage.x0, self.stage.z0
    for step = 1, SUN_STEPS do
        local travelled = step * SUN_STEP
        local ray = y + sun[3] * travelled + 0.02
        if ray >= highest then return true end
        local column = floor((x + sun[1] * travelled - left) * SAMPLES)
        local row = floor((z + sun[2] * travelled - top) * SAMPLES)
        if column < 0 or column >= columns or row < 0 or row >= rows then return true end
        if heights[row * columns + column + 1] > ray then return false end
    end
    return true
end

-- How light a point is, as a colour: open sky, sun, corners and plants.
function Builder:light(x, y, z)
    if self.stage.indoors then return StageFurniture.light(self, x, y, z) end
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
    local shade = 1 - CORNER_DARKNESS * walls * 2
    for _, plant in ipairs(self.stage.plants) do
        local dx, dz = x - (plant.x + 0.6), z - (plant.z + 0.8)
        local distance = math.sqrt(dx * dx + 3 * dz * dz)
        if math.abs(plant.y - y) < 0.1 and distance < PLANT_RADIUS then
            shade = shade * (1 - PLANT_SHADE * (1 - distance / PLANT_RADIUS))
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

-- The squares and half squares of one cell's top that `area` holds, as polygons in cell fractions.
local function top_polygons(cell, area, squares)
    squares = squares or SQUARES
    local polygons = {}
    local corner = cell.corner and Stage.CORNERS[cell.corner]
    for row = 0, squares - 1 do
        for column = 0, squares - 1 do
            local x0, x1, z0, z1 = column / squares, (column + 1) / squares, row / squares, (row + 1) / squares
            local side = corner and (x0 + x1 - 1) * corner[1] + (z0 + z1 - 1) * corner[2] or -1
            if side == 0 then
                -- The diagonal runs through this square; keep the triangle holding this area's corner.
                local want = area == cell.cut and corner or { -corner[1], -corner[2] }
                local far_x, near_x = want[1] > 0 and x1 or x0, want[1] > 0 and x0 or x1
                local far_z, near_z = want[2] > 0 and z1 or z0, want[2] > 0 and z0 or z1
                polygons[#polygons + 1] = { { far_x, far_z }, { near_x, far_z }, { far_x, near_z } }
            elseif (side > 0) == (corner ~= nil and area == cell.cut) then
                polygons[#polygons + 1] = { { x0, z0 }, { x1, z0 }, { x1, z1 } }
                polygons[#polygons + 1] = { { x0, z0 }, { x1, z1 }, { x0, z1 } }
            end
        end
    end
    return polygons
end
StageGeometry.top_polygons = top_polygons

function Builder:top(x, z, cell, area)
    if area.kind == "water" then
        self.water_tops[#self.water_tops + 1] = { x = x, z = z, cell = cell, area = area }
        return
    end
    for _, polygon in ipairs(top_polygons(cell, area)) do
        for _, point in ipairs(polygon) do
            -- Light is read just inside the area, not on the wall that bounds it.
            local lit_x = x + 0.5 + (point[1] - 0.5) * 0.98
            local lit_z = z + 0.5 + (point[2] - 0.5) * 0.98
            self:vertex(self.atlas.light_slots[area.top] or area.top, x + point[1], area.level, z + point[2], point[1], point[2],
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

-- A vertical face from (x0, z0) to (x1, z1), left to right as seen, between two levels.
function Builder:face(area, x0, z0, x1, z1, top, bottom, face)
    local courses = math.ceil(top - bottom)
    local out_x, out_z = (z0 - z1) * -0.06, (x1 - x0) * 0.06
    for course = 1, courses do
        local y1, y0 = top - course + 1, math.max(bottom, top - course)
        local id = course_picture(area, course, course == courses and course > 1 and y0 == top - course, face)
        local lights = {}
        for part = 0, 2 do
            local inset = 0.5 + (part / 2 - 0.5) * 0.98
            local x, z = x0 + (x1 - x0) * inset + out_x, z0 + (z1 - z0) * inset + out_z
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
            local along, up = column / STONES, row / STONES
            local x, y = x0 + (x1 - x0) * along, y0 + (y1 - y0) * up
            -- The rim stays sharp: it is the edge of the ground above.
            local out = (course == 1 and row == STONES) and 0 or self:relief(x, y, area.face or PICTURES.rock)
            return { x, y, z0 + (z1 - z0) * along + out, along, y1 - y }
        end
        for row = 0, STONES - 1 do
            for column = 0, STONES - 1 do
                StageModels.polygon(self, id, light((column + 0.5) / STONES, (row + 0.5) / STONES),
                    { point(column, row), point(column + 1, row), point(column + 1, row + 1), point(column, row + 1) })
            end
        end
    end
    if area.top == PICTURES.grass and not self.stage.indoors then
        StageModels.turf(self, x0, z0, x1, z1, top, self:light((x0 + x1) / 2 + out_x, top, (z0 + z1) / 2 + out_z))
    end
end

-- A side that drops away unseen, east or west, still shows where the ground ends.
function Builder:side_rims(x, z, cell)
    local stage, full = self.stage, { 1, 1, 1 }
    if cell.area.kind == "water" or self.huts[Stage.key(x, z)] then return end
    for side = -1, 1, 2 do
        local own, beside = stage:half(x, z, side * 0.5, 0), stage:half(x + side, z, side * -0.5, 0)
        if beside and own.level - beside.level > 0.5 then
            local edge = side < 0 and x or x + 1
            local y, id = own.level + OUTLINE_LIFT, own.top == PICTURES.grass and PICTURES.rock_shade or self.atlas.contour_slot
            local function corner(at_x, at_z) self:vertex(id, at_x, y, at_z, (at_z - z) * 0.98 + 0.01, 0.03, full) end
            local inner = edge - side * OUTLINE
            corner(edge, z); corner(inner, z); corner(inner, z + 1); corner(edge, z); corner(inner, z + 1); corner(edge, z + 1)
        end
    end
end

function Builder:outline(area, x0, z0, x1, z1)
    if not self.atlas.light_slots[area.top] then return end
    local y, full = area.level + OUTLINE_LIFT, { 1, 1, 1 }
    local function corner(x, z) self:vertex(self.atlas.contour_slot, x, y, z, 0.5, 0.5, full) end
    corner(x0, z0); corner(x1, z1); corner(x1, z1 - OUTLINE)
    corner(x0, z0); corner(x1, z1 - OUTLINE); corner(x0, z0 - OUTLINE)
end

function Builder:cell_faces(x, z, cell)
    local stage = self.stage
    local own = stage:half(x, z, 0, 0.5)
    local below = stage:half(x, z + 1, 0, -0.5)
    local bottom = below and below.level or self.block_bottom
    local at = Stage.key(x, z)
    if own.level > bottom then
        if self.fall_faces[at] then
            self.water_falls[#self.water_falls + 1] = { x = x, z = z + 1, top = own.level, bottom = bottom }
        else
            self:outline(own, x, z + 1, x + 1, z + 1)
            self:face(own, x, z + 1, x + 1, z + 1, own.level, bottom,
                { shade = stage.shaded[at] })
        end
    end
    if cell.corner then
        -- The diagonal faces the camera when the southern half is the lower one.
        local cut_south = cell.corner:sub(1, 1) == "s"
        local south, north = cut_south and cell.cut or cell.area, cut_south and cell.area or cell.cut
        if north.level > south.level then
            local rising = cell.corner == "se" or cell.corner == "nw"
            local z0, z1 = rising and z + 1 or z, rising and z or z + 1
            self:outline(north, x, z0, x + 1, z1)
            self:face(north, x, z0, x + 1, z1, north.level, south.level, { shade = rising })
        end
    end
end

-- What the running game changes: the plants whose FFA tiles still stand in the map's live rooms, and the
-- ground tiles a story or an attack has replaced.
function Builder:dressing(art)
    local vertices, stage = {}, self.stage
    for _, plant in ipairs(stage.plants) do
        local tile = plant.row and TerrainArtGeometry.source_metatile(art, plant.x, plant.row)
        if not tile or tile == PICTURES[plant.kind] then
            (StageModels[plant.kind] or StageVillage[plant.kind])(self, plant, vertices)
        end
    end
    if art.base then
        for row = stage.rooms.z0 * 8, stage.rooms.z1 * 8 + 7 do
            for x = stage.x0, stage.x1 - 1 do
                local walked = stage.walk[Stage.key(x, row)]
                local tile = TerrainArtGeometry.source_metatile(art, x, row)
                if walked and walked.z and tile ~= TerrainArtGeometry.source_metatile(art.base, x, row) then
                    local function corner(along, down)
                        self:vertex(tile, x + along, walked.level + 1 / 128, walked.z + down, along, down,
                            self:light(x + 0.5, walked.level, walked.z + 0.5), vertices)
                    end
                    corner(0, 0); corner(1, 0); corner(1, 1); corner(0, 0); corner(1, 1); corner(0, 1)
                end
            end
        end
    end
    return vertices
end

-- { atlas, solid = vertices, water_tops, water_falls } of a stage in a map's ROM art.
function StageGeometry.build(stage, art)
    local lowest = math.huge
    for _, area in pairs(stage.areas) do lowest = math.min(lowest, area.level) end
    -- The outdoor pictures are map $00's own; a room's furniture uses its whole pictures.
    local atlas = stage.indoors and TerrainArtGeometry.atlas(art) or TerrainArtGeometry.atlas(art, StageGeometry.CUTOUTS,
        StageGeometry.LIGHTENED, StageGeometry.MASKED)
    local builder = setmetatable({ stage = stage, atlas = atlas, metatiles = art.metatiles,
        solid = {}, water_tops = {}, water_falls = {}, huts = {}, fall_faces = {},
        block_bottom = math.floor(lowest) - BLOCK_DEPTH }, Builder)
    for _, hut in ipairs(stage.huts) do
        for x = hut.x0, hut.x1 do
            builder.huts[Stage.key(x, hut.z)], builder.huts[Stage.key(x, hut.z - 1)] = hut, hut
        end
    end
    for _, fall in ipairs(stage.falls) do
        for x = fall.x0, fall.x1 do builder.fall_faces[Stage.key(x, fall.z)] = true end
    end
    builder:sample_heights()
    for z = stage.z0, stage.z1 - 1 do
        for x = stage.x0, stage.x1 - 1 do
            local cell = stage.cells[Stage.key(x, z)]
            builder:top(x, z, cell, cell.area)
            if cell.corner then builder:top(x, z, cell, cell.cut) end
            builder:cell_faces(x, z, cell)
            builder:side_rims(x, z, cell)
            if cell.area.top == PICTURES.grass and not stage.indoors and not cell.corner and not builder.huts[Stage.key(x, z)] then
                StageModels.grass(builder, x, z, cell.area.level, builder:light(x + 0.5, cell.area.level, z + 0.6))
            end
        end
    end
    for _, hut in ipairs(stage.huts) do StageModels.hut(builder, hut) end
    for _, climb in ipairs(stage.climbs) do StageModels[climb.kind](builder, climb) end
    for _, thing in ipairs(stage.things) do StageFurniture[thing.kind](builder, thing) end
    for _, bridge in ipairs(stage.bridges) do StageModels.bridge(builder, bridge) end
    for _, thing in ipairs(stage.village) do StageVillage[thing.kind](builder, thing) end
    for _, stone in ipairs(stage.stones) do StageModels.stone(builder, stone) end
    return builder
end

return StageGeometry
