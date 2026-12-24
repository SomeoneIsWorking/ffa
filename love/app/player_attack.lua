-- wMainGameState while the player attacks (gameStateNormal 01:4A29, gameStateAttack 01:4EA9 and the special attacks'
-- own states): what the buttons may start, where the player goes meanwhile, and what the sprite shows. The attack
-- objects are love/game/attack_runtime.lua's; the state byte is love/game/attack.lua's.
local Attack = require("love.game.attack")
local AttackLaunch = require("love.app.attack_launch")
local BossFight = require("love.app.boss_fight")
local ChainLanding = require("love.app.chain_landing")
local CollisionDirection = require("love.game.collision_direction")
local Input = require("love.input")
local MattockButton = require("love.app.mattock_button")
local PlayerHurt = require("love.game.player_hurt")
local Simulation = require("love.game.simulation")

local PlayerAttack = {}

-- call_01_4d35: the player keeps this far behind the sword.
PlayerAttack.BEHIND_SWORD = 16
PlayerAttack.SPIN_END_SFX = 0x22
-- call_00_2f3e's pose from a control byte's high nibble; the others leave the player as it stands.
local POSES = { [0x40] = "swing_40", [0x50] = "swing_50", [0x60] = "swing_60", [0x70] = "swing_70", [0x90] = "swing_90" }
local FLIGHT_POSE = "swing_60"
local PAD = { right = Input.RIGHT, left = Input.LEFT, up = Input.UP, down = Input.DOWN }
local ACTIONS = { east = "right", west = "left", north = "up", south = "down" }

local function selected(app)
    local slot = app.attack_runtime.selected_slot
    return slot and slot.runtime or nil
end

local function set_state(app, state)
    app.attack.state, app.attack.dispatch_requested = state, false
    app.player_combat.main_game_state = state
end

-- Back to walking, with nothing of the attack left (playerAttackDestroy 01:5D82).
function PlayerAttack.stop(app)
    app.attack_runtime:destroy_all()
    app.sword_origin, app.chain_pull = nil, nil
    app.attack.state, app.attack.dispatch_requested = Attack.NORMAL, false
    if app.player_combat then app.player_combat.main_game_state = Attack.NORMAL end
    if app.simulation then app.simulation.attack_pose, app.simulation.attack_facing = nil, nil end
end

-- setPlayerCollisionFlags $40 01:4D0E: nothing touches a player that flies with the sword.
function PlayerAttack.untouchable(app)
    return app.attack.state == Attack.FLYING_SWORD or app.attack.state == Attack.SWORD_RETURN
end

local function copy(position)
    return { x = position.x, y = position.y, z = position.z }
end

-- A control byte asked for a state during a launch or a pass.
local function take_requested_state(app)
    local requested = app.attack_runtime.requested_state
    if not requested then return false end
    app.attack_runtime.requested_state = nil
    if requested == Attack.FLYING_SWORD then
        app.sword_origin = copy(app.simulation.position)
        app.simulation.attack_pose = FLIGHT_POSE
    end
    -- doSwordFlyingAttack 01:4D0B and the spin both begin with clearPlayerDamaged.
    if requested == Attack.FLYING_SWORD or requested == Attack.SPINNING then app.player_hurt:clear() end
    set_state(app, requested)
    return true
end

-- .a_or_b_button 01:4A57: the state is entered first and given back when no slot outlives the launch.
local function settle_launch(app, survived)
    if not take_requested_state(app) then
        set_state(app, survived and Attack.ATTACK or Attack.NORMAL)
    end
end

local function use_effect(app, frame)
    local special = AttackLaunch.special(app)
    if Input.pressed(frame.newly_pressed_buttons, Input.MATTOCK) then
        app.last_player_effect = app.player_effects:use_item(MattockButton.ITEM, app.targets, app.attack_animations.animation_types)
    elseif Input.pressed(frame.newly_pressed_buttons, Input.ITEM) then
        app.last_player_effect = app.player_effects:use_equipped_item(app.targets, app.attack_animations.animation_types)
    else
        app.last_player_effect = app.player_effects:cast_equipped_spell(app.targets)
    end
    if app.last_player_effect.ok then
        settle_launch(app, AttackLaunch.effect(app, app.last_player_effect, frame.actions, special))
    end
end

-- gameStateNormal: with a thrown weapon or a waiting fire still out, its pass is all the buttons get.
local function normal(app, frame)
    app.last_player_effect = nil
    if app.attack_runtime:is_active() then
        app.attack_runtime:tick(BossFight.objects(app, true), 0)
        take_requested_state(app)
        return
    end
    app.simulation.attack_pose, app.simulation.attack_facing = nil, nil
    if not app.simulation:can_combat() then return end
    local pressed = frame.newly_pressed_buttons
    local buttons = Input.pressed(pressed, Input.ITEM) or Input.pressed(pressed, Input.SPELL)
        or Input.pressed(pressed, Input.MATTOCK) and MattockButton.ready(app)
    if app.attack:route_status(buttons and Input.B or 0, app.player_status.flags).action_route then
        use_effect(app, frame)
    elseif not buttons and app.attack:route_input(pressed, false, app.player_status.flags) then
        settle_launch(app, AttackLaunch.weapon(app, frame.actions))
    end
end

-- call_00_2f3e, before the pass: the pose the next record asks for.
local function pose(app)
    local slot = app.attack_runtime.selected_slot
    local control = slot and slot.active and slot:next_control()
    if control then app.simulation.attack_pose = POSES[control - control % 0x10] end
end

local function pad_bits(actions)
    local bits = 0
    for action, bit in pairs(PAD) do if actions[action] then bits = bits + bit end end
    return bits
end

local function pass(app, actions)
    app.attack_runtime.last_error = nil
    app.attack_runtime:tick(BossFight.objects(app, true), pad_bits(actions),
        { position = app.simulation.position, facing = Simulation.FACING_INDEX[app.simulation.facing] })
    assert(app.attack_runtime.last_error == nil, app.attack_runtime.last_error)
    return app.attack_runtime.last_pass.survivors
end

-- gameStateAttack and gameStateFireAutoTarget: a pass with no survivor ends the state, whatever it became.
local function attack(app, frame)
    if app.attack.state == Attack.ATTACK then pose(app) end
    local survivors = pass(app, frame.actions)
    take_requested_state(app)
    if survivors == 0 then
        set_state(app, Attack.NORMAL)
        app.simulation.attack_pose = nil
        ChainLanding.settle(app)
    end
end

-- call_01_4d35: the player is drawn along behind the sword, over whatever lies there.
local function follow_sword(app)
    local sword, simulation = selected(app), app.simulation
    local facing = PlayerHurt.facing_of(sword.selector % 0x10)
    local at, position = app.attack_runtime:position_of(sword.source_x, sword.source_y), copy(simulation.position)
    local behind = PlayerAttack.BEHIND_SWORD / 16
    if facing == "east" then position.x = at.x - behind
    elseif facing == "west" then position.x = at.x + behind
    elseif facing == "north" then position.z = at.z + behind
    else position.z = at.z - behind end
    -- The sword turns round so near the edge that the player starts back from past it; it stays in its room here.
    local room = app.world:room_position(app.sword_origin)
    position.x = math.max(room.x * 10, math.min(room.x * 10 + 10 - 1 / 16, position.x))
    position.z = math.max(room.z * 8, math.min(room.z * 8 + 8 - 1 / 16, position.z))
    position.y = app.world:floor_at(position) or position.y
    simulation.position, simulation.facing, simulation.attack_pose = position, facing or simulation.facing, FLIGHT_POSE
    assert(app.attack_runtime:tick_player(position, Simulation.FACING_INDEX[simulation.facing]))
    app.attack_runtime:strike_with_player(BossFight.objects(app, true))
end

-- gameStateSpecialAttackFlyingSword 01:4D8F.
local function flying_sword(app, frame)
    if pass(app, frame.actions) > 0 then return follow_sword(app) end
    local simulation = app.simulation
    simulation.facing = PlayerHurt.facing_of(CollisionDirection.reverse(CollisionDirection[simulation.facing:upper()]))
    local origin = app.sword_origin
    AttackLaunch.weapon(app, { [ACTIONS[simulation.facing]] = true }, true)
    app.attack_runtime.requested_state = nil
    app.sword_origin = origin
    set_state(app, Attack.SWORD_RETURN)
end

local function reached_origin(simulation, origin)
    local reach, position = 1 / 16, simulation.position
    if simulation.facing == "east" then return position.x + reach >= origin.x end
    if simulation.facing == "west" then return position.x <= origin.x + reach end
    if simulation.facing == "north" then return position.z <= origin.z + reach end
    return position.z + reach >= origin.z
end

-- gameStateSpecialAttackFlyingSwordReturn 01:4C5D. The guest can stop a few pixels past the place the sword left
-- from; the authored world may have no floor there, so the player always ends exactly on it.
local function sword_return(app, frame)
    local survivors = pass(app, frame.actions)
    if survivors > 0 then follow_sword(app) end
    if survivors > 0 and not reached_origin(app.simulation, app.sword_origin) then return end
    app.simulation.position = app.sword_origin
    PlayerAttack.stop(app)
end

-- gameStateSpecialAttack 01:4DCB: until A is let go or the time is up.
local function spinning(app, frame)
    local ended = not app.input:is_held(Input.A)
    if not ended then
        pose(app)
        pass(app, frame.actions)
        local sword = selected(app)
        app.simulation.attack_facing = sword and PlayerHurt.facing_of(sword.selector % 0x10)
        ended = app.attack_runtime.last_pass.expired
    end
    if not ended then return end
    PlayerAttack.stop(app)
    assert(app.audio_session:sound_effect(PlayerAttack.SPIN_END_SFX))
end

local STATES = { [Attack.NORMAL] = normal, [Attack.NORMAL_ALTERNATE] = normal, [Attack.ATTACK] = attack,
    [Attack.FLYING_SWORD] = flying_sword, [Attack.SWORD_RETURN] = sword_return, [Attack.SPINNING] = spinning,
    [Attack.HOMING_FIRE] = attack }

function PlayerAttack.tick(app, frame)
    STATES[app.attack.state](app, frame)
    app.player_combat.main_game_state = app.attack.state
end

-- In a swing the player stands, whatever carries it or was begun.
function PlayerAttack.standing(app)
    local state = app.attack.state
    return state ~= Attack.NORMAL and state ~= Attack.NORMAL_ALTERNATE and state ~= Attack.SPINNING
end

-- What the pad may still move: everything in play, nothing in a swing, and in a spin the player inside its room
-- (checkPlayfieldBoundaryCollision 01:4E2E).
function PlayerAttack.movement(app, actions)
    local state = app.attack.state
    if state == Attack.NORMAL or state == Attack.NORMAL_ALTERNATE then return actions end
    if state ~= Attack.SPINNING then return {} end
    local facing = Simulation.requested_facing(actions)
    if not facing or app.simulation:leaves_room(facing) then return {} end
    return actions
end

return PlayerAttack
