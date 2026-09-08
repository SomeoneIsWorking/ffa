local SaveCodec = require("love.game.save_codec")
local PlayerCombat = require("love.game.player_combat")

local SessionSnapshot = {}

local function failure(message)
    return { ok = false, error = message }
end

function SessionSnapshot.capture(app)
    if not app or not app.simulation or not app.player_status or not app.random_state
        or not app.progression or not app.inventory or not app.player_vitals or not app.player_mana
        or not app.player_stats or not app.will_charge or not app.player_effects then
        return failure("LÖVE session is not initialized")
    end
    if app.level_up and app.level_up:is_active() then
        return failure("cannot save during a level-up transition")
    end
    local save_stats = app.player_effects.stat_buff:stats_for_save(app.player_stats.values)
    if not save_stats.ok then return save_stats end
    local position = app.simulation.position
    local snapshot = { version = SaveCodec.VERSION,
        position = { x = math.floor(position.x * 16 + 0.5), y = math.floor(position.y * 16 + 0.5),
            z = math.floor(position.z * 16 + 0.5) }, facing = app.simulation.facing,
        player_vitals = app.player_vitals:snapshot(), player_mana = app.player_mana:snapshot(),
        player_stats = save_stats.stats, will = app.will_charge:snapshot(),
        status = app.player_status:snapshot(),
        random = { state0 = app.random_state.state0, state1 = app.random_state.state1 },
        progression = app.progression:snapshot(), inventory = app.inventory:snapshot() }
    local valid = SaveCodec.validate(snapshot)
    if not valid.ok then
        return valid
    end
    return { ok = true, snapshot = snapshot }
end

function SessionSnapshot.restore(app, snapshot)
    local valid = SaveCodec.validate(snapshot)
    if not valid.ok then
        return valid
    end
    if not app or not app.simulation or not app.simulation.navigation
        or not app.progression or not app.inventory or not app.player_vitals or not app.player_mana
        or not app.player_stats or not app.will_charge or not app.player_effects then
        return failure("LÖVE session is not initialized")
    end
    local position = { x = snapshot.position.x / 16, y = snapshot.position.y / 16,
        z = snapshot.position.z / 16 }
    if app.simulation.navigation:floor_at(position) == nil then
        return failure("save location is outside the authored world")
    end
    if app.prop_collision and app.prop_collision:blocks_step(position, position.y) then
        return failure("save location is occupied by authored geometry")
    end
    local valid_progression = app.progression:validate(snapshot.progression)
    if not valid_progression.ok then return valid_progression end
    local valid_inventory = app.inventory:validate(snapshot.inventory)
    if not valid_inventory.ok then return valid_inventory end
    local valid_vitals = app.player_vitals:validate(snapshot.player_vitals)
    if not valid_vitals.ok then return valid_vitals end
    local valid_mana = app.player_mana:validate(snapshot.player_mana)
    if not valid_mana.ok then return valid_mana end
    local restored_status = app.player_status:restore(snapshot.status)
    if not restored_status.ok then
        return restored_status
    end
    local restored_progression = app.progression:restore(snapshot.progression)
    if not restored_progression.ok then return restored_progression end
    local restored_inventory = app.inventory:restore(snapshot.inventory)
    if not restored_inventory.ok then return restored_inventory end
    local restored_vitals = app.player_vitals:restore(snapshot.player_vitals)
    if not restored_vitals.ok then return restored_vitals end
    local restored_mana = app.player_mana:restore_snapshot(snapshot.player_mana)
    if not restored_mana.ok then return restored_mana end
    local restored_stats = app.player_stats:restore(snapshot.player_stats)
    if not restored_stats.ok then return restored_stats end
    local restored_will = app.will_charge:restore(snapshot.will)
    if not restored_will.ok then return restored_will end
    app.player_effects:reset_transient()
    if app.level_up then app.level_up:reset() end
    if app.player_combat then
        local refreshed = PlayerCombat.refresh(app.player_combat, app.player_stats.values)
        if not refreshed.ok then return refreshed end
    end
    app.simulation.position = position
    app.simulation.facing = snapshot.facing
    app.simulation.walking = false
    app.random_state.state0 = snapshot.random.state0
    app.random_state.state1 = snapshot.random.state1
    app.attack_runtime.timeline = nil
    app.attack_runtime.hit_targets = {}
    app.projectile_runtime:clear()
    app.status_infliction:reset()
    app.attack.state = app.attack.NORMAL
    app.attack.dispatch_requested = false
    return { ok = true }
end

return SessionSnapshot
