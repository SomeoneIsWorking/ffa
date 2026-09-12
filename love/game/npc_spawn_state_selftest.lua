local SpawnState = require("love.game.npc_spawn_state")

local Selftest = {}

function Selftest.run()
    local values, cursor = { 201, 202 }, 0
    local random = { next_byte = function()
        cursor = cursor + 1
        return values[cursor]
    end }
    local definition = { actor_id = 0x11, collision_byte = 0x91,
        record_bytes = string.char(0x91, 0x11) .. string.rep("\0", 22) }
    local stats = { speed = 6, record_bytes = string.char(6, 1) .. string.rep("\0", 12) }
    local state = SpawnState.create(0x11, definition, stats, random)
    assert(state.ok and state.movement_speed == 6 and state.behavior_delay == 2
        and state.current_hp == math.floor((256 - 12) * 4 / 256)
        and state.delay_roll == 201 and state.hp_roll == 202 and cursor == 2)
    values, cursor = { 0, 0 }, 0
    assert(SpawnState.create(0x11, definition, stats, random).current_hp == 4)
    assert(not SpawnState.create(0x12, definition, stats, random).ok)
    assert(not SpawnState.create(0x11, { actor_id = 0x11, record_bytes = "" }, stats, random).ok)
    return true
end

return Selftest
