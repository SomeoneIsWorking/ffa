-- The dungeons (data/diorama/dungeons/*.dungeon): the rooms of maps $02-$06 and $08-$0D, which FFA composes of one room shell
-- and a set of objects. A file is one dungeon: its look, and room by room what is invented for it beyond FFA's picture.
-- Each room becomes a hand-designed stage (love/world/stage.lua) of its own, all level floor; the room kit
-- (love/render/kit.lua) builds what its live tiles show, and FFA's tiles alone say where one may walk.
local KitTiles = require("love.world.kit_tiles")
local Stage = require("love.world.stage")

local Dungeon = {}

local WIDTH, DEPTH = 10, 8
-- What a file may ask for, and what hangs or lies in a room beyond FFA's picture.
Dungeon.WALLS = { ashlar = true, brick = true, hull = true, panel = true, rock = true, ice = true, crystal = true, bark = true, marble = true }
Dungeon.FLOORS = { cobble = true, flags = true, boards = true, chequer = true, earth = true, tiles = true, paving = true, bricks = true }
Dungeon.DRESSING = { window = true, banner = true, torch = true, shelf = true, arms = true, chains = true, painting = true, roots = true, niche = true,
    tapestry = true, crack = true, moss = true, trickle = true, gems = true, web = true, mirror = true, clock = true, ore = true, icicles = true,
    puddle = true, stain = true, tuft = true, scatter = true, mushrooms = true, skull = true, candles = true, books = true, pipe = true,
    props = true, tools = true, stalactites = true, column = true, fissure = true, fossil = true, barnacles = true, claws = true, tomb = true, runes = true,
    fall = true, victim = true, embers = true, shells = true, leaves = true, root = true, patch = true, crystals = true, planks = true, coins = true,
    stained = true, slit = true, bars = true, porthole = true, gauge = true, map = true, lantern = true, hearth = true, cupboard = true, curtain = true, trophy = true,
    coffin = true, rack = true, relief = true, fountain = true, starchart = true, sun = true, glyphs = true, blocked = true, vines = true,
    straw = true, bones = true, papers = true, petals = true, shards = true, drain = true, mat = true, coil = true }
-- What covers as many cells as it is told to, under whatever stands there.
Dungeon.BROAD = { rug = true, inlay = true, star = true, tree = true, rose = true, moon = true, ripple = true, rill = true, chalk = true, drift = true }
for kind in pairs(Dungeon.BROAD) do Dungeon.DRESSING[kind] = true end
local LOOKS = { wall = Dungeon.WALLS, floor = Dungeon.FLOORS }

local function options(row, from, into, where, looks)
    for index = from, #row do
        local name, value = row[index]:match("^(%l+)=(%S+)$")
        assert(name, where .. ": " .. row[index] .. " is not name=value")
        assert(not looks or not LOOKS[name] or LOOKS[name][value], where .. ": there is no " .. name .. " " .. value)
        into[name] = value
    end
    return into
end

-- { name, look, colours, rooms = { { map, x, z, look, dressing } } }
function Dungeon.parse(text, path)
    local dungeon, room = { colours = {}, rooms = {} }, nil
    local number = 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        number = number + 1
        local row, where = {}, path .. ":" .. number
        for word in line:gsub("%s*#.*", ""):gmatch("%S+") do row[#row + 1] = word end
        if row[1] == "dungeon" then
            assert(not dungeon.name and #row >= 2, where .. ": a file is one dungeon")
            dungeon.name = row[2]
        elseif row[1] == "look" then
            assert(dungeon.name and not room, where .. ": the look comes before the rooms")
            dungeon.look = options(row, 2, dungeon.look or {}, where, true)
        elseif row[1] == "colour" then
            -- A room's own colours, after its line, stand over the dungeon's.
            if room and room.colours == dungeon.colours then
                room.colours = {}
                for role, palette in pairs(dungeon.colours) do room.colours[role] = palette end
            end
            options(row, 2, (room or dungeon).colours, where)
        elseif row[1] == "room" then
            local map, x, z = tonumber(row[2] or "", 16), (row[3] or ""):match("^(%d),(%d)$")
            assert(map and x and KitTiles.of(map), where .. ": room MAP X,Z")
            assert(dungeon.look and dungeon.look.wall and dungeon.look.floor, where .. ": the look names a wall and a floor")
            room = { map = map, x = tonumber(x), z = tonumber(z), dressing = {}, colours = dungeon.colours, look = setmetatable(options(row, 4, {}, where, true), { __index = dungeon.look }) }
            dungeon.rooms[#dungeon.rooms + 1] = room
        elseif row[1] then
            -- KIND column [row [width [depth]]]: on the far wall without a row, on the floor or a wall cell with one.
            assert(room and Dungeon.DRESSING[row[1]] and tonumber(row[2]) and #row <= 5, where .. ": unknown record " .. row[1])
            local thing = { kind = row[1], x = tonumber(row[2]), z = tonumber(row[3] or 0), width = tonumber(row[4] or 1), depth = tonumber(row[5] or 1) }
            assert(thing.z and thing.x >= 0 and thing.x + thing.width <= WIDTH and thing.z >= 0 and thing.z + thing.depth <= DEPTH, where .. ": outside the room")
            room.dressing[#room.dressing + 1] = thing
        end
    end
    assert(dungeon.name and #dungeon.rooms > 0, path .. " holds no dungeon")
    return dungeon
end

-- One room as a stage: a plain floor under FFA's tiles, which the kit reads.
function Dungeon.stage(dungeon, room)
    local lines = { string.format("stage %s-%02x-%d-%d map=%02x rooms=%d,%d:%d,%d origin=%d,%d indoors=1", dungeon.name, room.map, room.x, room.z, room.map,
        room.x, room.z, room.x, room.z, room.x * WIDTH, room.z * DEPTH), "area f floor 0 $00 0 walk" }
    for z = room.z * DEPTH, room.z * DEPTH + DEPTH - 1 do lines[#lines + 1] = string.format("plan %d %s", z, ("f"):rep(WIDTH)) end
    local stage = Stage.parse(table.concat(lines, "\n"), dungeon.name)
    stage.kit = { tiles = KitTiles.of(room.map), look = room.look, colours = room.colours, dressing = room.dressing, x = room.x, z = room.z }
    return stage
end

-- Every dungeon file under `root`.
function Dungeon.all(fs, root)
    local found = {}
    for _, name in ipairs(fs:list(root)) do
        if name:match("%.dungeon$") then
            local path = root .. "/" .. name
            found[#found + 1] = Dungeon.parse(fs:read(path), path)
        end
    end
    return found
end

-- The stages of one map's dungeon rooms, but for rooms `taken` by a stage of their own.
function Dungeon.stages(dungeons, map, taken)
    local stages, seen = {}, {}
    for _, dungeon in ipairs(dungeons) do
        for _, room in ipairs(dungeon.rooms) do
            if room.map == map then
                local at = Stage.key(room.x, room.z)
                assert(not seen[at], string.format("room %02x %d,%d is in %s and in %s", map, room.x, room.z, dungeon.name, seen[at] or ""))
                seen[at] = dungeon.name
                for _, stage in ipairs(taken) do assert(not stage:has_room(room.x, room.z), string.format("room %02x %d,%d has a stage of its own", map, room.x, room.z)) end
                stages[#stages + 1] = Dungeon.stage(dungeon, room)
            end
        end
    end
    return stages
end

return Dungeon
