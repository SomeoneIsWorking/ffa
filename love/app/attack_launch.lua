-- Launches the player's attack frames into the attack runtime: the equipped weapon's on an attack press, and a
-- spell's or an item's own after the effect owner has spent it (useEquippedWeaponOrItem 01:5A83).
local ActiveAttack = require("love.game.active_attack")
local BossFight = require("love.app.boss_fight")
local Simulation = require("love.game.simulation")
local WillCharge = require("love.game.will_charge")

local AttackLaunch = {}

local function holding(actions)
    return actions.right or actions.left or actions.up or actions.down
end

local function begin(app, frame_type, actions, context)
    local definition = app.attack_animations.frames[frame_type]
    assert(definition, string.format("attack frame $%02x does not exist", frame_type))
    local facing = Simulation.FACING_INDEX[app.simulation.facing]
    local index = ActiveAttack.stream_index(facing, holding(actions), context.special)
    context.stream_index = index
    local survived = app.attack_runtime:begin(definition, definition.programs[index + 1], facing, app.simulation.position,
        BossFight.objects(app, true), context)
    assert(app.attack_runtime.last_error == nil, app.attack_runtime.last_error)
    return survived
end

-- isWillBarFull 01:5A86.
function AttackLaunch.special(app)
    return app.will_charge.charge == WillCharge.MAX_CHARGE
end

-- `special` when it is not the Will bar that decides: the sword that comes back (01:4DB9). Answers whether a
-- slot outlived the launch.
function AttackLaunch.weapon(app, actions, special)
    app.attack_runtime.last_error = nil
    if special == nil then special = AttackLaunch.special(app) end
    app.player_combat.will_charge = app.will_charge:consume()
    local frame_type = app.attack_animations.weapon_types[app.player_combat.weapon_id]
    if not frame_type then return false end
    return begin(app, frame_type, actions, { special = special })
end

-- `effect` is what love/game/player_effects.lua answered; `special` was read before it spent the Will bar.
function AttackLaunch.effect(app, effect, actions, special)
    app.attack_runtime.last_error = nil
    local frame_type = app.attack_animations.animation_types[effect.spell_id or effect.item_id]
    if not frame_type or frame_type == 0 then return false end
    effect.animation_type, effect.special = frame_type, special
    return begin(app, frame_type, actions, effect)
end

return AttackLaunch
