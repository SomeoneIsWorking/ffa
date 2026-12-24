-- Every weapon, spell and special attack through the shipping App: each ends by itself with the player back in
-- control, and the special ones move the player as FFA's do.
local ActiveAttack = require("love.game.active_attack")
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local Attack = require("love.game.attack")
local AttackView = require("love.app.attack_view")
local Playfield = require("love.game.playfield")
local PushObject = require("love.app.push_object")
local RoomLoad = require("love.app.room_load")
local Walkability = require("love.world.walkability")
local Will = require("love.game.will_charge")

local Selftest = {}
local FACING_KEYS = { east = "right", west = "left", north = "up", south = "down" }

local function step(app, count)
    for _ = 1, count or 1 do app:update(App.FIXED_STEP_SECONDS) end
end

local function press(app, key)
    app.input:keypressed(key)
    step(app)
    app.input:keyreleased(key)
end

local function stand(app, home, facing)
    app.simulation.position = { x = home.x, y = home.y, z = home.z }
    app.simulation.facing = facing
    app.player_vitals.current_hp = app.player_vitals.max_hp
end

-- Runs until nothing of the attack is left; answers the states seen, the functions seen and the ticks.
local function run_out(app, limit, each)
    local states, functions, drawn = {}, {}, 0
    for tick = 1, limit do
        states[app.attack.state] = true
        for _, slot in pairs(app.attack_runtime.slots) do
            if slot.active then functions[slot.function_state] = true end
        end
        drawn = math.max(drawn, #AttackView.list(app))
        if each then each() end
        if app.attack.state == Attack.NORMAL and not app.attack_runtime:is_active() then
            return states, functions, tick, drawn
        end
        step(app)
    end
    error(string.format("attack frame $%02x is not over after %d ticks", app.attack_runtime.attack_animation_frame, limit))
end

-- A flight or a chain that leaves the room and comes back finds its enemies there again.
local function alone(app)
    for index = #app.targets, 1, -1 do
        local target = app.targets[index]
        assert(app.room_npc_lifecycle:release_source_actor(target.object_id).ok)
        assert(app.npc_runtime:retire_defeated_source(target.object_id).ok)
    end
end

-- The sixteen weapons, with and without a full Will bar, each way, standing.
local function assert_every_weapon_ends(app, home)
    local thrown, ordinary = 0, 0
    for weapon_id = 1, 16 do
        app.player_combat.weapon_id = weapon_id
        for _, special in ipairs({ false, true }) do
            for facing in pairs(FACING_KEYS) do
                alone(app)
                stand(app, home, facing)
                app.will_charge.charge = special and Will.MAX_CHARGE or 0
                press(app, "z")
                assert(app.will_charge.charge <= 1, "an attack empties the Will bar")
                local _, functions, _, drawn = run_out(app, 700)
                assert(drawn > 0, "weapon " .. weapon_id .. " draws nothing")
                ordinary = ordinary + 1
                if functions[ActiveAttack.FUNCTION_THROWN] then thrown = thrown + 1 end
                assert(app.simulation.position.x == home.x and app.simulation.position.z == home.z
                    or app.player_combat.weapon_id == 4 or app.player_combat.weapon_id == 11,
                    "only a chain moves the player for good")
            end
        end
    end
    assert(thrown > 0, "no weapon was thrown")
    return ordinary, thrown
end

-- 01:4D8F and 01:4C5D: a full Will bar and a held direction send the sword out with the player behind it, over
-- whatever lies there, and back to where it began.
local function assert_flying_sword(app, home)
    app.player_combat.weapon_id = 1
    for facing in pairs(FACING_KEYS) do
        alone(app)
        stand(app, home, facing)
        app.will_charge.charge = Will.MAX_CHARGE
        app.player_hurt:spike()
        app.input:keypressed(FACING_KEYS[facing])
        press(app, "z")
        app.input:keyreleased(FACING_KEYS[facing])
        local out = 0
        local states = run_out(app, 400, function()
            local at = app.simulation.position
            out = math.max(out, math.abs(at.x - home.x) + math.abs(at.z - home.z))
        end)
        assert(states[Attack.FLYING_SWORD] and states[Attack.SWORD_RETURN], "the sword does not fly " .. facing)
        assert(out > 0.5, "the player does not go with the sword " .. facing)
        assert(app.simulation.position.x == home.x and app.simulation.position.z == home.z,
            "the player does not come back from the " .. facing)
        assert(not app.player_hurt:is_active(), "clearPlayerDamaged")
    end
end

-- 01:4DCB: standing with a full bar the sword turns round the player until A is let go or the time is up.
local function assert_spin(app, home)
    app.player_combat.weapon_id = 1
    local function begin()
        alone(app)
        stand(app, home, "south")
        app.will_charge.charge = Will.MAX_CHARGE
        app.input:keypressed("z")
        step(app, 12)
        assert(app.attack.state == Attack.SPINNING and app.player_combat.main_game_state == Attack.SPINNING)
    end
    begin()
    app.input:keypressed("right")
    step(app, 4)
    app.input:keyreleased("right")
    assert(app.simulation.position.x > home.x and app.simulation.attack_facing, "a spinning player walks")
    app.input:keyreleased("z")
    step(app)
    assert(app.attack.state == Attack.NORMAL and not app.attack_runtime:is_active(), "letting A go ends the spin")
    begin()
    step(app, 480)
    assert(app.attack.state == Attack.NORMAL, "the spin has 480 ticks")
    app.input:keyreleased("z")
end

local function cast(app, spell_id)
    app.inventory.equipped_magic_id = 0x80 + spell_id
    app.player_mana.current_mana = app.player_mana.max_mana
    press(app, "v")
    assert(app.last_player_effect.ok, app.last_player_effect.error)
end

-- Each spell's own frame plays out, Cure's and Mute's too.
local function assert_spells(app, home)
    for spell_id = 1, 8 do
        alone(app)
        stand(app, home, "east")
        app.will_charge.charge = 0
        cast(app, spell_id)
        local _, _, _, drawn = run_out(app, 900)
        assert(drawn > 0, "spell " .. spell_id .. " draws nothing")
    end
end

local function add_enemy(app, position)
    alone(app)
    local created = app.room_npc_lifecycle:add_source_actor(app.room_session.npcs, { kind = "source_npc",
        actor_id = app.enemy_actor, position = { x = position.x, y = position.y, z = position.z },
        direction = "south", direction_index = 3, initial_direction = 8 })
    assert(created.ok, created.error)
    assert(app.npc_runtime:attach_actor(created.entry).ok)
    local enemy = created.entry
    enemy.stats = setmetatable({ immunity_mask = 0, magical_defense = 0 }, { __index = enemy.stats })
    enemy.current_hp, enemy.behavior_delay = 200, 255
    return enemy
end

-- 03:4797 with 01:5C78: the spell strikes, its impact plays on the enemy, and only its end takes the HP. Fire
-- seeks the enemy by itself (01:57EC).
local function assert_spell_damage(app, home)
    for _, spell_id in ipairs({ 5, 7, 8 }) do
        stand(app, home, "east")
        local enemy = add_enemy(app, { x = home.x + 2.5, y = home.y, z = home.z })
        cast(app, spell_id)
        local struck_at
        local _, functions = run_out(app, 900, function()
            enemy.behavior_delay = 255
            local impact = app.attack_runtime.homing_target == enemy and app.attack_runtime:is_active()
            if enemy.pending_damage > 0 and impact then
                struck_at = struck_at or enemy.pending_damage
                assert(enemy.current_hp == 200, "a spell's damage is spent before its impact ends")
            end
        end)
        step(app, 2)
        assert(struck_at and struck_at < 0x8000 and functions[ActiveAttack.FUNCTION_EFFECT], "spell " .. spell_id .. " missed")
        assert(enemy.current_hp < 200 and enemy.current_hp >= 200 - struck_at,
            string.format("spell %d: HP %d after a blow of %d", spell_id, enemy.current_hp, struck_at))
    end
end

-- 03:418B: Slep holds an enemy that is not immune where it stands, and it walks again when the time is up.
local function assert_slep(app, home)
    stand(app, home, "east")
    local enemy = add_enemy(app, { x = home.x + 1, y = home.y, z = home.z + 2 })
    enemy.behavior_delay = 1
    app.will_charge.charge = 0
    cast(app, 4)
    assert(enemy.status_flags >= 0x80, "Slep marks an enemy")
    run_out(app, 900)
    local slept = app.player_effects.npc_status
    local function wanders(ticks)
        local x, z = enemy.position.x, enemy.position.z
        for _ = 1, ticks do
            stand(app, home, "east")
            step(app)
            if enemy.position.x ~= x or enemy.position.z ~= z then return true end
        end
        return false
    end
    -- What it had begun before the spell it ends.
    slept.sleep_remaining_ticks = 6000
    local rests = 0
    while rests < 8 and wanders(300) do rests = rests + 1 end
    assert(rests < 8 and not wanders(600), "a sleeping enemy moves")
    slept.sleep_remaining_ticks = 1
    assert(wanders(2000), "an enemy wakes when Slep is over")
    alone(app)
end

-- What refreshes sparkles on the player: an enemy on the very same pixel is not struck by it (issue 0217).
local function assert_sparkle_strikes_nobody(app, home)
    stand(app, home, "west")
    local enemy = add_enemy(app, { x = home.x, y = home.y, z = home.z })
    local runtime = app.attack_runtime
    runtime.spell_attack, runtime.last_hit_target, runtime.attack_animation_frame = nil, -1, 0x38 -- the sparkle's last frame
    runtime:_strike({ object_id = 0, collision_flags = 0x50, range_pixels = 0, position = enemy.position })
    assert(runtime.last_error == nil and runtime.last_hit_target == -1, "a sparkle struck an enemy")
end

-- A row of the room with nothing in the way for `length` units.
local function clear_row(app, room, length)
    for z = room.z * 8 + 2, room.z * 8 + 7 do
        for x = room.x * 10 + 1, room.x * 10 + 9 - length do
            local at, whole = { x = x, z = z }, true
            at.y = app.world:ground_at(at)
            local from = at
            for pixel = 1, at.y and length * 16 or 0 do
                local to = { x = x + pixel / 16, y = from.y, z = z }
                to.y = Walkability.floor_for_step(app.world, app.prop_collision, from, to)
                if not to.y then whole = false break end
                from = to
            end
            if at.y and whole then return at end
        end
    end
    error("the room has no clear row")
end

-- 01:5D06 and 00:2D22: Ice leaves a snowman; the player walks into it and it goes before the player, half as fast.
local function assert_snowman(app, home)
    home = clear_row(app, app.world:room_position(home), 5)
    stand(app, home, "east")
    add_enemy(app, { x = home.x + 1.5, y = home.y, z = home.z })
    cast(app, 6)
    run_out(app, 900)
    -- Enemies may have come back meanwhile, away from the player.
    local snowman
    for _, target in ipairs(app.targets) do
        if target.actor_id == 0 then snowman = target end
    end
    assert(snowman and PushObject.is_pushable(snowman), "Ice leaves no snowman")
    local from = snowman.position.x
    app.input:keypressed("right")
    step(app, 60)
    app.input:keyreleased("right")
    assert(snowman.position.x > from + 0.5, "the snowman does not move")
    assert(math.abs(snowman.position.x - app.simulation.position.x - 1) <= 1 / 16
        and snowman.position.z == home.z, "the player is not right behind the snowman")
    step(app, 300)
    assert(app.simulation.position.x * 16 % 8 == 0, "the hero ends a push between two lines of the grid (issue 0231)")
    app.input:keypressed("right")
    step(app, 400)
    app.input:keyreleased("right")
    assert(snowman.active ~= false and snowman.position.x - math.floor(home.x / 10) * 10 <= Playfield.MAX_X / 16,
        "a snowman leaves the room")
    -- Where it goes no further it holds nobody (issue 0226).
    local x = app.simulation.position.x
    app.input:keypressed("left")
    step(app, 20)
    app.input:keyreleased("left")
    assert(app.simulation.position.x < x - 0.5, "a snowman that cannot move holds the hero fast")
    -- A floor carries the hero against it, whichever way they look (issue 0231).
    local before = { x = snowman.position.x - 1, y = home.y, z = home.z }
    for _, facing in ipairs({ "north", "west", "east" }) do
        stand(app, { x = before.x + 1 / 8, y = home.y, z = home.z }, facing)
        app.simulation.slide = "east"
        assert(PushObject.after_move(app, before, true) and app.simulation.position == before and not app.simulation.slide,
            "a floor carries the hero through a snowman")
    end
end

-- The river of map $00 (8,10) is as wide as the chain is long, from its very brink.
local function assert_chain_over_river(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    local loaded = RoomLoad.place(app, { map = 0x00, room_x = 8, room_y = 10, tile_x = 2, tile_y = 8 })
    assert(loaded.ok, loaded.error)
    Activation.finish_story(app)
    -- In line with the post, and 14 pixels beside it, where a snap onto the grid would lose it on the way (issue 0218).
    for _, beside in ipairs({ 0, 14 / 16 }) do
        alone(app)
        local home = { x = 81.5, z = 84.5 + beside }
        home.y = assert(app.world:floor_at(home))
        stand(app, home, "east")
        app.player_combat.weapon_id, app.will_charge.charge = 4, 0
        app.input:keypressed("right")
        step(app, 12)
        app.input:keyreleased("right")
        step(app, 8)
        press(app, "z")
        run_out(app, 700)
        local at = app.simulation.position
        assert(at.x >= 84 or at.x < 82, "the chain leaves the hero in the river")
        assert(at.x >= 84, "the chain does not reach the post over the river")
    end
end

-- At 00(9,9) a swing from some pixels behind the brink catches the post only once. The hero ends on one bank or the other, never
-- in between (issue 0228).
local function assert_chain_lands(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    assert(RoomLoad.place(app, { map = 0x00, room_x = 9, room_y = 9, tile_x = 10, tile_y = 11 }).ok)
    Activation.finish_story(app)
    local crossed = 0
    for pixel = 0, 24 do
        alone(app)
        local home = { x = 95, z = 78 - pixel / 16 }
        home.y = app.world:ground_at(home)
        if home.y then
            stand(app, home, "north")
            app.player_combat.weapon_id, app.will_charge.charge = 4, 0
            press(app, "z")
            run_out(app, 700)
            local at = app.simulation.position
            assert(app.world:ground_at(at), string.format("a chain from %.4f leaves the hero over the river", home.z))
            if at.z < 76 then crossed = crossed + 1 end
        end
    end
    assert(crossed > 0, "no chain crosses the river of 00(9,9)")
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    local home = { x = 85, z = 28 }
    home.y = assert(app.world:floor_at(home))
    app.simulation.position = { x = home.x, y = home.y, z = home.z }
    step(app)
    Activation.finish_story(app)
    app.enemy_actor = assert(app.targets[1], "the room has no enemy").actor_id
    alone(app)
    local attacks, thrown = assert_every_weapon_ends(app, home)
    assert_flying_sword(app, home)
    assert_spin(app, home)
    assert_spells(app, home)
    assert_spell_damage(app, home)
    assert_slep(app, home)
    assert_sparkle_strikes_nobody(app, home)
    assert_snowman(app, home)
    assert_chain_over_river(filesystem, rom)
    assert_chain_lands(filesystem, rom)
    print(string.format("player attacks: %d swings of 16 weapons end by themselves (%d thrown), the sword flies out and "
        .. "back, the spin lasts while A is held, eight spells play, three of them spend their damage at the "
        .. "impact's end, and Ice leaves a snowman to push", attacks, thrown))
    return true
end

return Selftest
