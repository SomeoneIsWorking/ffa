local SaveCodec = require("love.game.save_codec")

local SessionSnapshot = {}

local function failure(message)
    return { ok = false, error = message }
end

function SessionSnapshot.capture(app)
    if not app or not app.simulation or not app.player_status or not app.random_state
        or not app.progression or not app.inventory then
        return failure("LÖVE session is not initialized")
    end
    local position = app.simulation.position
    local snapshot = { version = SaveCodec.VERSION,
        position = { x = math.floor(position.x * 16 + 0.5), y = math.floor(position.y * 16 + 0.5),
            z = math.floor(position.z * 16 + 0.5) },
        facing = app.simulation.facing, player_hp = app.player_hp,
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
        or not app.progression or not app.inventory then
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
    local restored_status = app.player_status:restore(snapshot.status)
    if not restored_status.ok then
        return restored_status
    end
    local restored_progression = app.progression:restore(snapshot.progression)
    if not restored_progression.ok then return restored_progression end
    local restored_inventory = app.inventory:restore(snapshot.inventory)
    if not restored_inventory.ok then return restored_inventory end
    app.simulation.position = position
    app.simulation.facing = snapshot.facing
    app.simulation.walking = false
    app.player_hp = snapshot.player_hp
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
