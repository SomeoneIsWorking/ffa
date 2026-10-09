-- The behaviour selector's HP branch (call_03_41fc 03:422C): getHP against the NPC's runtime +$0C word,
-- so a spawn HP over 255 (base HP x 4 at spawn) still selects a row instead of refusing.
local NpcBehavior = require("love.game.npc_behavior")

local Selftest = {}

function Selftest.run()
    local table_rows = { [1] = string.rep(string.char(0x21), NpcBehavior.BEHAVIOR_ROW_SIZE),
        [2] = string.rep(string.char(0x22), NpcBehavior.BEHAVIOR_ROW_SIZE) }
    local input = { delay_ticks = 1, movement_speed = 2, current_behavior = 0, random_byte = 0x13,
        npc_x = 0x40, npc_z = 0x40, player_x = 0x80, player_z = 0x80, player_hp = 19, npc_hp = 1008 }
    local below = NpcBehavior.tick(input, string.char(1, 2, 3, 4), table_rows)
    assert(below.ok and below.selection_source == "player_hp_below_npc_hp" and below.candidate_action == 0x22,
        "a 1008 HP villager against a 19 HP player selects its second row")
    input.player_hp = 0x3F0
    local at_least = NpcBehavior.tick(input, string.char(1, 2, 3, 4), table_rows)
    assert(at_least.ok and at_least.selection_source == "player_hp_at_least_npc_hp")
    input.npc_hp = 0x10000
    assert(not NpcBehavior.tick(input, string.char(1, 2, 3, 4), table_rows).ok, "HP is one 16-bit word")
    print("npc behavior: HP selects on 16-bit words (19 below 1008, $3F0 at least 1008)")
    return true
end

return Selftest
