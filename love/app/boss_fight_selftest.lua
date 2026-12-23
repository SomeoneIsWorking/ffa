-- A boss fight through the shipping App: Jackal comes in where $FE put it, its body hurts, the player's
-- sword wounds it and the flicker shields it, the last blow starts its defeat script, and when it is gone
-- the player has its experience and money and the room's all-killed script runs.
local App = require("love.app")
local Assets = require("love.assets.boss")
local Activation = require("love.app.room_story_activation_selftest")
local BossFight = require("love.app.boss_fight")
local BossFigure = require("love.render.boss_figure")
local Scripts = require("love.assets.room_scripts")
local StoryOperations = require("love.app.story_operations")
local VisualEffects = require("love.game.room_story_visual_effects")

local Selftest = {}

local JACKAL = 16

-- An empty room, so nothing but the boss is alive in it.
local function arena(filesystem, rom)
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

local function spawn(app)
    local operations = StoryOperations.new(app, VisualEffects.new(), function() return { ok = true } end)
    local spawned = operations:execute({ op = "spawn_boss", operand = JACKAL })
    assert(spawned.ok, spawned.error)
    return app.boss_fight.runtime
end

local function step(app, count)
    for _ = 1, count or 1 do app:update(App.FIXED_STEP_SECONDS) end
end

local function assert_touch(app, boss)
    local hp = app.player_vitals.current_hp
    for _ = 1, 60 do
        if app.player_vitals.current_hp < hp then break end
        local at = boss.parts[1].position
        if app.world:floor_at(at) then app.simulation.position = { x = at.x, y = at.y, z = at.z } end
        step(app)
    end
    assert(app.player_vitals.current_hp < hp and app.player_hurt:is_active(), "a boss's body hurts")
    assert(app.player_vitals:fill_to_max(app.player_vitals.max_hp).ok)
end

-- Swings with the player held half a unit west of the head until the boss flickers.
local function strike(app, boss)
    for attempt = 1, 400 do
        if boss.pending_damage then return attempt end
        local at = boss.parts[1].position
        local beside = { x = at.x - 1, z = at.z }
        beside.y = app.world:floor_at(beside)
        if beside.y and not app.attack_runtime:is_active() then
            app.simulation.position = beside
            app.simulation:face("east")
            app.input:keypressed("z")
            step(app)
            app.input:keyreleased("z")
        else
            step(app)
        end
    end
    error("the sword never reached the boss")
end

function Selftest.run(filesystem, rom)
    local app = arena(filesystem, rom)
    -- Any script serves as the room's own; this one is a sound and two flashes.
    app.room_session.current.all_enemies_defeated_story = assert(Scripts.story_for_index(rom, 0x0246))
    local boss = spawn(app)
    for _, part in ipairs(boss.parts) do
        assert(app.room_npc_lifecycle.slots.object_in_use[part.object_id], "a part takes an object record")
    end
    assert(not app.room_npc_lifecycle:source_actor(boss.parts[1].object_id))
    step(app)
    assert(app.room_session.census.living == 1, "a live boss is one living enemy")
    step(app, 60)
    local sprites, feet = BossFigure.layout(boss, function(position)
        return { x = position.x, y = position.y or 0, z = position.z }
    end)
    assert(#sprites > 1 and #feet >= 1, "the boss is drawn on the ground")
    assert_touch(app, boss)

    app.player_hurt = Activation.unharmed(app).player_hurt
    app.player_combat.attack_power, app.player_combat.weapon_id = 20, 9
    app.player_vitals.current_hp = 1
    local hp = boss.hp
    strike(app, boss)
    assert(app.player_vitals.current_hp > 1, "the Blood Sword drains a quarter of the damage")
    assert(boss.hp == hp and not boss:hittable(), "the wound is taken when the flicker ends")
    step(app, 30)
    assert(boss.hp < hp and not boss.dead, "the wound is taken")

    boss.hp = 1
    local experience, money = app.progression.experience, app.progression.money
    strike(app, boss)
    local defeat_script = false
    for _ = 1, 600 do
        step(app)
        defeat_script = defeat_script or app.boss_fight ~= nil and app.room_story_session ~= nil
            and app.room_story_session:is_active()
        if not app.boss_fight then break end
    end
    local definition = assert(Assets.decode(rom, JACKAL))
    assert(not app.boss_fight and defeat_script, "the defeat script runs before the boss is gone")
    assert(app.progression.experience >= experience + definition.experience
        and app.progression.money >= money + definition.money, "the boss leaves its experience and money")
    assert(app.room_story_session:is_active(), "the room's all-killed script follows")
    assert(next(boss.parts) and not app.room_npc_lifecycle.slots.object_in_use[boss.parts[1].object_id])
    Activation.finish_story(app)

    spawn(app)
    BossFight.enter_room(app, { x = 0, z = 0 })
    assert(app.boss_fight == nil, "leaving the room ends the fight")
    print("boss fight: Jackal walks in, hurts, is struck by the sword, falls and hands over to the room's script")
    return true
end

return Selftest
