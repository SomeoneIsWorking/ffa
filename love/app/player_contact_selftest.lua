-- The player hurt through the shipping App: an enemy's body takes HP and throws the player, the blinking
-- player is passed through, a spike metatile costs its level times the player's, and an empty bar runs
-- the death script to the title screen (issue 0172).
local App = require("love.app")
local Activation = require("love.app.room_story_activation_selftest")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local PlayerContact = require("love.app.player_contact")
local PlayerHurt = require("love.game.player_hurt")
local RoomLoad = require("love.app.room_load")

local Selftest = {}

local function session(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    for index = #app.targets, 1, -1 do
        local entry = app.targets[index]
        entry.active = false
        assert(app.room_npc_lifecycle:commit_death(entry.object_id, { ok = true, converted = false }).ok)
        assert(app.npc_runtime:retire_defeated_source(entry.object_id).ok)
    end
    app:update(App.FIXED_STEP_SECONDS)
    Activation.finish_story(app)
    return app
end

local function enemy_beside(app)
    local at = app.simulation.position
    return { object_id = 9, active = true, collision_flags = 0x91, direction = 1, damage_timer = 0,
        position = { x = at.x + 0.5, y = at.y, z = at.z },
        stats = { touch_damage = 9, touch_status_effect = 0, touch_elements = 0 } }
end

local function assert_touch(app)
    local enemy = enemy_beside(app)
    local before, x = app.player_vitals.current_hp, app.simulation.position.x
    PlayerContact.touch(app, enemy.stats.touch_damage, 0, enemy.position, 2)
    assert(app.player_vitals.current_hp < before and app.player_hurt:is_thrown(), "a touch hurts and throws")
    assert(not PlayerContact.vulnerable(app), "a blinking player is untouchable")
    for _ = 1, PlayerHurt.HIT_TIMER do app:update(App.FIXED_STEP_SECONDS) end
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.simulation.position.x < x, "the player is thrown away from the enemy on its east")
    assert(PlayerContact.vulnerable(app) and not app.simulation.hurt_hidden, "the hurt state ends")
    return before - app.player_vitals.current_hp
end

-- Makes every metatile a spike of one level for the length of one move; the live map has the real ones in
-- rooms this test does not depend on.
local function assert_spike(app)
    local word = MetatileAttributes.word
    MetatileAttributes.word = function() return 0x2000 end
    local before, at = app.player_vitals.current_hp, app.simulation.position
    assert(app.progression:set_level(1).ok)
    local spiked
    for step = 1, 16 do
        local previous = app.simulation.position
        app.simulation.position = { x = at.x + step / 16, y = at.y, z = at.z }
        spiked = PlayerContact.spikes(app, previous)
        assert(spiked.ok, spiked.error)
        if spiked.level then break end
    end
    MetatileAttributes.word = word
    assert(spiked.level == 2 and before - app.player_vitals.current_hp == 2 and not app.player_hurt:is_thrown()
        and app.player_hurt:is_active(), "a level-2 spike costs a level-1 player 2 HP and throws nobody")
    app.simulation.position = at
end

local function assert_death(app)
    app.player_hurt:clear()
    app.player_vitals:subtract_damage(app.player_vitals.current_hp)
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.room_story_session and app.room_story_session:is_active(), "an empty bar runs script $0007")
    for frame = 1, 4000 do
        if not app.simulation then break end
        if frame % 30 == 0 then app.input:keypressed("z") elseif frame % 30 == 5 then app.input:keyreleased("z") end
        app:update(App.FIXED_STEP_SECONDS)
    end
    app.input:keyreleased("z")
    assert(app.simulation == nil and app.title_screen:is_active(), "the death script ends at the title screen")
end

-- A hero thrown against a tree of the fir wood comes to stand beside it, not in its edge, where no step would go (issue 0224).
local function assert_beside_a_tree(app)
    assert(RoomLoad.place(app, { map = 0x00, room_x = 6, room_y = 12, tile_x = 14, tile_y = 3 }).ok)
    local simulation = app.simulation
    assert(simulation:place({ x = 68 - 1 / 16, y = -1, z = 97.5 }))
    assert(simulation:snap_to_grid().ok)
    local at = simulation.position
    assert(at.y == -1 and app.world:ground_at(at), "the thrown hero stands on ground")
    assert(simulation:tick({ left = true }) or simulation:tick({ up = true }), "and walks on")
end

function Selftest.run(filesystem, rom)
    local app = session(filesystem, rom)
    app.player_vitals:restore_health(app.player_vitals.max_hp)
    local lost = assert_touch(app)
    app.player_hurt:clear()
    assert_spike(app)
    assert_beside_a_tree(session(filesystem, rom))
    assert_death(app)
    print(string.format("player contact: a power-9 touch cost %d HP and threw the player, a level-2 spike cost 2, "
        .. "an empty bar runs script $0007 to the title screen", lost))
    return true
end

return Selftest
