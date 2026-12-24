local SaveCodec = require("love.game.save_codec")
local PlayerCombat = require("love.game.player_combat")
local PlayerForm = require("love.game.player_form")
local Door = require("love.game.room_door")
local Walkability = require("love.world.walkability")

local SessionSnapshot = {}

local function failure(message)
    return { ok = false, error = message }
end

local function in_doorway(world, position)
    local source = world.source_pixel_position and world:source_pixel_position(position)
    return source and Door.doorway(source) ~= nil
end

-- `resume` is how the player stands there (love/app/save_resume.lua).
function SessionSnapshot.capture(app, resume)
    if not app or not app.simulation or not app.player_status or not app.random_state
        or not app.progression or not app.inventory or not app.player_vitals or not app.player_mana
        or not app.player_stats or not app.will_charge or not app.player_effects then
        return failure("LÖVE session is not initialized")
    end
    if app.level_up and app.level_up:is_active() then
        return failure("cannot save during a level-up transition")
    end
    -- A save holds an authored position; offstage the player has none.
    if app.room_session and app.room_session:offstage() then
        return failure("cannot save offstage")
    end
    local save_stats = app.player_effects.stat_buff:stats_for_save(app.player_stats.values)
    if not save_stats.ok then return save_stats end
    local position = app.simulation.position
    local snapshot = { version = SaveCodec.VERSION, map = app.world_map,
        position = { x = math.floor(position.x * 16 + 0.5), y = math.floor(position.y * 16 + 0.5),
            z = math.floor(position.z * 16 + 0.5) }, facing = app.simulation.facing,
        player_vitals = app.player_vitals:snapshot(), player_mana = app.player_mana:snapshot(),
        player_stats = save_stats.stats,
        status = app.player_status:snapshot(),
        progression = app.progression:snapshot(), inventory = app.inventory:snapshot(), resume = resume }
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
    -- The saved map must be authored; App installs it once the restore succeeds.
    local entry = app.world_maps and app.world_maps:entry(snapshot.map)
    if not entry then
        return failure(string.format("save map $%02x has no authored world", snapshot.map))
    end
    -- The boat's place is water, which only the live tiles of the room can judge.
    local afloat = snapshot.resume and snapshot.resume.form == PlayerForm.CHOCOBOAT and entry.water
    -- A door the hero stood in may be drawn shut since; the load opens it again (issue 0238).
    if Walkability.ground_at(afloat or entry.world, not afloat and entry.prop_collision or nil, position) == nil
        and not in_doorway(entry.world, position) then
        return failure("save location is not walkable ground in the authored world")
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
    app.player_effects:reset_transient()
    if app.level_up then app.level_up:reset() end
    if app.player_combat then
        local refreshed = PlayerCombat.refresh_from_inventory(app.player_combat, app.inventory, app.player_stats.values)
        if not refreshed.ok then return refreshed end
    end
    app.simulation.position = position
    app.simulation.walking = false
    -- wWillCharge ($d858) and wWillChargeSubPoint ($d880) are outside jp_02_71fb's payload and
    -- wRndState0/1 ($c0b0-$c0b1) reseed on load, so a load re-primes the Will bar from live state
    -- instead of restoring a persisted charge or RNG seed. Proven by check_save_contract_oracle.py.
    app.attack_runtime:destroy_all()
    app.projectile_runtime:clear()
    app.status_infliction:reset()
    app.attack.state = app.attack.NORMAL
    app.attack.dispatch_requested = false
    return { ok = true }
end

return SessionSnapshot
