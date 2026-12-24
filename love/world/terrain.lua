local Terrain = {}
Terrain.__index = Terrain
local RoundWorld = require("love.world.round_world")
local SupportGeometry = require("love.world.support_geometry")
-- One guest map's connected world: its rooms are <map>-<room x>-<room y>.terrain and its map-space
-- supports <map>-map.terrain, all hex. love/world/world_maps.lua holds one Terrain per authored map.

-- On hand-designed ground a step this low is walked over; anything higher needs a climb.
local LOW_STEP = 0.5
local ROOM_WIDTH = 10
local ROOM_HEIGHT = 8
local VOXEL_SIZE = 1 / 16
-- A level-row token `x<level>` is a blocked cell: it has a floor for presentation but no ground.
local BLOCKED_PREFIX = "x"
-- AoM's surface classes per cell: a top and face class, and the class FFA's
-- picture of the cell shows, `-face` when it shows an upright surface, and the corner whose triangle
-- stands high when AoM cuts the cell diagonally; `.` is none. Presentation only.
local SURFACE_RECORDS = { ["top-row"] = "top", ["face-row"] = "face", ["seen-row"] = "seen",
    ["corner-row"] = "corner" }
local NO_SURFACE = "."
local CORNERS = { nw = true, ne = true, sw = true, se = true }

local function surface_class(token, field, path)
    if token == NO_SURFACE then return nil end
    if field == "corner" then
        assert(CORNERS[token], string.format("%s has malformed corner %s", path, token))
        return token
    end
    local class = field == "seen" and token:gsub("%-face$", "") or token
    assert(class:match("^%l+$"), string.format("%s has malformed %s class %s", path, field, token))
    return token
end

local function fields(line)
    local result = {}
    for value in line:gmatch("%S+") do
        result[#result + 1] = value
    end
    return result
end

local function content_lines(text)
    local result = {}
    for raw in text:gmatch("[^\r\n]+") do
        local content = raw:gsub("#.*", ""):match("^%s*(.-)%s*$")
        if content ~= "" then
            result[#result + 1] = fields(content)
        end
    end
    return result
end

local function number(value, path)
    local result = tonumber(value)
    assert(result, string.format("%s contains a non-numeric value", path))
    return result
end

local function room_key(room_x, room_z)
    return string.format("%02x-%02x", room_x, room_z)
end

local function distance_to_segment(point_x, point_z, start_x, start_z, end_x, end_z)
    local dx = end_x - start_x
    local dz = end_z - start_z
    local length_squared = dx * dx + dz * dz
    if length_squared == 0 then
        dx = point_x - start_x
        dz = point_z - start_z
        return math.sqrt(dx * dx + dz * dz)
    end
    local amount = ((point_x - start_x) * dx + (point_z - start_z) * dz) / length_squared
    amount = math.max(0, math.min(1, amount))
    local nearest_x = start_x + amount * dx
    local nearest_z = start_z + amount * dz
    dx = point_x - nearest_x
    dz = point_z - nearest_z
    return math.sqrt(dx * dx + dz * dz)
end

function Terrain.new(map)
    return setmetatable({ map = map, round = map == RoundWorld.MAP, rooms = {}, blocked = {}, closed = {}, cells = {}, climbs = {}, stages = {},
        supports = {}, support_caps = {}, support_sides = {} }, Terrain)
end

function Terrain:_parse_room(room_x, room_z, text, path)
    local rows, blocked = {}, {}
    local surfaces = { top = {}, face = {}, seen = {}, corner = {} }
    for _, row in ipairs(content_lines(text)) do
        if row[1] == "level-row" then
            assert(#row == ROOM_WIDTH + 2, string.format("%s level-row must contain 10 cells", path))
            local values, blocked_row = {}, {}
            for index = 3, #row do
                local token = row[index]
                if token:sub(1, #BLOCKED_PREFIX) == BLOCKED_PREFIX then
                    token = token:sub(#BLOCKED_PREFIX + 1)
                    blocked_row[index - 2] = true
                end
                if token ~= "." then
                    values[index - 2] = number(token, path)
                end
                assert(not (blocked_row[index - 2] and values[index - 2] == nil),
                    string.format("%s marks a cell with no floor blocked", path))
            end
            rows[#rows + 1] = values
            blocked[#blocked + 1] = blocked_row
        elseif SURFACE_RECORDS[row[1]] then
            local field = SURFACE_RECORDS[row[1]]
            local z = tonumber(row[2])
            assert(#row == ROOM_WIDTH + 2 and z and z >= 0 and z < ROOM_HEIGHT and not surfaces[field][z + 1],
                string.format("%s %s must be one row number and 10 classes, once per row", path, row[1]))
            local classes = {}
            for index = 3, #row do classes[index - 2] = surface_class(row[index], field, path) end
            surfaces[field][z + 1] = classes
        elseif row[1] == "climb" then
            assert(#row == 12, string.format("%s climb has unexpected fields", path))
            -- Navigation is in source coordinates, so the guest path (fields 2-5) is the corridor;
            -- the world path (fields 6-9) only places the vine's presentation.
            self.climbs[#self.climbs + 1] = {
                start_x = number(row[2], path) + room_x * ROOM_WIDTH,
                start_z = number(row[3], path) + room_z * ROOM_HEIGHT,
                end_x = number(row[4], path) + room_x * ROOM_WIDTH,
                end_z = number(row[5], path) + room_z * ROOM_HEIGHT,
                world_start_x = number(row[6], path) + room_x * ROOM_WIDTH,
                world_start_z = number(row[7], path) + room_z * ROOM_HEIGHT,
                world_end_x = number(row[8], path) + room_x * ROOM_WIDTH,
                world_end_z = number(row[9], path) + room_z * ROOM_HEIGHT,
                bottom = number(row[10], path),
                top = number(row[11], path),
                half_width = number(row[12], path),
            }
        end
    end
    assert(#rows == ROOM_HEIGHT, string.format("%s must contain 8 level rows", path))
    -- A room without AoM data (a test fixture) has no classes; one that has a record has all its rows.
    for record, field in pairs(SURFACE_RECORDS) do
        if next(surfaces[field]) then
            for z = 1, ROOM_HEIGHT do
                surfaces[field][z] = surfaces[field][z] or error(string.format(
                    "%s lacks %s %d", path, record, z - 1))
            end
        else
            for z = 1, ROOM_HEIGHT do surfaces[field][z] = {} end
        end
    end
    self.rooms[room_key(room_x, room_z)] = rows
    self.blocked[room_key(room_x, room_z)] = blocked
    for z = 1, ROOM_HEIGHT do
        for x = 1, ROOM_WIDTH do
            local level = rows[z][x]
            if level ~= nil then
                self.cells[#self.cells + 1] = {
                    x = room_x * ROOM_WIDTH + x - 1,
                    z = room_z * ROOM_HEIGHT + z - 1,
                    level = level,
                    walkable = not blocked[z][x],
                    top = surfaces.top[z][x],
                    face = surfaces.face[z][x],
                    seen = surfaces.seen[z][x],
                    corner = surfaces.corner[z][x],
                }
            end
        end
    end
end

-- A hand-designed stage's rooms walk its own ground, in FFA's picture coordinates, at its areas' levels.
function Terrain:adopt_stage(stage)
    self.stages[#self.stages + 1] = stage
    for _, room in pairs(stage.rooms) do
        local rows, blocked = stage:room_levels(room.x, room.z), {}
        for z = 1, ROOM_HEIGHT do
            blocked[z] = {}
            for x = 1, ROOM_WIDTH do
                if rows[z][x] then
                    self.cells[#self.cells + 1] = { x = room.x * ROOM_WIDTH + x - 1,
                        z = room.z * ROOM_HEIGHT + z - 1, level = rows[z][x], walkable = true }
                end
            end
        end
        self.rooms[room_key(room.x, room.z)], self.blocked[room_key(room.x, room.z)] = rows, blocked
    end
    for _, climb in ipairs(stage.climbs) do
        local x = climb.x + 0.5
        self.climbs[#self.climbs + 1] = { start_x = x, end_x = x, start_z = climb.first_row, end_z = climb.last_row + 1,
            world_start_x = x, world_end_x = x, world_start_z = climb.first_row, world_end_z = climb.last_row + 1,
            bottom = climb.bottom.level, top = climb.top.level, half_width = 0.5 }
    end
    for _, bridge in ipairs(stage.bridges) do
        local x = bridge.x + 0.5
        self.climbs[#self.climbs + 1] = { start_x = x, end_x = x, start_z = bridge.row - 1, end_z = bridge.row + bridge.rows + 1,
            world_start_x = x, world_end_x = x, world_start_z = bridge.row - 1, world_end_z = bridge.row + bridge.rows + 1,
            bottom = math.min(bridge.north.level, bridge.south.level), top = math.max(bridge.north.level, bridge.south.level),
            half_width = 0.5 }
    end
    -- A trail is walked at its north end's level; the height it climbs is crossed at its south end.
    for _, trail in ipairs(stage.trails) do
        if stage:area_at(trail.x, trail.z1) == trail.south then
            local x, low, high = trail.x + 0.5, trail.north.level, trail.south.level
            self.climbs[#self.climbs + 1] = { start_x = x, end_x = x, start_z = trail.row + trail.rows - 1, end_z = trail.row + trail.rows + 1,
                world_start_x = x, world_end_x = x, world_start_z = trail.row, world_end_z = trail.row + trail.rows + 1,
                bottom = math.min(low, high), top = math.max(low, high), half_width = 0.5 }
        end
    end
end

-- The plant a hand-designed stage stands on a map cell, or nil.
function Terrain:plant_at(cell_x, cell_z)
    for _, stage in ipairs(self.stages) do
        local plant = stage:plant_at(cell_x, cell_z)
        if plant then return plant end
    end
    return nil
end

-- The tile a designed place draws on a map cell instead of FFA's own, or nil.
function Terrain:clearing_at(cell_x, cell_z)
    for _, stage in ipairs(self.stages) do
        local tile = stage:clearing_at(cell_x, cell_z)
        if tile then return tile end
    end
    return nil
end

-- The kit of the dungeon room a map cell is in, or nil: FFA's tiles alone say where one walks there.
function Terrain:kit_at(cell_x, cell_z)
    for _, stage in ipairs(self.stages) do
        if stage.kit and stage:has_room(math.floor(cell_x / ROOM_WIDTH), math.floor(cell_z / ROOM_HEIGHT)) then return stage.kit end
    end
    return nil
end

-- The hand-designed stage a position is in, or nil.
function Terrain:stage_at(position)
    position = self:inside(position)
    for _, stage in ipairs(self.stages) do
        if stage:covers(position) then return stage end
    end
    return nil
end

function Terrain:_parse_map(text, path)
    local rows = content_lines(text)
    assert(#rows > 0, path .. " holds no map-space record; a map without supports has no map file")
    for _, row in ipairs(rows) do
        if row[1] == "support" then
            local support = {
                name = row[2],
                level = nil,
                source_projected = false,
                closure = "skirts",
                points = {},
            }
            assert(support.name and support.name ~= "", path .. " has unnamed support")
            local index = 3
            local wall
            while index <= #row and row[index]:find("=") do
                local key, value = row[index]:match("([^=]+)=(.*)")
                if key == "level" then
                    support.level = number(value, path)
                    assert(support.level >= 0 and support.level * 16 == math.floor(support.level * 16),
                        path .. " has non-lattice support level")
                elseif key == "wall" then
                    wall = tonumber(value:match("^%$(%x%x)$"), 16)
                    assert(wall, path .. " has malformed support wall art")
                elseif key == "projection" then
                    assert(value == "source" or value == "world", path .. " has invalid support projection")
                    support.source_projected = value == "source"
                elseif key == "closure" then
                    assert(value == "skirts" or value == "facades", path .. " has invalid support closure")
                    support.closure = value
                else
                    error(path .. " has unknown support option " .. key)
                end
                index = index + 1
            end
            assert(wall, path .. " has no support wall art")
            support.wall_metatile = wall
            assert((#row - index + 1) % 2 == 0, path .. " has unpaired support coordinate")
            while index <= #row do
                support.points[#support.points + 1] = {
                    x = number(row[index], path),
                    z = number(row[index + 1], path),
                }
                index = index + 2
            end
            assert(support.level and #support.points >= 3, string.format("%s has malformed support", path))
            self.supports[#self.supports + 1] = support
        else
            error(path .. " has unknown map record " .. row[1])
        end
    end
end

-- The guest maps authored by room files under `root` or by hand-designed places under `stage_root`, ascending.
function Terrain.authored_maps(fs, root, stage_root)
    local seen, maps = {}, {}
    local function collect(directory, pattern)
        for _, filename in ipairs(fs:list(directory)) do
            local map = filename:match(pattern)
            if map and not seen[map] then
                seen[map] = true
                maps[#maps + 1] = tonumber(map, 16)
            end
        end
    end
    collect(root, "^(%x%x)%-%x%x%-%x%x%.terrain$")
    if stage_root then collect(stage_root, "^(%x%x)%-.*%.stage$") end
    table.sort(maps)
    return maps
end

-- `stages` are the map's hand-designed places; a room one covers is not read from its file.
function Terrain.from_filesystem(fs, root, map, stages)
    assert(type(map) == "number" and map >= 0 and map <= 0xFF and map == math.floor(map),
        "authored terrain is loaded per guest map")
    local terrain = Terrain.new(map)
    local prefix = string.format("%02x", map)
    for _, stage in ipairs(stages or {}) do terrain:adopt_stage(stage) end
    for _, filename in ipairs(fs:list(root)) do
        local file_map, room_x, room_z = filename:match("^(%x%x)%-(%x%x)%-(%x%x)%.terrain$")
        if file_map and tonumber(file_map, 16) == map
            and not terrain.rooms[room_key(tonumber(room_x, 16), tonumber(room_z, 16))] then
            local path = root .. "/" .. filename
            terrain:_parse_room(tonumber(room_x, 16), tonumber(room_z, 16), fs:read(path), path)
        end
    end
    local map_path = root .. "/" .. prefix .. "-map.terrain"
    if fs:exists(map_path) then
        terrain:_parse_map(fs:read(map_path), map_path)
    end
    assert(#terrain.cells > 0, string.format("authored terrain for map $%s defines no traversable cells", prefix))
    terrain.support_caps, terrain.support_sides = SupportGeometry.surfaces(terrain.supports)
    return terrain
end

-- A map cell's authored level and whether it is authored ground; nil where it has no floor.
function Terrain:_cell(cell_x, cell_z)
    if self.round then cell_x, cell_z = RoundWorld.cell(cell_x, cell_z) end
    local room_x, room_z = math.floor(cell_x / ROOM_WIDTH), math.floor(cell_z / ROOM_HEIGHT)
    local key = room_key(room_x, room_z)
    local rows = self.rooms[key]
    local x, z = cell_x - room_x * ROOM_WIDTH + 1, cell_z - room_z * ROOM_HEIGHT + 1
    if not rows or rows[z][x] == nil then return nil, false end
    return rows[z][x], not self.blocked[key][z][x]
end

function Terrain:_is_closed(cell_x, cell_z)
    if self.round then cell_x, cell_z = RoundWorld.cell(cell_x, cell_z) end
    return self.closed[cell_x .. "," .. cell_z]
end

-- A position past the edge of the round overworld, as the place it is.
function Terrain:inside(position)
    return self.round and RoundWorld.inside(position) or position
end

-- The authored cells under a feet point, each with its level and whether it is ground now: a position
-- is its feet in AoM's frame, and feet on a row edge stand on both rows (SupportGeometry.feet_cells)
-- of the room whose source frame holds them (room_position). FFA's lower-8px-row probe lands in this
-- set at every 8px-aligned position (issue 0184).
function Terrain:feet_cells(position)
    local cells, room_z = {}, math.floor(position.z / ROOM_HEIGHT)
    for _, cell in ipairs(SupportGeometry.feet_cells(position)) do
        local level, ground = self:_cell(cell.x, cell.z)
        if level ~= nil and math.floor(cell.z / ROOM_HEIGHT) == room_z then
            cells[#cells + 1] = { x = cell.x, z = cell.z, level = level,
                ground = ground and not self:_is_closed(cell.x, cell.z) }
        end
    end
    return cells
end

local function joined(cell, footing)
    if footing == nil then return true end
    for _, from in ipairs(footing) do
        if math.abs(cell.x - from.x) + math.abs(cell.z - from.z) <= 1 then return true end
    end
    return false
end

-- The cell an actor's feet stand on: ground at `level` (default the position's own y) first, then any
-- ground, then the floor under the point. With `footing`, the ground cells a step leaves, only ground
-- that is one of them or shares an edge with one counts, so feet on an edge cannot cut a corner.
function Terrain:standing_cell(position, level, footing)
    level = level or position.y
    local own, ground, under
    for _, cell in ipairs(self:feet_cells(position)) do
        under = under or cell
        if cell.ground and joined(cell, footing) then
            ground = ground or cell
            if cell.level == level then own = own or cell end
        end
    end
    return own or ground or under
end

-- The ground cells an actor at `position` stands on at `level`; nil when it stands on none.
function Terrain:_footing(position, level)
    local footing = {}
    for _, cell in ipairs(self:feet_cells(position)) do
        if cell.ground and cell.level == level then footing[#footing + 1] = cell end
    end
    return #footing > 0 and footing or nil
end

-- The floor at a position and whether it is ground; a support that wins over its cell is ground.
function Terrain:_surface(position, level, footing)
    local cell = self:standing_cell(position, level, footing)
    local best = cell and cell.level
    local ground = cell ~= nil and cell.ground and joined(cell, footing)
    -- Source-projected supports affect presentation Z, not the map-space floor query.
    for _, support in ipairs(self.supports) do
        if (best == nil or support.level > best)
            and SupportGeometry.contains(support.points, position) then
            best, ground = support.level, true
        end
    end
    return best, ground
end

-- Whether this world authors a guest room: its map is this world's and the room has a terrain file.
function Terrain:has_room(map, room)
    return map == self.map and type(room) == "table" and self.rooms[room_key(room.x, room.z)] ~= nil
end

function Terrain:floor_at(position)
    return (self:_surface(position))
end

-- The walkability authority's per-position answer: the ground level, or nil where no actor stands.
function Terrain:ground_at(position)
    local level, ground = self:_surface(position)
    return ground and level or nil
end

-- Whether a map cell is authored ground, before any story closure; nil where it has no floor.
function Terrain:cell_walkable(cell_x, cell_z)
    local level, ground = self:_cell(cell_x, cell_z)
    if level == nil then return nil end
    return ground
end

-- A story tile mutation closes a map cell's ground, or lifts that closure (love/game/room_tile_mutation.lua).
function Terrain:set_cell_closed(cell_x, cell_z, closed)
    self.closed[cell_x .. "," .. cell_z] = closed or nil
end

function Terrain:project_position(position)
    local level = self:floor_at(position)
    if level == nil then return nil end
    local projected = { x = position.x, y = level, z = position.z }
    for _, support in ipairs(self.supports) do
        if support.level == level and SupportGeometry.contains(support.points, position) then
            if support.source_projected then projected.z = projected.z + level end
            break
        end
    end
    return projected
end

function Terrain:room_position(position)
    if self.round and type(position) == "table" and type(position.x) == "number" and type(position.z) == "number"
        and position.x == position.x and position.z == position.z then position = RoundWorld.inside(position) end
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.z) ~= "number"
        or position.x < 0 or position.z < 0 or position.x ~= position.x or position.z ~= position.z then
        return nil
    end
    return { x = math.floor(position.x / ROOM_WIDTH), z = math.floor(position.z / ROOM_HEIGHT) }
end

-- The one projection of an authored map position into the room-local unsigned source pixels of
-- FFA's object routines (wObjectRuntimeData +4/+5 Y/X). The guest's object coordinates are bytes
-- moved by whole pixels, and one pixel is one 1/16 lattice step, so a lattice position maps
-- exactly and a position between lattice points has no guest coordinate and is refused.
function Terrain:source_pixel_position(position)
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.z) ~= "number"
        or position.x < 0 or position.z < 0 or position.x ~= position.x or position.z ~= position.z then
        return nil
    end
    local room_x = math.floor(position.x / ROOM_WIDTH)
    local room_z = math.floor(position.z / ROOM_HEIGHT)
    local pixel_x = (position.x - room_x * ROOM_WIDTH) * 16
    local pixel_y = (position.z - room_z * ROOM_HEIGHT) * 16
    if pixel_x ~= math.floor(pixel_x) or pixel_y ~= math.floor(pixel_y)
        or pixel_x < 0 or pixel_x > 0xFF or pixel_y < 0 or pixel_y > 0xFF then
        return nil
    end
    return { x = pixel_x, y = pixel_y }
end

-- The one source-to-map mapping, the inverse of source_pixel_position: whole source pixels inside the
-- room's 160x128 picture to the map position on its floor. A map position is in the frame floor_at
-- reads; project_position is presentation only.
function Terrain:position_from_source(room, source)
    if type(room) ~= "table" or type(room.x) ~= "number" or type(room.z) ~= "number"
        or room.x < 0 or room.z < 0 or room.x ~= math.floor(room.x) or room.z ~= math.floor(room.z)
        or type(source) ~= "table" or type(source.x) ~= "number" or type(source.y) ~= "number"
        or source.x ~= math.floor(source.x) or source.y ~= math.floor(source.y)
        or source.x < 0 or source.x >= ROOM_WIDTH * 16 or source.y < 0 or source.y >= ROOM_HEIGHT * 16 then
        return nil
    end
    local position = { x = room.x * ROOM_WIDTH + source.x / 16, z = room.z * ROOM_HEIGHT + source.y / 16 }
    position.y = self:floor_at(position)
    if position.y == nil then return nil end
    return position
end

-- A climb's corridor: every point within half-width plus one lattice step of its guest path.
function Terrain.climb_contains(climb, point)
    return distance_to_segment(point.x, point.z, climb.start_x, climb.start_z, climb.end_x, climb.end_z)
        <= climb.half_width + VOXEL_SIZE
end

function Terrain:_climb_allows(from, destination, source_level, destination_level)
    for _, climb in ipairs(self.climbs) do
        local levels_match = (source_level == climb.bottom and destination_level == climb.top)
            or (source_level == climb.top and destination_level == climb.bottom)
        if levels_match and Terrain.climb_contains(climb, from) and Terrain.climb_contains(climb, destination) then
            return true
        end
    end
    return false
end

-- The rooms not yet designed keep levels of their own, so a step between one and a stage has no height to climb.
function Terrain:_leaves_stage(from, destination)
    return (self:stage_at(from) == nil) ~= (self:stage_at(destination) == nil)
end

function Terrain:floor_for_step(from, destination)
    local source_level = self:floor_at(from)
    if source_level == nil then return nil end
    -- On a row edge the destination stands at the step's level, on ground joined to where it starts.
    local destination_level, ground = self:_surface(destination, source_level,
        self:_footing(from, source_level))
    if not ground then return nil end
    if source_level == destination_level or #self.stages > 0 and math.abs(source_level - destination_level) <= LOW_STEP
        or self:_climb_allows(from, destination, source_level, destination_level)
        or #self.stages > 0 and self:_leaves_stage(from, destination) then
        return destination_level
    end
    return nil
end

return Terrain
