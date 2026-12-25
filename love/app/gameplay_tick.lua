-- One fixed-step gameplay tick, from the input frame to the player's move: status and buff timers, the
-- attack, item or spell and its state, NPCs and projectiles, the door check, the move and its
-- object touch, the shield contact pass, area activation and the touch triggers.
local BlowEffects = require("love.app.blow_effects")
local BossFight = require("love.app.boss_fight")
local BossTick = require("love.app.boss_tick")
local LiveTiles = require("love.app.live_tiles")
local NpcDeathScript = require("love.app.npc_death_script")
local ObjectTouch = require("love.app.object_touch")
local PlayerAttack = require("love.app.player_attack")
local PlayerContact = require("love.app.player_contact")
local PlayerStatusFlow = require("love.app.player_status_flow")
local RoomDoor = require("love.app.room_door")
local RoomFlow = require("love.app.room_flow")
local RoomTouch = require("love.app.room_touch")
local PushObject = require("love.app.push_object")
local ShieldContactSession = require("love.game.player_shield_contact_session")
local Simulation = require("love.game.simulation")
local PlayerStatus = require("love.game.player_status")
local SpellSparks = require("love.app.spell_sparks")

local GameplayTick = {}

local function tick_timers(app)
    PlayerStatusFlow.tick(app)
    local timer_result = app.player_effects:advance_normal_timers()
    assert(timer_result.ok, timer_result.error)
    assert(app.player_effects:advance_stat_buff().ok)
    local expired = app.player_effects:expire_stat_buff()
    assert(expired.ok, expired.error)
end

local function tick_actors(app)
    -- updateNPCsAndBoss 00:27CE runs the boss first.
    BossTick.run(app)
    local npc_update = app.npc_runtime:tick(app.simulation.position, app.player_vitals.current_hp)
    assert(npc_update.ok, "NPC runtime failed")
    local settled = app.room_session:settle_actors(npc_update.chest_selections, app.npc_runtime,
        app.simulation.position)
    assert(settled.ok, settled.error)
    NpcDeathScript.queue(app, npc_update.chest_selections)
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
    -- moveGridlessObject 01:4D85 takes it past objects, doors and script tiles alike.
    if PlayerAttack.untouchable(app) then return end
    local before_move, pad = app.simulation.position, movement
    movement = app.simulation:course(movement)
    local thrown = PlayerContact.advance_hurt(app)
    local door = thrown and { ok = true } or RoomDoor.before_move(app, movement)
    assert(door.ok, door.error)
    start_found_story(app, door)
    if door.started then app.player_hurt:stop_throw() end
    local stepped = not thrown and app.simulation:walk(door.started and {} or movement, pad)
    local touched = ObjectTouch.after_move(app, before_move, stepped)
    assert(touched.ok, touched.error)
    local held_up = PushObject.after_move(app, before_move, stepped)
    -- checkNpcsForCollisions runs from moveObject, so the pass follows the move and precedes
    -- activation; the owner keeps the direction byte's $40 pushed bit across the facing change.
    local followed = ShieldContactSession.follow(app.player_object, app.simulation.position, app.simulation.facing)
    assert(followed.ok, followed.error)
    PlayerContact.resolve_bodies(app)
    local spiked = PlayerContact.spikes(app, before_move)
    assert(spiked.ok, spiked.error)
    if not held_up then app.simulation:settle_slide(stepped, LiveTiles.words(app)) end
    local activated = RoomFlow.activate(app, false)
    assert(activated.ok, activated.error)
    local probed = RoomTouch.after_move(app, before_move)
    assert(probed.ok, probed.error)
    start_found_story(app, probed)
end

function GameplayTick.run(app, frame)
    local combat = app.player_combat
    combat.expert, combat.moogle = app.settings:get("difficulty") == "expert", app.player_status:has(PlayerStatus.MOOGLE)
    combat.max_hp = app.player_vitals.max_hp
    tick_timers(app)
    -- gameStateNormal 01:49D1 and gameStateAttack 01:4EA9 move the creatures and the boss before the player strikes.
    tick_actors(app)
    PlayerAttack.tick(app, frame)
    app.spell_sparks = app.spell_sparks or SpellSparks.new()
    app.spell_sparks:tick(app)
    app.blow_effects = app.blow_effects or BlowEffects.new()
    app.blow_effects:tick(app)
    RoomTouch.start_waiting(app)
    move_player(app, PlayerAttack.movement(app, frame.actions))
    RoomTouch.start_queued(app)
    PlayerContact.check_death(app)
end

-- What goes on whoever has the word: a tree that falls, sparks that fly.
function GameplayTick.go_on(app)
    if app.tree_felling then app.tree_felling:tick() end
    if app.blow_effects then app.blow_effects:advance() end
end

return GameplayTick
