-- Normal leaves every number as FFA has it; Expert spares the first enemies' victims and climbs from there.
local Difficulty = require("love.game.difficulty")

local Selftest = {}

function Selftest.run()
    local function creature(experience) return { stats = { experience = experience } } end
    local function part(touch) return { boss = { definition = { stats = { { touch_damage = 4 }, { touch_damage = touch } } } } } end
    local normal, expert = { total_dp = 40, max_hp = 30 }, { expert = true, total_dp = 40, max_hp = 30 }
    local last = -1
    for _, experience in ipairs({ 0, 8, 20, 60, 120, 240 }) do
        local place = Difficulty.place(creature(experience))
        assert(place >= last and place <= 1, "the climb never falls")
        last = place
        assert(Difficulty.power(normal, place, 90) == 90 and Difficulty.taken(normal, place, 29) == 29
            and Difficulty.dealt(normal, creature(experience), 50) == 50, "Normal is FFA's own")
    end
    assert(last == 1 and Difficulty.place(creature(8)) == 0 and Difficulty.place(part(28)) == 0 and Difficulty.place(part(200)) == 1)
    assert(Difficulty.taken(expert, 0, 29) == 10 and Difficulty.taken(expert, 1, 29) == 29, "an early blow takes a third at most")
    assert(Difficulty.power(expert, 0, 30) == 30 and Difficulty.power(expert, 1, 120) == 180 and Difficulty.power(expert, 1, 200) == 0xFF
        and Difficulty.power(expert, nil, 70) == 70 and Difficulty.power(expert, 1, 200, true) == 250)
    assert(Difficulty.dealt(expert, creature(8), 50) == 50 and Difficulty.dealt(expert, creature(240), 90) == 23
        and Difficulty.dealt(expert, part(200), 90) == 60 and Difficulty.dealt(expert, creature(240), 0) == 0)
    normal.moogle, expert.moogle = true, true
    assert(Difficulty.defense(normal) == 0 and Difficulty.defense(expert) == 20, "a Moogle has no defence, in Expert half of it")
    assert(Difficulty.poison(normal, 3, 2) == 3 and Difficulty.poison(expert, 3, 20) == 2 and Difficulty.poison(expert, 3, 1) == 0)
    return true
end

return Selftest
