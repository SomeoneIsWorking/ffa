-- Answers tools/room_draft_check.py's questions about an authored terrain with drafts overlaid,
-- through the shipping parser, corridor rule, movement owner and prop collision.
--
-- stdin, one directive per line:
--   map MM                    the guest map (hex) whose terrain is loaded; required
--   root DIR                  committed terrain directory (its <map>-map.terrain and room files)
--   hide NAME                 leave a committed room file out
--   file PATH N               a virtual file at PATH; its N content lines follow
--   props                     load the map's authored prop collision
--   room X Z                  bound the reach search to this room (repeatable)
--   target X Z                the drafted room whose climbs are checked
--   reach X Z                 report every cell of this room some loaded climb's corridor reaches
--   floor X Z                 report floor_at, ground_at and the standing cell at this map position
--   start X Z                 start a reach search here (map position)
--   spawn                     start a reach search at the New Game spawn; `spawn-map MM` when it is
--                             on another map
--   app ROM                   instead run love/app/authored_reach_selftest.lua over the overlay
-- stdout: floor / climb / path / touch / reach / link / nofloor lines, or `app ok|fail TEXT`.
package.path = "./?.lua;./?/init.lua;" .. package.path
local Terrain = require("love.world.terrain")
local WorldMaps = require("love.world.world_maps")

local ROOM_W, ROOM_H, STEP = 10, 8, 1 / 16

local map, root, hidden, virtual, with_props = nil, nil, {}, {}, false
local rooms, target, reach_room, floors, starts, app_rom, from_spawn = {}, nil, nil, {}, {}, nil, false

local lines = {}
for line in io.lines() do lines[#lines + 1] = line end
local index = 1
while index <= #lines do
    local line = lines[index]
    local words = {}
    for word in line:gmatch("%S+") do words[#words + 1] = word end
    local kind = words[1]
    if kind == "map" then
        map = tonumber(words[2], 16)
    elseif kind == "root" then
        root = words[2]
    elseif kind == "hide" then
        hidden[words[2]] = true
    elseif kind == "file" then
        local count = tonumber(words[3])
        virtual[words[2]] = table.concat(lines, "\n", index + 1, index + count) .. "\n"
        index = index + count
    elseif kind == "props" then
        with_props = true
    elseif kind == "room" then
        rooms[words[2] .. "," .. words[3]] = true
    elseif kind == "target" then
        target = { x = tonumber(words[2]), z = tonumber(words[3]) }
    elseif kind == "reach" then
        reach_room = { x = tonumber(words[2]), z = tonumber(words[3]) }
    elseif kind == "floor" then
        floors[#floors + 1] = { x = tonumber(words[2]), z = tonumber(words[3]) }
    elseif kind == "start" then
        starts[#starts + 1] = { x = tonumber(words[2]), z = tonumber(words[3]) }
    elseif kind == "spawn" then
        from_spawn = true
    elseif kind == "app" then
        app_rom = words[2]
    elseif kind ~= nil then
        error("unknown probe directive " .. kind)
    end
    index = index + 1
end

local function read_disk(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local data = file:read("*a")
    file:close()
    return data
end

local terrain_dir = root or "virtual"
local fs = {
    read = function(_, path)
        if virtual[path] then return virtual[path] end
        return assert(read_disk(path), "missing " .. path)
    end,
    exists = function(_, path)
        return virtual[path] ~= nil or read_disk(path) ~= nil
    end,
    list = function(_, path)
        local names, seen = {}, {}
        if root and path == root then
            local pipe = assert(io.popen("ls " .. path))
            for name in pipe:lines() do
                if not hidden[name] then names[#names + 1] = name; seen[name] = true end
            end
            pipe:close()
        end
        local prefix = path .. "/"
        for virtual_path in pairs(virtual) do
            local name = virtual_path:sub(#prefix + 1)
            if virtual_path:sub(1, #prefix) == prefix and not seen[name] then names[#names + 1] = name end
        end
        table.sort(names)
        return names
    end,
}

if app_rom then
    local ok, result = pcall(function()
        return require("love.app.authored_reach_selftest").run(fs, assert(read_disk(app_rom), "no ROM"))
    end)
    io.write(ok and result and "app ok\n" or ("app fail " .. tostring(result):gsub("\n", " ") .. "\n"))
    return
end

assert(map, "the probe needs a map directive")
-- A map whose first room is being drafted has no terrain yet; it answers like an empty world.
local authored = false
for _, authored_map in ipairs(Terrain.authored_maps(fs, terrain_dir)) do authored = authored or authored_map == map end
local world = authored and Terrain.from_filesystem(fs, terrain_dir, map) or Terrain.new(map)
if from_spawn then
    local spawn = WorldMaps.read_spawn(fs)
    if spawn.map == map then
        starts[#starts + 1] = { x = spawn.x, z = spawn.z }
    else
        io.write(string.format("spawn-map %02x\n", spawn.map))
    end
end
local function value(level)
    return level and string.format("%.17g", level) or "nil"
end
for _, query in ipairs(floors) do
    local cell = world:standing_cell(query)
    io.write(string.format("floor %.17g %.17g %s %s %s\n", query.x, query.z, value(world:floor_at(query)),
        value(world:ground_at(query)), cell and string.format("%d %d", cell.x, cell.z) or "- -"))
end

local function cell_of(point)
    return math.floor(point.x), math.floor(point.z)
end

-- The target file's own climbs, parsed alone so their indices are the file's line order.
if target then
    local name = string.format("%02x-%02x-%02x.terrain", map, target.x, target.z)
    local own = Terrain.from_filesystem({
        read = fs.read, exists = fs.exists,
        list = function() return { name, string.format("%02x-map.terrain", map) } end,
    }, terrain_dir, map)
    for climb_index, climb in ipairs(own.climbs) do
        io.write(string.format("climb %d %.17g %.17g %.17g %.17g %.17g %.17g %.17g\n", climb_index,
            climb.start_x, climb.start_z, climb.end_x, climb.end_z, climb.bottom, climb.top, climb.half_width))
        local on_path = {}
        local length = math.sqrt((climb.end_x - climb.start_x) ^ 2 + (climb.end_z - climb.start_z) ^ 2)
        local samples = math.max(1, math.ceil(length * 64))
        for sample = 0, samples do
            local t = sample / samples
            local x, z = cell_of({ x = climb.start_x + t * (climb.end_x - climb.start_x),
                z = climb.start_z + t * (climb.end_z - climb.start_z) })
            on_path[x .. "," .. z] = { x = x, z = z }
        end
        for _, cell in pairs(on_path) do
            local level = world:floor_at({ x = cell.x + 0.5, z = cell.z + 0.5 })
            io.write(string.format("path %d %d %d %s\n", climb_index, cell.x, cell.z,
                level and string.format("%.17g", level) or "nil"))
        end
        -- A corridor point touches every cell its feet would stand on there (Terrain:feet_cells).
        local reach = climb.half_width + STEP + 1
        local touched = {}
        for j = math.floor((math.min(climb.start_z, climb.end_z) - reach) / STEP),
                math.ceil((math.max(climb.start_z, climb.end_z) + reach) / STEP) do
            for i = math.floor((math.min(climb.start_x, climb.end_x) - reach) / STEP),
                    math.ceil((math.max(climb.start_x, climb.end_x) + reach) / STEP) do
                local point = { x = i * STEP, z = j * STEP }
                if Terrain.climb_contains(climb, point) then
                    for _, cell in ipairs(world:feet_cells(point)) do
                        local key = cell.x .. "," .. cell.z
                        if not on_path[key] and (cell.level == climb.bottom or cell.level == climb.top) then
                            touched[key .. "," .. cell.level] = cell
                        end
                    end
                end
            end
        end
        local keys = {}
        for key in pairs(touched) do keys[#keys + 1] = key end
        table.sort(keys)
        for _, key in ipairs(keys) do
            local cell = touched[key]
            io.write(string.format("touch %d %d %d %.17g\n", climb_index, cell.x, cell.z, cell.level))
        end
    end
end

local function corridor_reaches(climb, cx, cz)
    for j = 0, 15 do
        for i = 0, 15 do
            if Terrain.climb_contains(climb, { x = cx + i * STEP, z = cz + j * STEP }) then return true end
        end
    end
    return false
end

if reach_room then
    for _, climb in ipairs(world.climbs) do
        for cz = reach_room.z * ROOM_H, reach_room.z * ROOM_H + ROOM_H - 1 do
            for cx = reach_room.x * ROOM_W, reach_room.x * ROOM_W + ROOM_W - 1 do
                if corridor_reaches(climb, cx, cz) then
                    io.write(string.format("reach %d %d %.17g %.17g\n", cx, cz, climb.bottom, climb.top))
                end
            end
        end
    end
end

if #starts > 0 then
    local Reach = require("love.game.navigation_reach")
    local obstruction
    if with_props and fs:exists(WorldMaps.props_path(map)) then
        local Props = require("love.world.props")
        local PropCollision = require("love.world.prop_collision")
        obstruction = PropCollision.new(Props.from_filesystem(fs, WorldMaps.props_path(map), WorldMaps.VOXEL_PATH))
    end
    local bounded = {
        floor_for_step = function(_, from, destination)
            local key = math.floor(destination.x / ROOM_W) .. "," .. math.floor(destination.z / ROOM_H)
            if not rooms[key] then return nil end
            return world:floor_for_step(from, destination)
        end,
    }
    local seen, links = {}, {}
    -- A step links the cells the feet stand on before and after it.
    local function on_step(from, reached)
        local a, b = world:standing_cell(from), world:standing_cell(reached)
        if a.x ~= b.x or a.z ~= b.z then links[string.format("%d %d %d %d", a.x, a.z, b.x, b.z)] = true end
    end
    for _, start in ipairs(starts) do
        local level = world:floor_at(start)
        if level == nil then
            io.write(string.format("nofloor %.17g %.17g\n", start.x, start.z))
        else
            Reach.search(bounded, obstruction, { x = start.x, y = level, z = start.z }, seen, on_step)
        end
    end
    local ordered = {}
    for link in pairs(links) do ordered[#ordered + 1] = link end
    table.sort(ordered)
    for _, link in ipairs(ordered) do io.write("link ", link, "\n") end
end
