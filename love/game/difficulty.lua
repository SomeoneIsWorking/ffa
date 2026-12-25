-- The Expert difficulty (docs/plans/0198): what an enemy's blow and the player's blow are worth. In Normal every number is FFA's own.
-- How far on in the story an enemy lives is read off FFA's own tables, the experience it gives and for a boss how hard it hits, so
-- growing stronger always helps the player. Enemies of the early game hit no single blow too hard; later ones grow step by step.
-- `combat` is the player's combat owner, on which love/app/gameplay_tick.lua keeps { expert, moogle, max_hp }.
local Difficulty = {}

-- Experience that is the start of the climb, and how many doublings on its top lies.
Difficulty.FIRST_EXPERIENCE, Difficulty.DOUBLINGS = 15, 4
Difficulty.FIRST_BOSS_TOUCH, Difficulty.LAST_BOSS_TOUCH = 30, 200
-- What the last enemies gain: half again the power and four times the health; a boss, with health enough of its own, less.
Difficulty.POWER, Difficulty.HEALTH, Difficulty.BOSS_POWER, Difficulty.BOSS_HEALTH = 0.5, 3, 0.25, 0.5
-- The most a blow of the first enemies takes, as a share of the player's whole health.
Difficulty.FIRST_SHARE = 1 / 3
Difficulty.MOOGLE_FRAMES = 240

local function boss_place(boss)
    local hardest = 0
    for _, stats in ipairs(boss.definition.stats) do hardest = math.max(hardest, stats.touch_damage) end
    return (hardest - Difficulty.FIRST_BOSS_TOUCH) / (Difficulty.LAST_BOSS_TOUCH - Difficulty.FIRST_BOSS_TOUCH)
end

-- 0 for the first enemies, 1 for the last; `enemy` is a creature or a boss's part.
function Difficulty.place(enemy)
    local place
    if enemy.boss then
        place = boss_place(enemy.boss)
    else
        local experience = enemy.stats and enemy.stats.experience or 0
        place = math.log(math.max(experience, 1) / Difficulty.FIRST_EXPERIENCE) / math.log(2) / Difficulty.DOUBLINGS
    end
    return math.max(0, math.min(1, place))
end

-- moogleTempZeroDP 02:78B5: a Moogle has no defence at all; in Expert half of it is left.
function Difficulty.defense(combat)
    local defense = combat.total_dp or 0
    if not combat.moogle then return defense end
    return combat.expert and math.floor(defense / 2) or 0
end

-- The power of an enemy's touch or shot; `place` is nil for what no enemy made.
function Difficulty.power(combat, place, power, boss)
    if not combat.expert or not place then return power end
    return math.min(0xFF, math.floor(power * (1 + place * (boss and Difficulty.BOSS_POWER or Difficulty.POWER))))
end

-- What a blow takes from the player, once it is resolved.
function Difficulty.taken(combat, place, damage)
    if not combat.expert or not place or place >= 0.5 then return damage end
    local share = Difficulty.FIRST_SHARE + (1 - Difficulty.FIRST_SHARE) * place * 2
    return math.min(damage, math.ceil((combat.max_hp or 0xFFFF) * share))
end

-- What the player's blow takes from an enemy: its greater health, told as less damage.
function Difficulty.dealt(combat, enemy, damage)
    if not combat or not combat.expert or damage <= 0 then return damage end
    return math.max(1, math.ceil(damage / (1 + Difficulty.place(enemy) * (enemy.boss and Difficulty.BOSS_HEALTH or Difficulty.HEALTH))))
end

-- Poison in Expert takes half as much and never the last of the player's health.
function Difficulty.poison(combat, damage, current_hp)
    if not combat or not combat.expert then return damage end
    return math.min(math.ceil(damage / 2), math.max(current_hp - 1, 0))
end

return Difficulty
