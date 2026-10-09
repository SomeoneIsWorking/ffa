local Terrain = {}
Terrain.__index = Terrain
local SupportGeometry = require("love.world.support_geometry")

local ROOM_WIDTH = 10
local ROOM_HEIGHT = 8
local VOXEL_SIZE = 1 / 16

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

function Terrain.new()
    return setmetatable({ rooms = {}, cells = {}, climbs = {}, supports = {},
        support_caps = {}, support_sides = {}, spawn = nil }, Terrain)
end

function Terrain:_parse_room(room_x, room_z, text, path)
    local rows = {}
    for _, row in ipairs(content_lines(text)) do
        if row[1] == "level-row" then
            assert(#row == ROOM_WIDTH + 2, string.format("%s level-row must contain 10 cells", path))
            local values = {}
            for index = 3, #row do
                if row[index] ~= "." then
                    values[index - 2] = number(row[index], path)
                end
            end
            rows[#rows + 1] = values
        elseif row[1] == "climb" then
            assert(#row == 12, string.format("%s climb has unexpected fields", path))
            -- Navigation is in source coordinates, so the guest path (fields 2-5) is the corridor;
            -- the world path only places the vine's presentation (TerrainLayout::project_climb).
            self.climbs[#self.climbs + 1] = {
                start_x = number(row[2], path) + room_x * ROOM_WIDTH,
                start_z = number(row[3], path) + room_z * ROOM_HEIGHT,
                end_x = number(row[4], path) + room_x * ROOM_WIDTH,
                end_z = number(row[5], path) + room_z * ROOM_HEIGHT,
                bottom = number(row[10], path),
                top = number(row[11], path),
                half_width = number(row[12], path),
            }
        end
    end
    assert(#rows == ROOM_HEIGHT, string.format("%s must contain 8 level rows", path))
    self.rooms[room_key(room_x, room_z)] = rows
    for z = 1, ROOM_HEIGHT do
        for x = 1, ROOM_WIDTH do
            local level = rows[z][x]
            if level ~= nil then
                self.cells[#self.cells + 1] = {
                    x = room_x * ROOM_WIDTH + x - 1,
                    z = room_z * ROOM_HEIGHT + z - 1,
                    level = level,
                }
            end
        end
    end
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
        elseif row[1] == "spawn" then
            self.spawn = {
                x = number(row[2], path),
                z = number(row[3], path),
                y = number(row[4], path),
            }
        else
            error(path .. " has unknown map record " .. row[1])
        end
    end
end

function Terrain:_parse_spawn(text, path)
    for _, row in ipairs(content_lines(text)) do
        assert(row[1] == "spawn" and #row == 4, string.format("%s accepts one spawn", path))
        self.spawn = {
            x = number(row[2], path),
            z = number(row[3], path),
            y = number(row[4], path),
        }
    end
end

function Terrain.from_filesystem(fs, root)
    local terrain = Terrain.new()
    local files = fs:list(root)
    for _, filename in ipairs(files) do
        local room_x, room_z = filename:match("^00%-(%x%x)%-(%x%x)%.terrain$")
        if room_x then
            local path = root .. "/" .. filename
            terrain:_parse_room(tonumber(room_x, 16), tonumber(room_z, 16), fs:read(path), path)
        end
    end
    local map_path = root .. "/00-map.terrain"
    if fs:exists(map_path) then
        terrain:_parse_map(fs:read(map_path), map_path)
    end
    local start_path = "data/diorama/native-start.txt"
    if fs:exists(start_path) then
        terrain:_parse_spawn(fs:read(start_path), start_path)
    end
    assert(terrain.spawn, "authored terrain does not define a native spawn")
    assert(#terrain.cells > 0, "authored terrain does not define traversable cells")
    terrain.support_caps, terrain.support_sides = SupportGeometry.surfaces(terrain.supports)
    return terrain
end

function Terrain:floor_at(position)
    local room_x = math.floor(position.x / ROOM_WIDTH)
    local room_z = math.floor(position.z / ROOM_HEIGHT)
    local rows = self.rooms[room_key(room_x, room_z)]
    local x = math.floor(position.x - room_x * ROOM_WIDTH) + 1
    local z = math.floor(position.z - room_z * ROOM_HEIGHT) + 1
    local best = rows and x >= 1 and x <= ROOM_WIDTH and z >= 1 and z <= ROOM_HEIGHT
        and rows[z][x] or nil
    -- Source-projected supports affect presentation Z, not the map-space floor query.
    for _, support in ipairs(self.supports) do
        if (best == nil or support.level > best)
            and SupportGeometry.contains(support.points, position) then
            best = support.level
        end
    end
    return best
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
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.z) ~= "number"
        or position.x < 0 or position.z < 0 or position.x ~= position.x or position.z ~= position.z then
        return nil
    end
    return { x = math.floor(position.x / ROOM_WIDTH), z = math.floor(position.z / ROOM_HEIGHT) }
end

-- Project an authored map position into the room-local unsigned source pixels used by FFA's
-- object routines. Attack objects keep this byte domain separate from their continuous authored
-- position, so offsets may wrap without changing the room anchor used for floor queries.
function Terrain:source_pixel_position(position)
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.z) ~= "number"
        or position.x < 0 or position.z < 0 or position.x ~= position.x or position.z ~= position.z then
        return nil
    end
    local room_x = math.floor(position.x / ROOM_WIDTH)
    local room_z = math.floor(position.z / ROOM_HEIGHT)
    local pixel_x = math.floor((position.x - room_x * ROOM_WIDTH) * 16 + 0.5)
    local pixel_y = math.floor((position.z - room_z * ROOM_HEIGHT) * 16 + 0.5)
    if pixel_x < 0 or pixel_x > 0xFF or pixel_y < 0 or pixel_y > 0xFF then
        return nil
    end
    return { x = pixel_x, y = pixel_y }
end

function Terrain:position_from_source(room, source)
    if type(room) ~= "table" or type(room.x) ~= "number" or type(room.z) ~= "number"
        or type(source) ~= "table" or type(source.x) ~= "number" or type(source.y) ~= "number"
        or source.x < 0 or source.x > 0xFF or source.y < 0 or source.y > 0xFF then
        return nil
    end
    return self:project_position({ x = room.x * ROOM_WIDTH + source.x / 16,
        z = room.z * ROOM_HEIGHT + source.y / 16 })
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

function Terrain:floor_for_step(from, destination)
    local source_level = self:floor_at(from)
    local destination_level = self:floor_at(destination)
    if source_level == nil or destination_level == nil then
        return nil
    end
    if source_level == destination_level or self:_climb_allows(from, destination, source_level, destination_level) then
        return destination_level
    end
    return nil
end

return Terrain
