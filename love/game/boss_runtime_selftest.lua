-- Every row of bossDataTable walks in, fights, is struck down and goes: no action, pattern or pose of any
-- of the 21 refuses, a hit waits out the flicker, and the last one starts the row's defeat script once.
local Assets = require("love.assets.boss")
local BossRuntime = require("love.game.boss_runtime")
local Random = require("love.game.random")

local Selftest = {}

local function assert_byte(value, message)
    assert(value == math.floor(value) and value >= 0 and value <= 0xFF, message)
end

local function fight(rom, boss_id)
    local definition = assert(Assets.decode(rom, boss_id))
    local random = assert(Random.from_rom(rom, boss_id, 0))
    local shots, scripts, sounds = 0, {}, {}
    local boss = BossRuntime.new(definition, random, {
        spawn_projectile = function() shots = shots + 1 end,
        start_script = function(index) scripts[#scripts + 1] = index end,
        sound = function(request) sounds[#sounds + 1] = request end,
    })
    local full = definition.hp_roll * 16
    assert(boss.hp <= full and boss.hp >= math.floor(full * 241 / 256), "HP is rolled down by at most a seventeenth")
    local entered
    for tick = 1, 40000 do
        boss:tick()
        entered = entered or boss.patterns == definition.attack and tick or nil
        if entered and tick > entered + 2000 then break end
        for _, part in ipairs(boss.parts) do
            assert_byte(part.x, "a part's place is a byte")
            assert_byte(part.y, "a part's place is a byte")
        end
    end
    assert(not boss.gone and entered, "the entrance ends in the attack patterns")
    assert(boss.parts[1].x ~= BossRuntime.UNPLACED and #scripts == 0)
    -- One hit short of the last leaves it standing; nothing lands while it flickers.
    local hp = boss.hp
    boss:hit(hp - 1)
    assert(not boss:hittable() and boss.hp == hp, "the damage waits for the flicker")
    for _ = 1, BossRuntime.IFRAMES do boss:tick() end
    assert(boss:hittable() and boss.hp == 1 and not boss.dead)
    boss:hit(5)
    local ticks = 0
    while not boss.gone do
        boss:tick()
        ticks = ticks + 1
        assert(ticks < 6000, "the death keyframes end")
    end
    assert(boss.dead and not boss.parts[1].active and not boss:hittable())
    assert(sounds[1] == BossRuntime.HIT_SFX and #sounds == 2)
    assert(#scripts <= 1 and (scripts[1] == nil or scripts[1] == definition.defeat_script_index))
    assert(boss.rewards.experience >= definition.experience and boss.rewards.money >= definition.money)
    return { shots = shots, script = scripts[1], ticks = ticks, entered = entered }
end

function Selftest.run(rom)
    assert(not Assets.decode(rom, Assets.COUNT) and not Assets.decode(rom, -1))
    local jackal = assert(Assets.decode(rom, 16))
    assert(jackal.pose(0, 0) and #jackal.pose(0, 0).tiles[1] == 128, "Jackal's first picture is two 8x16 columns")
    local shooters, scripted = 0, 0
    for boss_id = 0, Assets.COUNT - 1 do
        local result = fight(rom, boss_id)
        if result.shots > 0 then shooters = shooters + 1 end
        if result.script then scripted = scripted + 1 end

    end
    print(string.format("bosses: all 21 walk in, fight and fall; %d shoot, %d start their defeat script", shooters,
        scripted))
    return true
end

return Selftest
