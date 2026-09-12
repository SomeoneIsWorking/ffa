local Conversion = require("love.game.death_chest_conversion")
local SpawnState = require("love.game.npc_spawn_state")

local DeathChest = {}

local function failure(message)
    return { ok = false, error = message }
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

function DeathChest.create(object_id, runtime_slot, actor_id, position, asset, random, script_index)
    local dynamic = actor_id ~= Conversion.EMPTY_CHEST_ACTOR_ID
    if type(object_id) ~= "number" or object_id ~= math.floor(object_id)
        or object_id < 7 or object_id >= 20 or type(runtime_slot) ~= "number"
        or runtime_slot ~= math.floor(runtime_slot) or runtime_slot < 0 or runtime_slot >= 8 then
        return failure("death chest requires a source object and NPC runtime slot")
    end
    if type(actor_id) ~= "number" or actor_id ~= math.floor(actor_id)
        or actor_id < Conversion.FIRST_CHEST_ACTOR_ID
        or actor_id > Conversion.EMPTY_CHEST_ACTOR_ID then
        return failure("death chest actor is outside the source chest family")
    end
    if type(position) ~= "table" or not finite(position.x)
        or not finite(position.y) or not finite(position.z) then
        return failure("death chest requires a finite authored position")
    end
    if dynamic and (type(script_index) ~= "number" or script_index ~= math.floor(script_index)
        or script_index < 1 or script_index > 0xFFFF) then
        return failure("dynamic death chest requires an unsigned nonzero open-script index")
    end
    if not dynamic and script_index ~= nil then
        return failure("empty death chest cannot retain a dynamic open script")
    end
    if type(asset) ~= "table" or type(asset.definition) ~= "table"
        or asset.definition.actor_id ~= actor_id or type(asset.stats) ~= "table"
        or type(asset.pose) ~= "table" then
        return failure("death chest requires matching decoded assets")
    end
    local spawn = SpawnState.create(actor_id, asset.definition, asset.stats, random)
    if not spawn.ok then return spawn end
    return { ok = true, chest = {
        kind = "death_chest", active = true, object_id = object_id, runtime_slot = runtime_slot,
        actor_id = actor_id, position = { x = position.x, y = position.y, z = position.z },
        direction = 8, collision_flags = spawn.collision_flags, open_script_index = script_index,
        definition = asset.definition, stats = asset.stats, pose = asset.pose,
        spawn_state = spawn,
    } }
end

return DeathChest
