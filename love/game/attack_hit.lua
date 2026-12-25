-- What an attack object's touch does to an enemy or a boss's part: the damage half of
-- enemyCollisionHandling 03:46F0/03:474A and bossCollisionHandling 04:4480/04:44D3.
local Difficulty = require("love.game.difficulty")
local MagicDamage = require("love.game.magic_damage")
local TargetHit = require("love.game.target_hit")
local WeaponDamage = require("love.game.weapon_damage")

local AttackHit = {}

-- 03:4724 and 04:44AE: the Blood Sword gives a quarter of the damage back as HP.
AttackHit.BLOOD_SWORD_ID = 9
-- 03:4761: only a spell of exactly these elements, Ice, goes through what it cannot harm.
AttackHit.ICE_ELEMENTS = 0x12
AttackHit.SPECIAL_STATE = 5

local function is_spell(spell)
    return spell ~= nil and not spell.no_effect
end

local function magic(combat, random, spell, stats)
    local input = { attack_power = spell.magic_power, magic_defense = stats.magical_defense or 0,
        attack_elements = spell.attack_elements, weapon_bonus_elements = combat.weapon_bonus_elements,
        weakness_mask = stats.weakness_mask or 0, immunity_mask = stats.immunity_mask or 0,
        charge = spell.will_used or 0, random_byte = 0, main_game_state = combat.main_game_state or 0 }
    local damage = MagicDamage.resolve(input)
    if damage.ok and not damage.elementally_immune and damage.base_damage > 0 then
        input.random_byte = random:next_byte()
        damage = MagicDamage.resolve(input)
    end
    return damage
end

-- An item that swings like a weapon (the Mattock, $48) strikes with the weapon's own power and its own
-- elements (getPlayerAttackElements 00:3DC0).
local function physical(combat, random, spell, stats)
    local power = combat.total_ap or combat.attack_power
    if combat.main_game_state == AttackHit.SPECIAL_STATE then power = math.floor(power * 3 / 4) end
    return WeaponDamage.resolve({ attack_power = power, physical_defense = stats.physical_defense or 0,
        attack_elements = spell and spell.attack_elements or combat.attack_elements,
        weapon_bonus_elements = combat.weapon_bonus_elements, weakness_mask = stats.weakness_mask or 0,
        immunity_mask = stats.immunity_mask or 0, charge = combat.will_charge, random_byte = random:next_byte() })
end

-- `hit` is Combat.first_player_attack_hit's answer. Returns { damage } or { damage = 0, passed = true } when
-- the spell goes through the target as if it were not there.
function AttackHit.strike(combat, random, spell, target, hit, heal_player, sound)
    local function turned_away()
        if target.boss then
            target.boss:refuse_hit()
        elseif type(sound) == "function" then
            sound(TargetHit.IMMUNE_SFX)
        end
        return { damage = 0 }
    end
    local magical = is_spell(spell)
    local ice = magical and spell.attack_elements == AttackHit.ICE_ELEMENTS
    if hit.shielded then return ice and { damage = 0, passed = true } or turned_away() end
    if not combat or not random then return turned_away() end
    local damage = (magical and magic or physical)(combat, random, spell, target.stats or {})
    assert(damage.ok, damage.error)
    if damage.elementally_immune and ice then return { damage = 0, passed = true } end
    if damage.elementally_immune or damage.base_damage == 0 then return turned_away() end
    damage.queued_damage = Difficulty.dealt(combat, target, damage.queued_damage)
    if not magical and combat.weapon_id == AttackHit.BLOOD_SWORD_ID and heal_player then
        heal_player(math.floor(damage.queued_damage / 4))
    end
    if target.boss then
        target.boss:hit(damage.queued_damage)
    else
        TargetHit.wound(target, damage.queued_damage, hit.collision_direction, sound)
        -- 03:4797 stores a spell's damage without the mark 03:473A gives a weapon's, so the recoil leaves it
        -- alone and the end of the spell's impact spends it.
        if magical then target.pending_damage = damage.queued_damage end
    end
    return { damage = damage.queued_damage }
end

return AttackHit
