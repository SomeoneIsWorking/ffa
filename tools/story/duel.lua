-- The original's boss fights played again in our game: the same boss and hero, the same random state, the same held keys, tick by
-- tick. The fights come from prieR57's run of the original (tools/compare/duels.py; TASVideos, CC BY 2.0). Usage, from the repository:
-- luajit tools/story/duel.lua DIR [NUMBER [show]]
package.path = "./?.lua;./?/init.lua;" .. package.path
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local BossFight = require("love.app.boss_fight")
local PlayerCombat = require("love.game.player_combat")
local RoomLoad = require("love.app.room_load")

-- ffa::gb::Button's bits, as our keys. Start and Select open menus, which a fight here goes without.
local KEYS = { [0x01] = "right", [0x02] = "left", [0x04] = "up", [0x08] = "down", [0x10] = "z", [0x20] = "v" }
local BRONZE_SHIELD = 28

local function numbers(line)
    local row = {}
    for number in line:gmatch("%-?%d+") do row[#row + 1] = tonumber(number) end
    return row
end

local function read(path)
    local rows, file = {}, assert(io.open(path))
    for line in file:lines() do rows[#rows + 1] = numbers(line) end
    file:close()
    local head = table.remove(rows, 1)
    return head, rows
end

local filesystem = {
    read = function(_, path)
        local file = assert(io.open(path, "rb"))
        local bytes = file:read("*a")
        file:close()
        return bytes
    end,
    exists = function(_, path)
        local file = io.open(path, "rb")
        if file then file:close() end
        return file ~= nil
    end,
    list = function(_, path)
        local names, listing = {}, assert(io.popen("ls '" .. path .. "'"))
        for line in listing:lines() do names[#names + 1] = line end
        listing:close()
        return names
    end,
}

local function dress(app, head)
    local inventory, stats = app.inventory, app.player_stats.values
    app.player_vitals.current_hp, app.player_vitals.max_hp = head[6], head[7]
    app.player_mana.current_mana, app.player_mana.max_mana = head[8], head[9]
    app.progression.level = head[10]
    stats.stamina, stats.power, stats.wisdom, stats.will = head[11], head[12], head[13], head[14]
    app.will_charge.charge = head[15]
    inventory.equipped_weapon_id, inventory.equipped_helm_id, inventory.equipped_armor_id = head[16], head[17], head[18]
    inventory.equipped_shield_id = BRONZE_SHIELD
    assert(PlayerCombat.refresh_from_inventory(app.player_combat, inventory, stats).ok)
end

-- The hero alone in the boss's room, where the original's hero stood when the boss came.
local function arena(rom, head, first)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    app.audio_session.tick = function() return { ok = true } end
    local placed = RoomLoad.place(app, { map = head[2], room_x = head[3], room_y = head[4], tile_x = 8, tile_y = 8 })
    assert(placed.ok, placed.error)
    BossFight.clear(app)
    for index = #app.targets, 1, -1 do
        local target = app.targets[index]
        target.active = false
        app.room_npc_lifecycle:commit_death(target.object_id, { ok = true, converted = false })
        app.npc_runtime:retire_defeated_source(target.object_id)
    end
    dress(app, head)
    local position = app.world:position_from_source({ x = head[3], z = head[4] }, { x = first[2], y = first[3] })
    assert(position, string.format("the hero's place (%d,%d) is not in our room", first[2], first[3]))
    app.simulation.position = position
    app.simulation.facing = ({ [1] = "east", [2] = "west", [4] = "north", [8] = "south" })[first[4] % 16] or "south"
    return app
end

-- The boss as the original's dice made it: the state some draws before the first logged tick that gives the same health.
local function call_boss(app, head, first)
    for back = 0, 12 do
        app.random_state.state0, app.random_state.state1 = (first[7] - back) % 256, first[8]
        assert(BossFight.spawn(app, head[1]).ok)
        if app.boss_fight.runtime.hp == head[5] and app.random_state.state0 == first[7] then return back end
    end
    return nil
end

local function fight(rom, path, show, delay)
    local head, rows = read(path)
    -- A scene holds the boss and the hero at first: the fight begins with the boss's first move, with the dice as they lie then.
    local start = 1
    while rows[start + 1][12] == rows[1][12] and rows[start + 1][13] == rows[1][13] do start = start + 1 end
    local spawned = rows[1]
    rows = { unpack(rows, start) }
    head[6], head[15] = rows[1][5], rows[1][10]
    local app = arena(rom, head, rows[1])
    local back = call_boss(app, head, spawned)
    app.random_state.state0, app.random_state.state1 = rows[1][7], rows[1][8]
    if not back then app.boss_fight.runtime.hp = head[5] end
    local boss = app.boss_fight.runtime
    local hits, lost, parted, theirs, held = 0, 0, nil, 0, {}
    local subtract = app.player_vitals.subtract_damage
    app.player_vitals.subtract_damage = function(self, amount)
        hits, lost = hits + 1, lost + amount
        local result = subtract(self, amount)
        if self.current_hp == 0 then self.current_hp, result.defeated, result.remaining_hp = self.max_hp, false, self.max_hp end
        return result
    end
    local ended
    for tick = 1, #rows - 1 do
        local row, after = rows[tick], rows[tick + 1]
        if after[5] < row[5] then theirs = theirs + 1 end
        local keys = rows[math.max(1, math.min(#rows, tick + delay))][1]
        for bit, key in pairs(KEYS) do
            local down = math.floor(keys / bit) % 2 == 1
            if down and not held[key] then app.input:keypressed(key) elseif held[key] and not down then app.input:keyreleased(key) end
            held[key] = down
        end
        app:update(App.FIXED_STEP_SECONDS)
        if boss.dead or boss.gone then ended = tick break end
        local at = app.world:source_pixel_position(app.simulation.position)
        local off = math.max(math.abs(at.x - after[2]), math.abs(at.y - after[3]))
        if not parted and (off > 1 or boss.hp ~= after[6]) then parted = tick end
        if show and (tick <= 6 or tick % (tonumber(os.getenv("DUEL_EVERY")) or 20) == 0 or parted == tick) then
            local part = boss.parts[1]
            print(string.format("%5d keys %02x  part (%d,%d) / (%d,%d)  original (%d,%d) st%d boss %d hp %d dice %d %d will %d  ours (%.1f,%.1f) st%s boss %d hp %d dice %d %d will %d", tick, keys, after[12], after[13], part.x, part.y,
                after[2], after[3], after[9], after[6], after[5], after[7], after[8], after[10], at.x, at.y, app.attack.state, boss.hp, app.player_vitals.current_hp,
                app.random_state.state0, app.random_state.state1, app.will_charge.charge))
        end
    end
    print(string.format("%s boss %d at level %d: original %d ticks, hit %d times; ours %s, boss %d of %d left, hit %d times for %d; apart from tick %s%s",
        path:match("[^/]+$"), head[1], head[10], #rows, theirs, ended and ended .. " ticks" or "not over", math.max(0, boss.hp), head[5], hits, lost,
        tostring(parted), back and "" or "; other dice"))
end

local rom = filesystem:read("third_party/FFA-Disassembly/rom.gb")
local directory, only, show = arg[1], tonumber(arg[2]), arg[3] == "show"
for number = only or 1, only or 22 do
    local ok, problem = pcall(fight, rom, string.format("%s/%02d.txt", directory, number), show, tonumber(os.getenv("DUEL_DELAY")) or 1)
    if not ok then print(number, problem) end
end
