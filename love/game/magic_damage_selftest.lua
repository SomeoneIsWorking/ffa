local MagicDamage = require("love.game.magic_damage")
local PlayerCombat = require("love.game.player_combat")

local Selftest = {}

function Selftest.run()
    local base = MagicDamage.resolve({ attack_power = 20, magic_defense = 4, attack_elements = 0x10,
        weapon_bonus_elements = 0, weakness_mask = 0, immunity_mask = 0, charge = 0, random_byte = 0,
        main_game_state = 0 })
    assert(base.ok and base.queued_damage == 16 and base.base_damage == 16)
    local weak = MagicDamage.resolve({ attack_power = 20, magic_defense = 12, attack_elements = 0x10,
        weapon_bonus_elements = 0x02, weakness_mask = 0x02, immunity_mask = 0, charge = 0x40,
        random_byte = 0xFF, main_game_state = 0 })
    assert(weak.ok and weak.weakness_applied and weak.adjusted_magic_defense == 3
        and weak.base_damage == 34 and weak.full_will_doubled and weak.queued_damage == 76)
    local immune = MagicDamage.resolve({ attack_power = 20, magic_defense = 4, attack_elements = 0x10,
        weapon_bonus_elements = 0, weakness_mask = 0, immunity_mask = 0x10, charge = 0x40, random_byte = 0xFF,
        main_game_state = 0 })
    assert(immune.ok and immune.elementally_immune and immune.queued_damage == 0)
    local power = PlayerCombat.resolve_magic_power(0x17, {}, 2, 2)
    assert(power.ok and power.base_power == 0x17 and power.current_magic_power == 0x19
        and power.total_magic_power == 0x1B)
    return true
end

return Selftest
