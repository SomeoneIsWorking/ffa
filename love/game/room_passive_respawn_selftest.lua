local Lifecycle = require("love.game.room_npc_lifecycle")
local Respawn = require("love.game.room_passive_respawn")
local Roster = require("love.game.room_npc_roster")

local Selftest = {}

local function npc_assets()
    local definition = {
        actor_id = 0x10, collision_byte = 0x87,
        record_bytes = string.char(0x87, 0) .. string.rep("\0", 22),
        metasprites = { bytes = string.rep("\0", 36) }, vram_tile_base = 0,
        tile_order = { entries = string.char(0, 0) }, graphics = { tile_count = 1, bytes = string.rep("\0", 16) },
    }
    return { definitions = { [0x10] = definition }, stats = { [0x10] = {
        speed = 1, base_hp = 4, record_bytes = string.char(1, 4) .. string.rep("\0", 12),
    } } }
end

local function story(op)
    return { source = { rom_offset = 1 }, programs = { [1] = { instructions = { { op = op } } } } }
end

-- An area of two activation spawns; the fake runtime records what the respawn attaches.
local function area(defeated_op)
    local random = { next_byte = function() return 0 end }
    local world = { floor_at = function() return 3 end }
    local lifecycle = assert(Lifecycle.new({}, { actors = {} }, random, world))
    local assets = npc_assets()
    local requests = {
        { npc_type = 0x10, column = 0, source_tile = { x = 4, y = 5 }, position_xz = { x = 2, z = 2 } },
        { npc_type = 0x10, column = 0, source_tile = { x = 12, y = 5 }, position_xz = { x = 6, z = 2 } },
    }
    local entries = {}
    for index, request in ipairs(requests) do
        local created = lifecycle:add_source_actor(assets, assert(Roster.source_entry(world, request)))
        assert(created.ok, created.error)
        entries[index] = created.entry
    end
    local attached = {}
    local runtime = { attach_actor = function(_, entry)
        attached[#attached + 1] = entry
        return { ok = true }
    end }
    local respawn = assert(Respawn.new({ all_enemies_defeated_story = story(defeated_op) }, requests,
        entries, lifecycle, assets, world))
    return respawn, lifecycle, entries, attached, runtime
end

local function kill(lifecycle, entry)
    entry.active = false
    assert(lifecycle:commit_death(entry.object_id, { ok = true, converted = false }).ok)
end

function Selftest.run()
    local respawn, lifecycle, entries, attached, runtime = area("end")
    local near = { x = 2, y = 3, z = 2 + Respawn.RESPAWN_DISTANCE - 0.5 }
    local far = { x = 2, y = 3, z = 2 + Respawn.RESPAWN_DISTANCE }
    local alive = respawn:tick(far, runtime)
    assert(alive.ok and #alive.respawned == 0 and #attached == 0, "a live enemy is never duplicated")
    kill(lifecycle, entries[1])
    local waiting = respawn:tick(near, runtime)
    assert(waiting.ok and #waiting.respawned == 0, "a dead spawn waits while the player is near its point")
    local refilled = respawn:tick(far, runtime)
    local entry = refilled.respawned[1]
    assert(refilled.ok and #refilled.respawned == 1 and attached[1] == entry and entry.actor_id == 0x10
        and entry.position.x == 2 and entry.position.z == 2 and entry.active ~= false,
        "the dead spawn returns at its own point once the player is far")
    assert(#respawn:tick(far, runtime).respawned == 0, "one respawn per death")
    kill(lifecycle, entry)
    assert(#respawn:tick(far, runtime).respawned == 1, "each death earns its own respawn")
    kill(lifecycle, respawn.points[1].occupant)
    while lifecycle:can_add_source_actor() do
        assert(lifecycle:add_source_actor(npc_assets(), assert(Roster.source_entry(respawn.world,
            { npc_type = 0x10, position_xz = { x = 9, z = 9 } }))).ok)
    end
    assert(#respawn:tick(far, runtime).respawned == 0, "a respawn waits for a free object record")

    local quest, quest_lifecycle, quest_entries, quest_attached, quest_runtime = area("set_music")
    kill(quest_lifecycle, quest_entries[1])
    assert(#quest:tick(far, quest_runtime).respawned == 0 and #quest_attached == 0,
        "a quest area never refills")
    return true
end

return Selftest
