-- What a blow leaves on the NPC it struck, whoever struck it: processHitNpc 03:4A26 holds the damage for the
-- flicker and starts the recoil. A follower's attack works its own damage out (03:479D, 04:450E).
local Difficulty = require("love.game.difficulty")
local DamageReaction = require("love.game.damage_reaction")
local Target = require("love.game.target")
local WeaponDamage = require("love.game.weapon_damage")

local TargetHit = {}
-- .immune 03:47EB.
TargetHit.IMMUNE_SFX = 0x15

-- `sound(request)` may be nil for a runtime with no audio boundary.
function TargetHit.wound(target, damage, collision_direction, sound)
    assert(Target.queue_damage(target, damage))
    local reaction = DamageReaction.begin(target, collision_direction)
    assert(reaction.ok, reaction.error)
    if reaction.play_sfx >= 0 and type(sound) == "function" then
        assert(sound(reaction.play_sfx) ~= nil, "the hit sound effect boundary refused a request")
    end
    for key, value in pairs(reaction.state) do target[key] = value end
    -- 03:4A43: what it was doing ends, on the 8 px grid; a jump (behaviour $20 and up) goes on.
    target.recoil_began = reaction.snap_to_grid or nil
end

-- A follower's projectile on an NPC or a boss's part: its own element and power against the plain physical
-- defence, with neither the player's weakness bonus nor Will. Returns the damage, 0 when it is turned away.
function TargetHit.from_follower(projectile, target, hit, random, main_game_state, sound, combat)
    local stats = target.stats or {}
    local power = projectile.definition.power
    if main_game_state == 5 then power = math.floor(power * 3 / 4) end
    local input = { attack_power = power, physical_defense = stats.physical_defense or 0,
        attack_elements = projectile.definition.element, weapon_bonus_elements = 0,
        weakness_mask = 0, immunity_mask = stats.immunity_mask or 0, charge = 0, random_byte = 0 }
    local damage = hit.shielded and { ok = true, queued_damage = 0, elementally_immune = true }
        or WeaponDamage.resolve(input)
    assert(damage.ok, damage.error)
    if not damage.elementally_immune and input.attack_power >= input.physical_defense then
        input.random_byte = random:next_byte()
        damage = WeaponDamage.resolve(input)
    end
    damage.queued_damage = Difficulty.dealt(combat, target, damage.queued_damage)
    if damage.queued_damage == 0 then
        if target.boss then
            target.boss:refuse_hit()
        elseif type(sound) == "function" then
            sound(TargetHit.IMMUNE_SFX)
        end
        return 0
    end
    if target.boss then
        target.boss:hit(damage.queued_damage)
    else
        TargetHit.wound(target, damage.queued_damage, hit.collision_direction, sound)
    end
    return damage.queued_damage
end

return TargetHit
