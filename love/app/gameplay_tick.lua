-- One fixed-step gameplay tick, from the input frame to the player's move: status and buff timers, the
-- equipped item or spell, the attack dispatch, NPCs and projectiles, the door check, the move and its
-- object touch, the shield contact pass, area activation and the touch triggers.
local AttackLaunch = require("love.app.attack_launch")
local BossFight = require("love.app.boss_fight")
local BossTick = require("love.app.boss_tick")
local Input = require("love.input")
local ObjectTouch = require("love.app.object_touch")
local PlayerContact = require("love.app.player_contact")
local PlayerStatusFlow = require("love.app.player_status_flow")
local RoomDoor = require("love.app.room_door")
local RoomFlow = require("love.app.room_flow")
local RoomTouch = require("love.app.room_touch")
local ShieldContactSession = require("love.game.player_shield_contact_session")
local Simulation = require("love.game.simulation")

local GameplayTick = {}

local function pressed(frame, button)
    return math.floor(frame.newly_pressed_buttons / button) % 2 == 1
end

local function tick_effects(app, frame)
    PlayerStatusFlow.tick(app)
    local timer_result = app.player_effects:advance_normal_timers()
    assert(timer_result.ok, timer_result.error)
    assert(app.player_effects:advance_stat_buff().ok)
    local expired = app.player_effects:expire_stat_buff()
    assert(expired.ok, expired.error)
    local item_pressed, spell_pressed = pressed(frame, Input.ITEM), pressed(frame, Input.SPELL)
    local effect_requested = app.simulation:can_combat() and (item_pressed or spell_pressed)
    app.last_player_effect = nil
    if app.simulation:can_combat() and item_pressed then
        app.last_player_effect = app.player_effects:use_equipped_item(app.targets,
            app.item_attack_frames.animation_types)
    elseif app.simulation:can_combat() and spell_pressed then
        app.last_player_effect = app.player_effects:cast_equipped_spell(app.targets)
    end
    local launched = app.last_player_effect and app.last_player_effect.ok
    if launched and (app.last_player_effect.attack_spell or app.last_player_effect.no_effect) then
        assert(AttackLaunch.effect(app, app.last_player_effect, frame), "offensive attack frame could not start")
    end
    return effect_requested
end

local function tick_attack(app, frame, effect_requested)
    local started = app.simulation:can_combat() and not effect_requested
        and app.attack:route_input(frame.newly_pressed_buttons, false, 0)
    if started then
        AttackLaunch.weapon(app, frame)
        return
    end
    -- bank01 $4eae-$4ede: gated on state $02, then $4eca runs the pass unconditionally,
    -- so an empty slot table still completes -- issue 0142's whole content.
    app.attack_runtime:tick(BossFight.objects(app, true))
    app.attack:advance_attack_state(function()
        return app.attack_runtime.last_pass or { survivors = 0 }
    end)
end

local function tick_actors(app)
    -- updateNPCsAndBoss 00:27CE runs the boss first.
    BossTick.run(app)
    local npc_update = app.npc_runtime:tick(app.simulation.position, app.player_vitals.current_hp)
    assert(npc_update.ok, "NPC runtime failed")
    local settled = app.room_session:settle_actors(npc_update.chest_selections, app.npc_runtime,
        app.simulation.position)
    assert(settled.ok, settled.error)
    for _, request in ipairs(npc_update.spawn_requests) do
        local spawned = app.projectile_runtime:spawn(request, app.simulation.position)
        assert(spawned.ok, spawned.error)
    end
    local player_facing = Simulation.FACING_INDEX[app.simulation.facing]
    local projectile_update = app.projectile_runtime:tick(app.simulation.position, player_facing, BossFight.objects(app),
        not PlayerContact.vulnerable(app), BossFight.objects(app, true))
    assert(projectile_update.ok, projectile_update.error)
    for _, hit in ipairs(projectile_update.hits) do
        if hit.damage > 0 and PlayerContact.vulnerable(app) then PlayerContact.wound(app, hit, hit.position, hit.direction) end
    end
end

local function start_found_story(app, found)
    if not found.story then return end
    local started = RoomFlow.start_story(app, app.room_session.current, found.story, found.trigger)
    assert(started.ok, started.error)
end

local function move_player(app, movement)
    local before_move = app.simulation.position
    local thrown = PlayerContact.advance_hurt(app)
    local door = thrown and { ok = true } or RoomDoor.before_move(app, movement)
    assert(door.ok, door.error)
    start_found_story(app, door)
    if door.started then app.player_hurt:stop_throw() end
    local stepped = not thrown and app.simulation:tick(door.started and {} or movement)
    local touched = ObjectTouch.after_move(app, before_move, stepped)
    assert(touched.ok, touched.error)
    -- checkNpcsForCollisions runs from moveObject, so the pass follows the move and precedes
    -- activation; the owner keeps the direction byte's $40 pushed bit across the facing change.
    local followed = ShieldContactSession.follow(app.player_object, app.simulation.position, app.simulation.facing)
    assert(followed.ok, followed.error)
    PlayerContact.resolve_bodies(app)
    local spiked = PlayerContact.spikes(app, before_move)
    assert(spiked.ok, spiked.error)
    local activated = RoomFlow.activate(app, false)
    assert(activated.ok, activated.error)
    local probed = RoomTouch.after_move(app, before_move)
    assert(probed.ok, probed.error)
    start_found_story(app, probed)
end

function GameplayTick.run(app, frame)
    local effect_requested = tick_effects(app, frame)
    tick_attack(app, frame, effect_requested)
    local movement = app.attack_runtime:is_active() and {} or frame.actions
    tick_actors(app)
    move_player(app, movement)
    PlayerContact.check_death(app)
end

return GameplayTick
