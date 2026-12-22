-- The mesh of a hand-designed stage (love/world/stage.lua): one tile block per cell showing FFA's own
-- pictures, with sunlight baked into the vertices. The camera looks due north and down, so only tops,
-- south faces and angled faces are built.
local Projection = require("love.render.projection")
local Stage = require("love.world.stage")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")

local StageGeometry = {}

-- FFA's outdoor pictures by what they are ($xx metatiles of map $00's tileset).
local PICTURES = {
    grass_lip = 0x64, rock_lip = 0x31, rock = 0x41, rock_foot = 0x51, rock_shade = 0x42,
    grass = 0x00, vine = 0x0B, stairs = 0x2B, roof = 0x5D, wall = 0x5E, door = 0x2E, tree = 0x37, aloe = 0x46,
}
StageGeometry.PICTURES = PICTURES
-- Pictures drawn standing on the ground, without the ground FFA draws round them.
StageGeometry.CUTOUTS = { PICTURES.tree, PICTURES.aloe }
-- The top of rock is its face's picture one shade lighter, so what is high and what is a wall part at a glance.
StageGeometry.LIGHTENED = { PICTURES.rock }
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
    if self.huts[Stage.key(cell_x, cell_z)] then return area.level + 2 - (z - cell_z) end
    return area.level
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

function Builder:vertex(id, x, y, z, u, v, light, vertices)
    local atlas_u, atlas_v = TerrainArtGeometry.uv(self.atlas, id, u, v)
    vertices = vertices or self.solid
    vertices[#vertices + 1] = { x, y, z, atlas_u, atlas_v, light[1], light[2], light[3], 1 }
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
    if face.climb then return PICTURES[face.climb] end
    if face.shade then return PICTURES.rock_shade end
    if course == 1 then return area.top == PICTURES.grass and PICTURES.grass_lip or PICTURES.rock_lip end
    return whole_last and PICTURES.rock_foot or PICTURES.rock
end

-- A vertical face from (x0, z0) to (x1, z1), left to right as seen, between two levels.
function Builder:face(area, x0, z0, x1, z1, top, bottom, face)
    local courses = math.ceil(top - bottom)
    local out_x, out_z = (z0 - z1) * -0.06, (x1 - x0) * 0.06
    for course = 1, courses do
        local y1, y0 = top - course + 1, math.max(bottom, top - course)
        local id = course_picture(area, course, course == courses and course > 1 and y0 == top - course, face)
        local split = 2
        for part = 0, split - 1 do
            local a, b = part / split, (part + 1) / split
            local function corner(along, y)
                local x, z = x0 + (x1 - x0) * along, z0 + (z1 - z0) * along
                local inset = 0.5 + (along - 0.5) * 0.98
                local light = self:light(x0 + (x1 - x0) * inset + out_x, y, z0 + (z1 - z0) * inset + out_z)
                self:vertex(id, x, y, z, along, y1 - y, light)
            end
            corner(a, y0); corner(b, y0); corner(b, y1)
            corner(a, y0); corner(b, y1); corner(a, y1)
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
                { climb = self.climb_faces[at], shade = stage.shaded[at] })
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

function Builder:hut(hut)
    local y, front = hut.area.level, hut.z + 1
    for x = hut.x0, hut.x1 do
        local id = x == hut.door and PICTURES.door or PICTURES.wall
        local function wall(along, up)
            self:vertex(id, x + along, y + up, front, along, 1 - up, self:light(x + along, y + up, front + 0.06))
        end
        wall(0, 0); wall(1, 0); wall(1, 1); wall(0, 0); wall(1, 1); wall(0, 1)
        -- The roof falls from the back's top edge to just past the wall's.
        local function roof(along, down)
            local light = self:light(x + along, y + 2.1 - down, hut.z + down)
            self:vertex(PICTURES.roof, x + along, y + 2 - down * 1.1, hut.z + down * 1.1, along, down, light)
        end
        roof(0, 1); roof(1, 1); roof(1, 0); roof(0, 1); roof(1, 0); roof(0, 0)
    end
end

function Builder:plant(plant, vertices)
    local id = self.atlas.cutout_slots[PICTURES[plant.kind]]
    local z = plant.z + 15 / 16
    local light = self:light(plant.x + 0.5, plant.y + 0.8, z)
    local function corner(along, up)
        self:vertex(id, plant.x + along, plant.y + up * Projection.UPRIGHT, z, along, 1 - up, light, vertices)
    end
    corner(0, 0); corner(1, 0); corner(1, 1); corner(0, 0); corner(1, 1); corner(0, 1)
end

-- What the running game changes: the plants whose FFA tiles still stand in the map's live rooms, and the
-- ground tiles a story or an attack has replaced.
function Builder:dressing(art)
    local vertices, stage = {}, self.stage
    for _, plant in ipairs(stage.plants) do
        local tile = plant.row and TerrainArtGeometry.source_metatile(art, plant.x, plant.row)
        if not tile or tile == PICTURES[plant.kind] then self:plant(plant, vertices) end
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
    local builder = setmetatable({ stage = stage, atlas = TerrainArtGeometry.atlas(art, StageGeometry.CUTOUTS,
        StageGeometry.LIGHTENED),
        solid = {}, water_tops = {}, water_falls = {}, huts = {}, climb_faces = {}, fall_faces = {},
        block_bottom = math.floor(lowest) - BLOCK_DEPTH }, Builder)
    for _, hut in ipairs(stage.huts) do
        for x = hut.x0, hut.x1 do builder.huts[Stage.key(x, hut.z)] = hut end
    end
    for _, climb in ipairs(stage.climbs) do builder.climb_faces[Stage.key(climb.x, climb.z)] = climb.kind end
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
        end
    end
    for _, hut in ipairs(stage.huts) do builder:hut(hut) end
    return builder
end

return StageGeometry
