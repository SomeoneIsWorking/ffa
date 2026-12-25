-- One hand-designed 3D place: areas of level ground on a plan, angled cliffs, climbs, falls, huts and plants,
-- in world cells. The files are the design (data/diorama/stages/*.stage): the outdoor files of a guest map are
-- sheets of one continuous place, an indoor file is a place of its own, and so is one set `apart`, as a town is. This owner composes them, refuses a
-- place that contradicts itself, and answers two questions:
-- * the shape: `Stage:half` and `Stage:height` for the renderer;
-- * the walk: actors keep FFA's own picture coordinates (x, row), so `Stage:room_levels` gives the
--   terrain each room walks and `Stage:lift` places a picture position in the 3D world.
local RoundWorld = require("love.world.round_world")
local StageRecords = require("love.world.stage_records")
local StageSlopes = require("love.world.stage_slopes")

local Stage = {}
Stage.__index = Stage

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
-- How far in front of its cliff a climber hangs, in the vine; less near either end, where they step on and off.
local CLIMB_GAP = 3 / 16
-- How far before and behind the edge of a trail's step the walker rises over it.
local STEP_REACH = 0.3
-- What is higher over a trail than this is rock.
local TRAIL_STEP = 1.5
-- The part of a gangway's picture rows that is its stair, and how far its deck hangs through.
local GANGWAY_STAIR, GANGWAY_SLACK = 4 / 6, 0.2
-- How far from FFA's picture a stage may draw its water, in cells.
local WATER_REACH = 6
-- How far off a flyer looks for ground, in cells, and how far inside it.
local FLIGHT_REACH, EDGE = 10, 1 / 64
local SIDES = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
local CORNERS, key = StageRecords.CORNERS, StageRecords.key
Stage.CORNERS, Stage.key = CORNERS, key
-- The records that lay the ground out; the rest stand on it, whichever sheet drew it.
local GROUND = { stage = true, area = true, plan = true }

local function words(line)
    local result = {}
    for word in line:gmatch("%S+") do result[#result + 1] = word end
    return result
end

-- A sheet reads what its place already holds and keeps its own letters, plan and colours.
local function open_sheet(stage)
    local sheet = { colours = {} }
    sheet.records = setmetatable({ sheet = sheet, areas = {} }, { __index = stage })
    stage.sheets[#stage.sheets + 1] = sheet
    return sheet
end

local function read(sheet, source, ground)
    local line_number = 0
    for raw in (source.text .. "\n"):gmatch("([^\n]*)\n") do
        line_number = line_number + 1
        local where = string.format("%s:%d", source.path, line_number)
        -- `#` is also an area letter, so a comment is a line that starts with one or a spaced `  #`.
        local row = words((raw:gsub("^#.*", ""):gsub("%s%s+# .*", "")))
        if row[1] and (GROUND[row[1]] or false) == ground then
            assert(StageRecords.read[row[1]], where .. ": unknown record " .. row[1])(sheet.records, row, where)
        end
    end
end

-- The colours of a sheet of another place, which `text` declares.
local function lent_colours(text)
    local sheet = { colours = {} }
    for line in text:gmatch("[^\n]+") do
        local row = words((line:gsub("%s%s+# .*", "")))
        if row[1] == "colour" then StageRecords.read.colour({ sheet = sheet }, row, "a lent colour") end
    end
    return sheet
end

-- The place that `sources` ({ path, text }) draw together. `lend(name)` gives the text of a sheet of another place
-- whose colours one of them takes.
function Stage.compose(sources, lend)
    local stage = setmetatable({ sheets = {}, rooms = {}, named = {}, cells = {}, climbs = {}, falls = {}, shaded = {}, huts = {},
        plants = {}, stones = {}, bridges = {}, trails = {}, highland = {}, sands = {}, footbridges = {}, caves = {}, vaults = {}, moats = {}, skulls = {}, vapours = {}, pools = {}, castles = {},
        village = {}, things = {}, masonry = {},
        raised = {}, heights = {}, creepers = {}, torches = {}, blocked = {}, housed = {}, decks = {}, decided = {}, clearings = {}, drawn = {}, town = {}, walls = {}, works = {},
        x0 = math.huge, z0 = math.huge, x1 = -math.huge, z1 = -math.huge }, Stage)
    local by_name = {}
    for _, source in ipairs(sources) do
        local sheet = open_sheet(stage)
        read(sheet, source, true)
        local records = sheet.records
        assert(rawget(records, "name") and rawget(records, "width"), source.path .. " has no plan")
        assert(not stage.map or stage.map == records.map and stage.indoors == records.indoors, source.path .. " is of another place")
        sheet.name, stage.name, stage.map, stage.indoors, stage.apart, stage.gloom, stage.lava = records.name, stage.name or records.name, records.map, records.indoors, records.apart, records.gloom, records.lava
        stage.x0, stage.z0 = math.min(stage.x0, records.x0), math.min(stage.z0, records.z0)
        stage.x1, stage.z1 = math.max(stage.x1, records.x0 + records.width), math.max(stage.z1, records.z1)
        by_name[sheet.name] = sheet
    end
    for index, source in ipairs(sources) do
        local sheet = stage.sheets[index]
        read(sheet, source, false)
        local shared = sheet.records.colours_of
        if shared then
            local lender = by_name[shared] or lend and lent_colours(lend(shared))
            setmetatable(sheet.colours, { __index = assert(lender, source.path .. " takes its colours from no sheet").colours })
        end
        sheet.records = nil
    end
    stage:_walk()
    stage:_waters()
    StageSlopes.lay(stage)
    return stage
end

function Stage.parse(text, path)
    return Stage.compose({ { text = text, path = path } })
end

-- The places of one guest map: its outdoor sheets as one, and each indoor or apart file.
function Stage.from_filesystem(fs, root, map)
    local stages, outdoors, names = {}, {}, fs:list(root)
    local function lend(sheet)
        for _, name in ipairs(names) do
            if name:match("^%x%x%-(.*)%.stage$") == sheet then return fs:read(root .. "/" .. name) end
        end
        error("no stage file is called " .. sheet)
    end
    for _, name in ipairs(names) do
        if name:match("^" .. string.format("%02x", map) .. "%-.*%.stage$") then
            local source = { path = root .. "/" .. name, text = fs:read(root .. "/" .. name) }
            local head = ("\n" .. source.text):match("\nstage ([^\n]*)") or ""
            if head:match("indoors=1") or head:match("apart=1") then
                stages[#stages + 1] = Stage.compose({ source }, lend)
            else
                outdoors[#outdoors + 1] = source
            end
        end
    end
    if #outdoors > 0 then stages[#stages + 1] = Stage.compose(outdoors, lend) end
    return stages
end

function Stage:area_at(x, z)
    local cell = self.cells[key(x, z)]
    return cell and cell.area
end

-- A cell of the plan, or past the edge of the round overworld the ground walked on there.
function Stage:cell_beyond(x, z)
    if self.map == RoundWorld.MAP and not self.apart and not self.indoors then
        local over = self.cells[key(RoundWorld.beyond(x, z))]
        if over and (over.area.kind == "walk" or over.cut and over.cut.kind == "walk") then return over end
    end
    return self.cells[key(x, z)]
end

-- How far a slope raises the ground at a point of a cell, over its area's level.
function Stage:rise(x, z)
    local cell_x, cell_z = math.floor(x), math.floor(z)
    local cell = self.cells[key(cell_x, cell_z)]
    if not cell or not cell.rises then return 0 end
    return StageSlopes.rise(cell, self:half(cell_x, cell_z, x - cell_x - 0.5, z - cell_z - 0.5), x - cell_x, z - cell_z)
end

local function half_of(cell, east, south)
    if not cell then return nil end
    if cell.corner then
        local corner = CORNERS[cell.corner]
        if east * corner[1] + south * corner[2] > 0 then return cell.cut end
    end
    return cell.area
end

-- The area of a cell at a point inside it, the point given as offsets from the cell's centre; nil off
-- the plan.
function Stage:half(x, z, east, south)
    return half_of(self.cells[key(x, z)], east, south)
end

-- The same for a cell that may lie past the edge of the round overworld.
function Stage:half_beyond(x, z, east, south)
    return half_of(self:cell_beyond(x, z), east, south)
end

-- The walked picture cells: { level, z, climb } by column and row. An angled cell is not walked, as FFA's
-- diagonal tiles are not.
function Stage:_walk()
    self.walk, self.plant_rows, self.plant_cells = {}, {}, {}
    -- The ground cells that steps run out over: the walker goes on from their foot.
    self.landings = {}
    for z = self.z0, self.z1 - 1 do
        for x = self.x0, self.x1 - 1 do
            local cell = self.cells[key(x, z)]
            if cell and cell.area.kind == "walk" and not cell.corner and not self.blocked[key(x, z)] then
                local row = z - cell.area.row
                local at = key(x, row)
                assert(not self.walk[at], string.format("%s: picture cell %d,%d is two places (%s and %s)", cell.sheet.name, x, row,
                    self.walk[at] and self.walk[at].area.name or "", cell.area.name))
                self.walk[at] = { area = cell.area, level = cell.area.level, z = z }
            end
        end
    end
    for _, plant in ipairs(self.plants) do
        assert(not self.plant_cells[key(plant.x, plant.z)], string.format("%s: two plants stand on cell %d,%d", self.name, plant.x, plant.z))
        self.plant_cells[key(plant.x, plant.z)] = plant
        if plant.row then self.plant_rows[key(plant.x, plant.row)] = plant end
    end
    -- A back door's two cells lie in the far wall, on the floor before it.
    for _, thing in ipairs(self.things) do
        for index, tile in ipairs(thing.shut or {}) do
            local x = thing.x + index - 1
            local floor = assert(self:area_at(x, thing.z + 1), self.name .. ": a back door has no floor before it")
            local at = key(x, thing.z - floor.row)
            self.walk[at] = { area = floor, level = floor.level, z = thing.z }
            thing.row = thing.z - floor.row
            self.plant_rows[at] = { kind = "leaves", x = x, z = thing.z, y = floor.level, row = thing.row, shut = tile }
        end
    end
    for _, climb in ipairs(self.climbs) do
        if climb.broad or climb.kind == "stairs" and climb.depth == 0 then self.landings[key(climb.x, climb.last_row + 1)] = climb.run end
        for row = climb.first_row, climb.last_row do
            local at = key(climb.x, row)
            assert(not self.walk[at], self.name .. ": a climb crosses walked ground at row " .. row)
            self.walk[at] = { area = climb.top, level = climb.top.level, climb = climb }
        end
    end
    for _, thing in ipairs(self.highland) do
        if thing.kind == "span" then
            for x = thing.x, thing.x1 do
                self.walk[key(x, thing.z - thing.area.row)] = { area = thing.area, level = thing.y, z = thing.z }
                self.decks[key(x, thing.z)] = thing.y
            end
        end
    end
    for _, bridge in ipairs(self.bridges) do
        for row = bridge.row, bridge.row + bridge.rows - 1 do
            self.walk[key(bridge.x, row)] = { area = bridge.south, level = bridge.south.level, bridge = bridge }
        end
    end
    for _, bridge in ipairs(self.moats) do
        if bridge.kind == "drawbridge" then
            local rows, fall = bridge.z1 - bridge.z0, bridge.south.level - bridge.north.level
            for z = bridge.z0, bridge.z1 - 1 do
                for x = bridge.x0, bridge.x1 do
                    self.walk[key(x, z - bridge.north.row)] = { area = bridge.north, level = bridge.north.level + fall * (z - bridge.z0 + 1) / (rows + 1),
                        z = z, drawbridge = bridge }
                end
            end
        end
    end
    for _, trail in ipairs(self.trails) do
        for row = trail.row, trail.row + trail.rows - 1 do
            local at = key(trail.x, row)
            assert(not self.walk[at], string.format("%s: a trail crosses walked ground at %d,%d", self.name, trail.x, row))
            self.walk[at] = { area = trail.north, level = trail.north.level, trail = trail }
        end
    end
    for _, bridge in ipairs(self.footbridges) do
        for x = bridge.x0, bridge.x1 do
            self.walk[key(x, bridge.z - bridge.area.row)] = { area = bridge.area, level = bridge.area.level, z = bridge.z }
            self.decks[key(x, bridge.z)] = bridge.area.level + bridge.deck
        end
    end
    for _, creeper in ipairs(self.creepers) do self:_climb_about(creeper) end
end

-- The water by picture cell. A water area has no picture row of its own: it is drawn as high up the picture as most of
-- the walked ground nearest its level is.
function Stage:_waters()
    self.waters = {}
    local breadth, rows = {}, {}
    for _, cell in pairs(self.cells) do breadth[cell.area] = (breadth[cell.area] or 0) + 1 end
    local function row_of(water)
        local nearest, broad = math.huge, {}
        for area, cells in pairs(breadth) do
            local apart = math.abs(area.level - water.level)
            if area.kind == "walk" and apart <= nearest then
                if apart < nearest then nearest, broad = apart, {} end
                broad[area.row] = (broad[area.row] or 0) + cells
            end
        end
        local best
        for row, cells in pairs(broad) do
            if not best or cells > broad[best] or cells == broad[best] and row < best then best = row end
        end
        return best or 0
    end
    for at, cell in pairs(self.cells) do
        local area = cell.area
        if area.kind == "water" then
            rows[area] = rows[area] or row_of(area)
            local shown = at - rows[area] * key(0, 1)
            local other = self.waters[shown]
            if not other or other.level < area.level then self.waters[shown] = { level = area.level, row = rows[area] } end
        end
    end
end

-- The water at a picture cell as { level, row }: what is drawn there, or else the nearest, since a shore built by hand
-- does not follow FFA's picture everywhere. Nil far from any.
function Stage:water_at(column, row)
    for reach = 0, WATER_REACH do
        for across = -reach, reach do
            local down = reach - math.abs(across)
            local water = self.waters[key(column + across, row + down)] or self.waters[key(column + across, row - down)]
            if water then return water, reach == 0 end
        end
    end
    return nil
end

-- Ivy a player climbs about in, up, down and sideways, with ledges here and there: FFA's rows go straight up the rock, one
-- to a level. Ground before that rock at its row's own height is such a ledge. All of it is one level to the walk, and
-- `lift` knows how high each part is.
function Stage:_climb_about(creeper)
    local ledges = {}
    for at, walked in pairs(self.walk) do
        if walked.z == creeper.z + 1 and walked.area.level == creeper.high - (walked.z - walked.area.row) then ledges[walked.area] = true end
    end
    for at, walked in pairs(self.walk) do
        if ledges[walked.area] then walked.height, walked.level = walked.level, creeper.base end
    end
    for _, run in ipairs(creeper.runs) do
        for row = run.first, run.last do
            local at = key(run.x, row)
            assert(not self.walk[at], string.format("%s: ivy crosses walked ground at %d,%d", self.name, run.x, row))
            self.walk[at] = { level = creeper.base, creeper = creeper }
        end
    end
    for _, perch in ipairs(creeper.perches) do
        for x = perch.x, perch.x1 do
            assert(not self.walk[key(x, perch.row)], self.name .. ": a perch crosses walked ground at row " .. perch.row)
            self.walk[key(x, perch.row)] = { level = creeper.base, perch = perch }
        end
    end
end

-- The bridge's height at a part of its length, from 0 at its north bank to 1: straight from bank to bank.
function Stage.bridge_height(bridge, along)
    local north, south = bridge.north.level, bridge.south.level
    return north + (south - north) * along
end

-- The ground's height on a trail, its steps rounded off so that the walker does not jump. A step to the ground at
-- either end is climbed on the trail's side of it, and rock beside the trail is no step.
function Stage:trail_height(trail, z)
    local cell = math.min(math.floor(z), trail.z1 - 1)
    local level, down = self:area_at(trail.x, cell).level, z - cell
    local other = down < 0.5 and cell - 1 or cell + 1
    local beside, away = self:area_at(trail.x, other), math.min(down, 1 - down)
    if not beside or math.abs(beside.level - level) > TRAIL_STEP then return level end
    if beside.kind == "walk" then return level + (beside.level - level) * math.max(0, 1 - 2 * away) end
    return level + (beside.level - level) * math.max(0, STEP_REACH - away) / (2 * STEP_REACH)
end

-- Where a part of a bridge's length, from 0 at its north bank to 1, lies in the world: z, height, and whether it is
-- the stair of a gangway, which goes down the northern cliff before the deck crosses level, a little slack.
function Stage.bridge_point(bridge, along)
    if not bridge.landing then return bridge.z0 + (bridge.z1 - bridge.z0) * along, Stage.bridge_height(bridge, along), false end
    local north, south = bridge.north.level, bridge.south.level
    if along < GANGWAY_STAIR then
        local down = along / GANGWAY_STAIR
        return bridge.z0 + (bridge.landing - bridge.z0) * down, north + (south - north) * down, true
    end
    local across = (along - GANGWAY_STAIR) / (1 - GANGWAY_STAIR)
    return bridge.landing + (bridge.z1 - bridge.landing) * across, south - GANGWAY_SLACK * math.sin(math.pi * across), false
end

function Stage:has_room(room_x, room_z)
    return self.rooms[key(room_x, room_z)] ~= nil
end

-- A room of walked ground for love/world/terrain.lua: levels[row][column] (nil has no floor) and the
-- climbs whose picture rows touch the room, in map picture coordinates.
function Stage:room_levels(room_x, room_z)
    local levels = {}
    for row = 0, ROOM_HEIGHT - 1 do
        levels[row + 1] = {}
        for column = 0, ROOM_WIDTH - 1 do
            local walked = self.walk[key(room_x * ROOM_WIDTH + column, room_z * ROOM_HEIGHT + row)]
            levels[row + 1][column + 1] = walked and walked.level or nil
        end
    end
    return levels
end

-- The plant standing on a picture cell, or nil. Its ground is walked only once its FFA tile is gone.
function Stage:plant_at(column, row)
    return self.plant_rows[key(column, row)]
end

function Stage:clearing_at(column, row)
    return self.clearings[key(column, row)]
end

function Stage:covers(position)
    return self:has_room(math.floor(position.x / ROOM_WIDTH), math.floor(position.z / ROOM_HEIGHT))
end

-- What flies where nobody walks, the hero on the chain over a chasm say: between the ground on either side in FFA's picture, each
-- side moved from the picture as its ground is, the nearer counting more. Ground at the flyer's own height comes before any other.
-- Nil where none is near.
function Stage:over(position)
    return self:_between(position, true) or self:_between(position, false)
end

function Stage:_between(position, level)
    local column, row = math.floor(position.x), math.ceil(position.z) - 1
    local weights, high, away = 0, 0, 0
    for _, side in ipairs(SIDES) do
        for far = 1, FLIGHT_REACH do
            local at = { x = column + side[1] * far, z = row + side[2] * far }
            local walked = self.walk[key(at.x, at.z)]
            if walked and self:covers(at) and (not level or walked.level == position.y) then
                at.x = math.max(at.x + EDGE, math.min(at.x + 1 - EDGE, position.x))
                at.z = math.max(at.z + EDGE, math.min(at.z + 1 - EDGE, position.z))
                at.y = walked.level
                local ground = self:lift(at)
                if ground and not ground.climbing then
                    local weight = 1 / (math.abs(at.x - position.x) + math.abs(at.z - position.z))
                    weights = weights + weight
                    high, away = high + weight * ground.y, away + weight * (ground.z - at.z)
                end
                break
            end
        end
    end
    if weights == 0 then return nil end
    return { x = position.x, y = high / weights, z = position.z + away / weights, flying = true }
end

-- Where a picture position (x, row in `z`, terrain level in `y`) stands in the 3D world. Feet on a row
-- edge stand on whichever row holds their level.
function Stage:lift(position)
    local column, row = math.floor(position.x), math.floor(position.z)
    local walked = self.walk[key(column, row)]
    if position.z == row and (not walked or walked.level ~= position.y) then
        local above = self.walk[key(column, row - 1)]
        if above and (above.level == position.y or not walked) then walked = above end
    end
    -- Something afloat is on the water its level names.
    local water = (not walked or walked.level ~= position.y) and self:water_at(column, math.ceil(position.z) - 1)
    if water and water.level == position.y then
        return { x = position.x, y = water.level, z = position.z + water.row }
    end
    if not walked then return nil end
    local bridge = walked.bridge
    if bridge then
        local z, y, climbing = Stage.bridge_point(bridge, (position.z - bridge.row) / bridge.rows)
        return { x = position.x, y = y, z = z, climbing = climbing or nil }
    end
    if walked.drawbridge then
        local z = position.z + walked.area.row
        return { x = position.x, y = walked.drawbridge:height(z), z = z }
    end
    local trail = walked.trail
    if trail then
        local z = trail.z0 + (trail.z1 - trail.z0) * (position.z - trail.row) / trail.rows
        return { x = position.x, y = self:trail_height(trail, z), z = z }
    end
    local climb = walked.climb
    if climb then
        local drop = climb.top.level - climb.bottom.level
        local along, hangs = position.z - climb.first_row, climb.rows
        if climb.kind == "vine" and climb.depth > 0 then
            hangs = climb.rows - 1
            if along > hangs then
                return { x = position.x, y = climb.bottom.level, z = climb.z + 1 + climb.depth * (along - hangs) }
            end
        end
        local down = along * drop / hangs
        return { x = position.x, y = climb.top.level - down, climbing = true, on_vine = climb.kind == "vine" or nil, on_stairs = climb.kind == "stairs" or nil,
            z = climb.z + 1 + (climb.kind == "vine" and CLIMB_GAP * math.min(1, 2 * down, 2 * (drop - down))
                or climb.run * down / drop) }
    end
    if walked.perch then
        return { x = position.x, y = walked.perch.y, z = walked.perch.z + (position.z - walked.perch.row) * walked.perch.deep }
    end
    if walked.creeper then
        return { x = position.x, y = walked.creeper.high - position.z, z = walked.creeper.z + 1 + CLIMB_GAP, climbing = true,
            on_vine = true }
    end
    local cell = key(column, math.floor(position.z + walked.area.row))
    -- Feet on the edge of a row are at the end of the one that holds them.
    local rise = StageSlopes.rise(self.cells[key(column, walked.z)], walked.area, position.x - column, position.z + walked.area.row - walked.z)
    return { x = position.x, y = (walked.height or walked.level) + (self.raised[cell] or 0) + rise,
        z = position.z + walked.area.row + (self.landings[key(column, row)] or 0) * (row + 1 - position.z) }
end

return Stage
