-- Native leg of tools/check_boss_oracle.py: the shipping love/assets/boss.lua and love/game/boss_runtime.lua
-- on the same boss, random state and hits as the guest's bossUpdate, one line a tick.
--
-- Usage: luajit love/oracle/boss.lua TICKS HIT_TICK HIT_DAMAGE KILL_TICK

package.path = "./?.lua;./?/init.lua;" .. package.path

local Assets = require("love.assets.boss")
local BossRuntime = require("love.game.boss_runtime")
local Random = require("love.game.random")

local ticks, hit_tick, hit_damage, kill_tick = tonumber(arg[1]), tonumber(arg[2]), tonumber(arg[3]), tonumber(arg[4])
local file = assert(io.open("third_party/FFA-Disassembly/rom.gb", "rb"))
local rom = file:read("*a")
file:close()

for boss_id = 0, Assets.COUNT - 1 do
    local random = assert(Random.from_rom(rom, boss_id, 0))
    local shots, scripts = 0, 0
    local boss = BossRuntime.new(assert(Assets.decode(rom, boss_id)), random, {
        spawn_projectile = function() shots = shots + 1 end,
        start_script = function() scripts = scripts + 1 end,
        sound = function() end,
    })
    for tick = 0, ticks - 1 do
        if tick == hit_tick then boss:hit(hit_damage) end
        if tick == kill_tick then boss:hit(0x7FFF) end
        boss:tick()
        local fields = { boss_id, tick, boss.gone and 1 or 0, boss.gone and 0 or boss.hp, random.state0,
            random.state1, shots, scripts }
        if not boss.gone then
            for _, part in ipairs(boss.parts) do
                fields[#fields + 1] = string.format("%d:%d,%d", part.direction, part.x, part.y)
            end
        end
        print(table.concat(fields, " "))
    end
end
