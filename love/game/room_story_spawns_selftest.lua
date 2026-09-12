local Lifecycle = require("love.game.room_npc_lifecycle")
local RoomSpawns = require("love.game.room_npc_spawns")
local Spawn = require("love.assets.npc_spawn")
local StorySpawns = require("love.game.room_story_spawns")

local Selftest = {}

local function spawn_rows()
    local rows = {}
    for row_index = 1, Spawn.ROW_COUNT do
        local columns = {}
        for column = 1, Spawn.COLUMNS do
            columns[column] = { min_count = 0, max_count = 0, choices = { 0x10, 0x10, 0x10, 0x10 },
                locations = {}, random_location = false }
        end
        rows[row_index] = columns
    end
    rows[1][1].min_count, rows[1][1].max_count = 1, 1
    rows[1][1].locations = { { x = 4, y = 5 } }
    return { rows = rows }
end

local function npc_assets()
    local definition = {
        actor_id = 0x10, collision_byte = 0x87,
        record_bytes = string.char(0x87, 0) .. string.rep("\0", 22),
        metasprites = { bytes = string.rep("\0", 36) }, vram_tile_base = 0,
        tile_order = { entries = string.char(0) }, graphics = { tile_count = 1, bytes = string.rep("\0", 16) },
    }
    return { definitions = { [0x10] = definition }, stats = { [0x10] = {
        speed = 1, base_hp = 4, record_bytes = string.char(1, 4) .. string.rep("\0", 12),
    } } }
end

local function chest_assets()
    return { actors = {} }
end

function Selftest.run()
    local random = { next_byte = function() return 0 end }
    local spawns = assert(RoomSpawns.new(spawn_rows(), random))
    local world = {
        source_pixel_position = function() return { x = 16, y = 16 } end,
        floor_at = function() return 3 end,
    }
    local lifecycle = assert(Lifecycle.new({}, chest_assets(), random, world))
    local changed, published = {}, {}
    local story = assert(StorySpawns.new(spawns, npc_assets(), lifecycle,
        { object_allows = function() return { ok = true, allowed = true } end },
        { x = 0, z = 0 }, { position = { x = 1, z = 1 } }, world, random,
        function(types)
            changed = types
            return { ok = true }
        end,
        function(entry)
            published[#published + 1] = entry
            return { ok = true }
        end))
    local selected = story:execute({ op = "set_npc_types", table_index = 0 })
    assert(selected.ok and selected.spawn_types[1] == 0x10 and #changed == 3)
    local spawned = story:execute({ op = "spawn_npc", column = 0 })
    assert(spawned.ok and #spawned.requests == 1 and #published == 1
        and published[1].object_id == 7 and published[1].actor_id == 0x10
        and lifecycle:collision_targets()[1] == published[1])
    return true
end

return Selftest
