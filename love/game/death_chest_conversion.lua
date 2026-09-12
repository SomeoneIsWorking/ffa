local Conversion = {}
Conversion.FIRST_CHEST_ACTOR_ID = 0x0C
Conversion.EMPTY_CHEST_ACTOR_ID = 0x0F
Conversion.SPAWN_TYPE_COUNT = 3

local function failure(message)
    return { ok = false, error = message }
end

local function unsigned(value, maximum)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= maximum
end

function Conversion.resolve(drop_roll_hit, actor_id, spawn_types, chest_script_index, position)
    if type(drop_roll_hit) ~= "boolean" or not unsigned(actor_id, 0xFF)
        or not unsigned(chest_script_index, 0xFFFF) then
        return failure("death-chest selection requires a drop decision, actor byte, and script word")
    end
    if type(spawn_types) ~= "table" or #spawn_types ~= Conversion.SPAWN_TYPE_COUNT then
        return failure("death-chest selection requires exactly three current spawn types")
    end
    for _, spawn_type in ipairs(spawn_types) do
        if not unsigned(spawn_type, 0xFF) then return failure("death-chest spawn types must be source bytes") end
    end
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.y) ~= "number"
        or type(position.z) ~= "number" or position.x ~= position.x or position.y ~= position.y
        or position.z ~= position.z or math.abs(position.x) == math.huge
        or math.abs(position.y) == math.huge or math.abs(position.z) == math.huge then
        return failure("death-chest placement requires a finite authored position")
    end
    if not drop_roll_hit then return { ok = true, converted = false, reason = "drop_roll_missed" } end
    if chest_script_index == 0 then return { ok = true, converted = false, reason = "no_chest_script" } end
    local slot = 0
    for index, spawn_type in ipairs(spawn_types) do
        if spawn_type == actor_id then slot = index - 1; break end
    end
    return { ok = true, converted = true, spawn_slot = slot,
        chest_actor_id = Conversion.FIRST_CHEST_ACTOR_ID + slot,
        open_script_slot = slot, open_script_index = chest_script_index,
        position = { x = position.x, y = position.y, z = position.z } }
end

return Conversion
