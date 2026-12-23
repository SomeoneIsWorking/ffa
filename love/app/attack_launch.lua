-- Launches the player's attack frames into the attack runtime: the weapon swing on an attack press and
-- an offensive spell's or a no-effect item's own frame after the effect owner spends it.
local ActiveAttack = require("love.game.active_attack")
local BossFight = require("love.app.boss_fight")
local Simulation = require("love.game.simulation")

local AttackLaunch = {}

local function stream_index(app, frame)
    local facing = Simulation.FACING_INDEX[app.simulation.facing]
    local holding_direction = frame.actions.right or frame.actions.left
        or frame.actions.up or frame.actions.down
    return facing, ActiveAttack.normal_stream_index(facing, holding_direction)
end

function AttackLaunch.weapon(app, frame)
    if not app.attack_frame or not app.attack_programs then
        app.attack:finish_dispatch(false)
        return
    end
    app.player_combat.will_charge = app.will_charge.charge
    local facing, index = stream_index(app, frame)
    local program = app.attack_programs[index + 1]
    if not app.attack_runtime:begin(app.attack_frame, program, facing, app.simulation.position,
        BossFight.objects(app, true)) then
        app.attack:finish_dispatch(false)
    end
end

function AttackLaunch.effect(app, effect, frame)
    if not app.item_attack_frames or not effect or not (effect.attack_spell or effect.no_effect) then return false end
    local public_id = effect.spell_id or effect.item_id
    local frame_type = app.item_attack_frames.animation_types[public_id]
    local frame_definition = frame_type and app.item_attack_frames.frames[frame_type]
    if not frame_definition then return false end
    local facing, index = stream_index(app, frame)
    effect.animation_type, effect.follow_up_frames, effect.stream_index = frame_type,
        app.item_attack_frames.frames, index
    return app.attack_runtime:begin(frame_definition, frame_definition.programs[index + 1], facing,
        app.simulation.position, BossFight.objects(app, true), effect)
end

return AttackLaunch
