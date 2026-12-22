-- One hand-designed 3D place (data/diorama/stages/*.stage): areas of level ground on a plan, angled
-- cliffs, climbs, falls, huts and plants, in world cells. The file is the design; this owner reads it,
-- refuses one that contradicts itself, and answers two questions:
-- * the shape: `Stage:half` and `Stage:height` for the renderer;
-- * the walk: actors keep FFA's own picture coordinates (x, row), so `Stage:room_rows` gives the
--   terrain each room walks and `Stage:lift` places a picture position in the 3D world.
local Stage = {}
Stage.__index = Stage

local ROOM_WIDTH, ROOM_HEIGHT = 10, 8
-- How far in front of its cliff a climber hangs, in the vine; less near either end, where they step on and off.
local CLIMB_GAP = 3 / 16
-- How far steps with no depth of their own still run out from their ledge.
local LEAST_RUN = 1 / 8
-- The corners a wedge may name, as signs: east is +x, south is +z.
local CORNERS = { nw = { -1, -1 }, ne = { 1, -1 }, sw = { -1, 1 }, se = { 1, 1 } }
-- How far a bridge arches over the line between its banks.
local BRIDGE_ARCH = 0.3
local AREA_KINDS = { walk = true, water = true, rock = true }

local function words(line)
    local result = {}
    for word in line:gmatch("%S+") do result[#result + 1] = word end
    return result
end

local function key(x, z)
    return tonumber(z) * 65536 + tonumber(x)
end
Stage.key = key

local function picture(token, where)
    return assert(tonumber(token:match("^%$(%x%x)$") or "", 16), where .. ": " .. token .. " is not a $xx picture")
end

local Parser = {}

function Parser.stage(stage, row, where)
    local options = {}
    for index = 3, #row do
        local name, value = row[index]:match("^(%l+)=(%S+)$")
        assert(name, where .. ": malformed option " .. row[index])
        options[name] = value
    end
    stage.name, stage.map = row[2], assert(tonumber(options.map, 16), where .. ": stage needs map=")
    stage.seam = tonumber(options.seam or "0")
    stage.indoors = options.indoors == "1"
    local x0, z0, x1, z1 = options.rooms:match("^(%d+),(%d+):(%d+),(%d+)$")
    stage.rooms = { x0 = tonumber(x0), z0 = tonumber(z0), x1 = tonumber(x1), z1 = tonumber(z1) }
    local x, z = options.origin:match("^(%d+),(%d+)$")
    stage.x0, stage.z0 = tonumber(x), tonumber(z)
    stage.z1 = stage.z0
end

function Parser.area(stage, row, where)
    local seam = row[8] and tonumber(row[8]:match("^seam=(%S+)$"))
    local face = row[8] and row[8]:match("^face=(%S+)$")
    if face then seam = nil end
    assert(#row == (row[8] and 8 or 7) and #row[2] == 1 and not stage.areas[row[2]] and AREA_KINDS[row[7]],
        where .. ": area needs a new letter, name, level, picture, row and kind")
    local area = { letter = row[2], name = row[3], level = assert(tonumber(row[4])), top = picture(row[5], where),
        row = tonumber(row[6]), kind = row[7], seam = seam or stage.seam,
        face = face and picture(face, where) }
    assert(not row[8] or seam or face, where .. ": malformed area option " .. (row[8] or ""))
    assert((area.kind == "walk") == (area.row ~= nil), where .. ": exactly the walked areas have a picture row")
    stage.areas[area.letter] = area
end

function Parser.plan(stage, row, where)
    assert(#row == 3 and tonumber(row[2]) == stage.z1, where .. ": plan rows go south one at a time")
    stage.width = stage.width or #row[3]
    assert(#row[3] == stage.width, where .. ": plan row has another width")
    for index = 1, stage.width do
        local area = assert(stage.areas[row[3]:sub(index, index)], where .. ": unknown area in plan")
        stage.cells[key(stage.x0 + index - 1, stage.z1)] = { area = area }
    end
    stage.z1 = stage.z1 + 1
end

function Parser.wedge(stage, row, where)
    local cell = assert(stage.cells[key(row[2], row[3])], where .. ": wedge is off the plan")
    assert(CORNERS[row[4]] and stage.areas[row[5]] and not cell.corner, where .. ": malformed wedge")
    assert(stage.areas[row[5]] ~= cell.area, where .. ": wedge cuts an area from itself")
    cell.corner, cell.cut = row[4], stage.areas[row[5]]
end

-- A climb hangs on the south face of (x, z). Stairs may run out from it by whole cells (`depth=N`), over
-- unwalked ground; the picture rows then still count the drop.
function Parser.climb(stage, row, where)
    local x, z = tonumber(row[3]), tonumber(row[4])
    local top, bottom = assert(stage.areas[row[5]], where), assert(stage.areas[row[6]], where)
    local depth = row[7] and assert(tonumber(row[7]:match("^depth=(%d)$")), where .. ": malformed depth") or 0
    local climb = { kind = row[2], x = x, z = z, top = top, bottom = bottom, depth = depth,
        run = math.max(depth, LEAST_RUN), first_row = z - top.row + 1, last_row = z + depth - bottom.row }
    assert(climb.kind == "vine" and depth == 0 or climb.kind == "stairs", where .. ": unknown climb " .. climb.kind)
    assert(stage:area_at(x, z) == top and stage:area_at(x, z + 1 + depth) == bottom,
        where .. ": climb does not stand between its two areas")
    assert(climb.last_row - climb.first_row + 1 == top.level - bottom.level,
        where .. ": climb's picture rows are not its drop")
    stage.climbs[#stage.climbs + 1] = climb
end

-- A bridge over water, climbing from its north bank to its south one: `rows` of FFA's picture stretched over
-- the cells of water it crosses.
function Parser.bridge(stage, row, where)
    local x, z0, z1 = tonumber(row[2]), tonumber(row[3]), tonumber(row[4]) + 1
    local bridge = { x = x, z0 = z0, z1 = z1, north = assert(stage.areas[row[5]], where), south = assert(stage.areas[row[6]], where),
        row = tonumber(row[7]) }
    assert(stage:area_at(x, z0 - 1) == bridge.north and stage:area_at(x, z1) == bridge.south, where .. ": the bridge ends on other ground")
    assert(z0 - bridge.north.row == bridge.row and z1 - bridge.south.row == bridge.row + 1,
        where .. ": the bridge's banks are not beside its picture row")
    stage.bridges[#stage.bridges + 1] = bridge
end

function Parser.join(stage, row, where)
    local values = {}
    for index = 2, 7 do values[index - 1] = assert(tonumber(row[index]), where .. ": join needs an edge and two levels") end
    stage.joins[#stage.joins + 1] = values
end

function Parser.fall(stage, row, where)
    local fall = { x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]),
        top = assert(stage.areas[row[5]], where), bottom = assert(stage.areas[row[6]], where) }
    for x = fall.x0, fall.x1 do
        assert(stage:area_at(x, fall.z) == fall.top and stage:area_at(x, fall.z + 1) == fall.bottom,
            where .. ": the water does not run from its source over this edge into its pool")
    end
    stage.falls[#stage.falls + 1] = fall
end

function Parser.shade(stage, row)
    for x = tonumber(row[2]), tonumber(row[3]) do stage.shaded[key(x, row[4])] = true end
end

function Parser.hut(stage, row, where)
    local hut = { x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]),
        area = assert(stage.areas[row[5]], where), door = tonumber(row[6]) }
    for x = hut.x0, hut.x1 do
        assert(stage:area_at(x, hut.z) == hut.area, where .. ": hut is not on its ground")
        assert(not stage:area_at(x, hut.z - 1) or stage:area_at(x, hut.z - 1).level == hut.area.level,
            where .. ": the hut's back half is not on level ground")
        stage.blocked[key(x, hut.z)] = true
    end
    assert(stage:area_at(hut.door, hut.z + 1) == hut.area, where .. ": the hut's door has no ground before it")
    stage.huts[#stage.huts + 1] = hut
end

-- Boulders: x z size, where nobody walks.
function Parser.stone(stage, row, where)
    assert(#row % 3 == 1, where .. ": stones are x z size")
    for index = 2, #row, 3 do
        local x, z = tonumber(row[index]), tonumber(row[index + 1])
        local area = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": stone is off the plan")
        assert(area.kind ~= "walk", where .. ": stone lies where the player walks")
        stage.stones[#stage.stones + 1] = { x = x, z = z, y = area.level, size = tonumber(row[index + 2]) }
    end
end

-- A room's furniture: kind, x and z of its north-west cell, its size in cells, and with `on=H` that FFA lets
-- the player stand on it, H high.
function Parser.thing(stage, row, where)
    local thing = { kind = row[2], x = tonumber(row[3]), z = tonumber(row[4]), width = tonumber(row[5]), length = tonumber(row[6]),
        on = row[7] and assert(tonumber(row[7]:match("^on=(%S+)$")), where .. ": malformed on=") }
    for z = thing.z, thing.z + thing.length - 1 do
        for x = thing.x, thing.x + thing.width - 1 do
            local area = assert(stage:area_at(x, z), where .. ": thing is off the plan")
            thing.y = area.level
            if thing.on then stage.raised[key(x, z)] = thing.on else stage.blocked[key(x, z)] = true end
        end
    end
    stage.things[#stage.things + 1] = thing
end

-- A village seen from the world: houses smaller than the hero, a well and small trees on unwalked ground.
local function small(stage, kind, x, z, where)
    local area = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": it is off the plan")
    assert(area.kind ~= "walk", where .. ": a village's " .. kind .. " stands where the player walks")
    local thing = { kind = kind, x = x, z = z, y = area.level }
    stage.village[#stage.village + 1] = thing
    return thing
end

function Parser.house(stage, row, where)
    local house = small(stage, "house", tonumber(row[2]), tonumber(row[3]), where)
    house.width, house.wall, house.roof, house.sign = tonumber(row[4]), tonumber(row[5]), tonumber(row[6]), row[7]
end

function Parser.well(stage, row, where)
    small(stage, "well", tonumber(row[2]), tonumber(row[3]), where)
end

function Parser.sapling(stage, row, where)
    assert(#row % 3 == 1, where .. ": saplings are x z size")
    for index = 2, #row, 3 do
        small(stage, "sapling", tonumber(row[index]), tonumber(row[index + 1]), where).size = tonumber(row[index + 2])
    end
end

function Parser.colour(stage, row, where)
    for index = 3, #row do stage.colours[picture(row[index], where)] = row[2] end
end

local function plants(kind)
    return function(stage, row, where)
        assert(#row % 2 == 1, where .. ": plants are x z pairs")
        for index = 2, #row, 2 do
            local x, z = tonumber(row[index]), tonumber(row[index + 1])
            local area = assert(stage:area_at(x, z), where .. ": plant is off the plan")
            assert(area.top == 0x00 or area.kind == "walk", where .. ": plant stands on " .. area.name)
            -- `row` is the plant's own picture row; an invented plant off the walked ground has none.
            stage.plants[#stage.plants + 1] = { kind = kind, x = x, z = z, y = area.level,
                row = area.row and z - area.row }
        end
    end
end
for _, kind in ipairs({ "tree", "aloe", "bush", "post", "palisade", "entrance" }) do Parser[kind] = plants(kind) end

function Stage.parse(text, source)
    local stage = setmetatable({ areas = {}, cells = {}, climbs = {}, falls = {}, joins = {}, shaded = {}, huts = {},
        plants = {}, stones = {}, bridges = {}, village = {}, things = {}, raised = {}, blocked = {}, colours = {} }, Stage)
    local line_number = 0
    for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
        line_number = line_number + 1
        local where = string.format("%s:%d", source, line_number)
        -- `#` is also an area letter, so a comment is a line that starts with one or a spaced `  #`.
        local row = words((raw:gsub("^#.*", ""):gsub("%s%s+# .*", "")))
        if row[1] then assert(Parser[row[1]], where .. ": unknown record " .. row[1])(stage, row, where) end
    end
    assert(stage.name and stage.width and stage.z1 > stage.z0, source .. " has no plan")
    stage.x1 = stage.x0 + stage.width
    stage:_walk()
    return stage
end

-- The stages of one guest map.
function Stage.from_filesystem(fs, root, map)
    local stages = {}
    for _, name in ipairs(fs:list(root)) do
        if name:match("^" .. string.format("%02x", map) .. "%-.*%.stage$") then
            stages[#stages + 1] = Stage.parse(fs:read(root .. "/" .. name), root .. "/" .. name)
        end
    end
    return stages
end

function Stage:area_at(x, z)
    local cell = self.cells[key(x, z)]
    return cell and cell.area
end

-- The area of a cell at a point inside it, the point given as offsets from the cell's centre; nil off
-- the plan.
function Stage:half(x, z, east, south)
    local cell = self.cells[key(x, z)]
    if not cell then return nil end
    if cell.corner then
        local corner = CORNERS[cell.corner]
        if east * corner[1] + south * corner[2] > 0 then return cell.cut end
    end
    return cell.area
end

-- The walked picture cells: { level, z, climb } by column and row. An angled cell is not walked, as FFA's
-- diagonal tiles are not.
function Stage:_walk()
    self.walk = {}
    for z = self.z0, self.z1 - 1 do
        for x = self.x0, self.x1 - 1 do
            local cell = self.cells[key(x, z)]
            if cell.area.kind == "walk" and not cell.corner and not self.blocked[key(x, z)] then
                local at = key(x, z - cell.area.row)
                assert(not self.walk[at], string.format("%s: picture cell %d,%d is two places (%s and %s)", self.name, x,
                    z - cell.area.row,
                    self.walk[at] and self.walk[at].area.name or "", cell.area.name))
                self.walk[at] = { area = cell.area, level = cell.area.level, z = z }
            end
        end
    end
    for _, climb in ipairs(self.climbs) do
        for row = climb.first_row, climb.last_row do
            local at = key(climb.x, row)
            assert(not self.walk[at], self.name .. ": a climb crosses walked ground at row " .. row)
            self.walk[at] = { area = climb.top, level = climb.top.level, climb = climb }
        end
    end
    for _, bridge in ipairs(self.bridges) do
        self.walk[key(bridge.x, bridge.row)] = { area = bridge.south, level = bridge.south.level, bridge = bridge }
    end
end

-- The bridge's height at a part of its length, from 0 at its north bank to 1: it climbs, and it is arched.
function Stage.bridge_height(bridge, along)
    local north, south = bridge.north.level, bridge.south.level
    return north + (south - north) * along + BRIDGE_ARCH * math.sin(math.pi * along)
end

function Stage:has_room(room_x, room_z)
    return room_x >= self.rooms.x0 and room_x <= self.rooms.x1 and room_z >= self.rooms.z0 and room_z <= self.rooms.z1
end

-- A room of walked ground for love/world/terrain.lua: levels[row][column] (nil has no floor) and the
-- climbs whose picture rows touch the room, in map picture coordinates.
function Stage:room_levels(room_x, room_z)
    local levels = {}
    for row = 0, ROOM_HEIGHT - 1 do
        levels[row + 1] = {}
        for column = 0, ROOM_WIDTH - 1 do
            local walked = self.walk[key(room_x * ROOM_WIDTH + column, room_z * ROOM_HEIGHT + row)]
            levels[row + 1][column + 1] = walked and walked.level + walked.area.seam or nil
        end
    end
    return levels
end

-- The plant standing on a picture cell, or nil. Its ground is walked only once its FFA tile is gone.
function Stage:plant_at(column, row)
    for _, plant in ipairs(self.plants) do
        if plant.x == column and plant.row == row then return plant end
    end
    return nil
end

function Stage:covers(position)
    return self:has_room(math.floor(position.x / ROOM_WIDTH), math.floor(position.z / ROOM_HEIGHT))
end

-- Where a picture position (x, row in `z`, terrain level in `y`) stands in the 3D world. Feet on a row
-- edge stand on whichever row holds their level.
function Stage:lift(position)
    local column, row = math.floor(position.x), math.floor(position.z)
    local walked = self.walk[key(column, row)]
    if position.z == row and (not walked or walked.level + walked.area.seam ~= position.y) then
        local above = self.walk[key(column, row - 1)]
        if above and (above.level + above.area.seam == position.y or not walked) then walked = above end
    end
    if not walked then return nil end
    local bridge = walked.bridge
    if bridge then
        local along = position.z - bridge.row
        return { x = position.x, y = Stage.bridge_height(bridge, along), z = bridge.z0 + (bridge.z1 - bridge.z0) * along }
    end
    local climb = walked.climb
    if climb then
        local down, drop = position.z - climb.first_row, climb.top.level - climb.bottom.level
        return { x = position.x, y = climb.top.level - down, climbing = true,
            z = climb.z + 1 + (climb.kind == "vine" and CLIMB_GAP * math.min(1, 2 * down, 2 * (drop - down))
                or climb.run * down / drop) }
    end
    local cell = key(column, math.floor(position.z + walked.area.row))
    return { x = position.x, y = walked.level + (self.raised[cell] or 0), z = position.z + walked.area.row }
end

Stage.CORNERS = CORNERS

return Stage
