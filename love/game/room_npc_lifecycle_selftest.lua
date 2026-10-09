local Conversion = require("love.game.death_chest_conversion")
local Lifecycle = require("love.game.room_npc_lifecycle")
local Slots = require("love.game.room_object_slots")
local Terrain = require("love.world.terrain")

local Selftest = {}

local function assets()
    local actors = {}
    for actor_id = 0x0C, 0x0F do
        local collision = actor_id == 0x0F and 0xA9 or 0x87
        actors[actor_id] = {
            definition = { actor_id = actor_id, collision_byte = collision,
                record_bytes = string.char(collision, 0) .. string.rep("\0", 22) },
            stats = { speed = 4, record_bytes = string.char(4, 8) .. string.rep("\0", 12) },
            pose = { tiles = { "pose" } },
        }
    end
    return { actors = actors }
end

local function random_sequence(values)
    local cursor = 0
    return { next_byte = function()
        cursor = cursor + 1
        return values[cursor]
    end, cursor = function() return cursor end }
end

function Selftest.run()
    local slots = Slots.new()
    local first = slots:allocate_npc()
    local second = slots:allocate_npc()
    assert(first.ok and first.object_id == 7 and first.runtime_slot == 0
        and second.object_id == 8 and second.runtime_slot == 1)
    assert(slots:release_npc(7).ok and not slots:release_npc(7).ok)
    local reused = slots:allocate_npc()
    assert(reused.object_id == 7 and reused.runtime_slot == 0)

    local world = {
        room_position = function() return { x = 7, z = 5 } end,
        source_pixel_position = function() return { x = 60, y = 44 } end,
        floor_at = function() return 3 end,
        position_from_source = Terrain.position_from_source,
    }
    local source = { kind = "source_npc", active = true, object_id = 7,
        actor_id = 0x11, position = { x = 74, y = 3, z = 43 } }
    local random = random_sequence({ 0x0A, 0x20, 0x0B, 0x30 })
    local lifecycle = assert(Lifecycle.new({ source }, assets(), random, world))
    source.active = false
    local selected = Conversion.resolve(true, 0x11, { 0x11, 0x12, 0x14 }, 0x438,
        { x = 74.5, y = 3, z = 44 })
    local created = lifecycle:commit_death(7, selected)
    assert(created.ok and created.converted and created.chest.actor_id == 0x0C
        and created.chest.object_id == 7 and created.chest.runtime_slot == 0
        and created.chest.open_script_index == 0x438 and created.chest.collision_flags == 0x87
        and created.chest.spawn_state.delay_roll == 0x0A
        and created.chest.spawn_state.hp_roll == 0x20 and random.cursor() == 2)
    local replaced = lifecycle:replace_dynamic_chest(7)
    assert(replaced.ok and replaced.chest.actor_id == 0x0F
        and replaced.chest.open_script_index == nil and replaced.chest.object_id == 7
        and replaced.chest.position.x == 74 and replaced.chest.position.z == 43
        and replaced.chest.collision_flags == 0xA9 and random.cursor() == 4)
    assert(not lifecycle:replace_dynamic_chest(7).ok)
    assert(#lifecycle:collision_targets() == 1)

    local missed_source = { kind = "source_npc", active = true, object_id = 7 }
    local missed_random = random_sequence({})
    local missed = assert(Lifecycle.new({ missed_source }, assets(), missed_random, world))
    missed_source.active = false
    local no_chest = missed:commit_death(7, { ok = true, converted = false })
    assert(no_chest.ok and not no_chest.converted and #missed.chests == 0
        and missed.slots:runtime_slot_for_object(7) == nil and missed_random.cursor() == 0)
    return true
end

return Selftest
