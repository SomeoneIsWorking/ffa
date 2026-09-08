local Simulation = require("love.game.simulation")
local PlayerStatus = require("love.game.player_status")
local Progression = require("love.game.progression")
local Inventory = require("love.game.inventory")

local SaveCodec = {}
SaveCodec.VERSION = 3
SaveCodec.MAGIC = "FFA_LOVE_SAVE_V3"
SaveCodec.MAX_BYTES = 64 * 1024

local FACING_NAMES = { Simulation.FACING.east, Simulation.FACING.west,
    Simulation.FACING.north, Simulation.FACING.south }
local REQUIRED_FIELDS = {
    magic = true, version = true, generation = true, position = true, facing = true,
    player_vitals = true, player_mana = true, player_stats = true, will = true,
    status_flags = true, status_duration = true, status_tick = true,
    random_state = true, progression = true, script_flags = true, inventory_items = true,
    inventory_amounts = true, inventory_magic = true, inventory_equipment = true,
    inventory_powers = true, equipped = true,
}

local function failure(message)
    return { ok = false, error = message }
end

local function is_integer(value)
    return type(value) == "number" and value == math.floor(value)
        and value > -math.huge and value < math.huge
end

local function is_u8(value)
    return is_integer(value) and value >= 0 and value <= 0xFF
end

local function split_numbers(value, count, label)
    local result = {}
    for token in value:gmatch("[^,]+") do
        if #result == count then
            return nil, label .. " has too many values"
        end
        local number = tonumber(token)
        if not is_integer(number) then
            return nil, label .. " contains a non-integer value"
        end
        result[#result + 1] = number
    end
    if #result ~= count then
        return nil, label .. " must contain exactly " .. count .. " values"
    end
    return result
end

local function validate_status(status)
    if type(status) ~= "table" or not is_u8(status.flags) or status.flags > PlayerStatus.EFFECT_MASK then
        return failure("save status flags must be an unsigned byte")
    end
    if type(status.duration_remaining) ~= "table" or type(status.tick_remaining) ~= "table" then
        return failure("save status timing tables are missing")
    end
    for _, flag in ipairs(PlayerStatus.STATUS_ORDER) do
        local active = math.floor(status.flags / flag) % 2 == 1
        local duration = status.duration_remaining[flag]
        local tick = status.tick_remaining[flag]
        if active then
            if not is_integer(duration) or duration < 1
                or duration > PlayerStatus.STATUS_DURATION_FRAMES then
                return failure("save status duration is outside its bounded lifetime")
            end
            if flag == PlayerStatus.POISON or flag == PlayerStatus.FUJI_ASK then
                if not is_integer(tick) or tick < 1 or tick > PlayerStatus.STATUS_TICK_INTERVAL_FRAMES then
                    return failure("save status tick is outside its bounded interval")
                end
            elseif tick ~= nil then
                return failure("save status has a tick for a non-periodic status")
            end
        elseif duration ~= nil or tick ~= nil then
            return failure("save status contains timing for an inactive status")
        end
    end
    return { ok = true }
end

local function valid_array(values, size)
    return type(values) == "table" and #values == size
end

local function validate_progression(progression)
    if type(progression) ~= "table" or not is_integer(progression.level)
        or progression.level < Progression.MIN_LEVEL or progression.level > Progression.MAX_LEVEL
        or not is_integer(progression.experience) or progression.experience < 0
        or progression.experience > Progression.MAX_EXPERIENCE
        or not is_integer(progression.money) or progression.money < 0 or progression.money > 0xFFFF
        or not valid_array(progression.script_flags, Progression.SCRIPT_FLAG_BYTES) then
        return failure("save progression values are invalid")
    end
    for _, value in ipairs(progression.script_flags) do
        if not is_u8(value) then return failure("save script flags are invalid") end
    end
    return { ok = true }
end

local function validate_resource(resource, current_key, max_key, label)
    if type(resource) ~= "table" or not is_integer(resource[current_key])
        or not is_integer(resource[max_key]) or resource[current_key] < 0 or resource[max_key] < 0
        or resource[current_key] > 0xFFFF or resource[max_key] > 0xFFFF
        or resource[current_key] > resource[max_key] then
        return failure("save " .. label .. " values are invalid")
    end
    return { ok = true }
end

local function validate_stats(stats)
    if type(stats) ~= "table" then return failure("save player stats are invalid") end
    for _, key in ipairs({ "stamina", "power", "wisdom", "will" }) do
        if not is_integer(stats[key]) or stats[key] < 0 or stats[key] > 0x63 then
            return failure("save player stats are invalid")
        end
    end
    return { ok = true }
end

local function validate_will(will)
    if type(will) ~= "table" or not is_u8(will.charge) or will.charge > 0x40 or not is_u8(will.subpoint) then
        return failure("save Will state is invalid")
    end
    return { ok = true }
end

local function validate_inventory(inventory)
    if type(inventory) ~= "table" or not valid_array(inventory.item_slots, Inventory.ITEM_CAPACITY)
        or not valid_array(inventory.item_amounts, Inventory.ITEM_CAPACITY)
        or not valid_array(inventory.magic_slots, Inventory.MAGIC_CAPACITY)
        or not valid_array(inventory.equipment_slots, Inventory.EQUIPMENT_CAPACITY)
        or not valid_array(inventory.equipment_powers, Inventory.EQUIPMENT_CAPACITY) then
        return failure("save inventory slot capacities are invalid")
    end
    for _, value in ipairs(inventory.item_slots) do if not is_u8(value) then return failure("save item slots are invalid") end end
    for _, value in ipairs(inventory.item_amounts) do if not is_u8(value) then return failure("save item amounts are invalid") end end
    for _, value in ipairs(inventory.magic_slots) do if not is_u8(value) then return failure("save magic slots are invalid") end end
    for _, value in ipairs(inventory.equipment_slots) do if not is_u8(value) then return failure("save equipment slots are invalid") end end
    for _, value in ipairs(inventory.equipment_powers) do
        if not is_integer(value) or value < 0 or value > 0xFFFF then return failure("save equipment powers are invalid") end
    end
    for _, key in ipairs({ "equipped_weapon_id", "equipped_magic_id", "equipped_helm_id",
        "equipped_armor_id", "equipped_shield_id", "equipped_item_id" }) do
        if not is_u8(inventory[key]) then return failure("save equipped inventory IDs are invalid") end
    end
    return { ok = true }
end

function SaveCodec.validate(snapshot)
    if type(snapshot) ~= "table" or snapshot.version ~= SaveCodec.VERSION then
        return failure("save snapshot schema version is unsupported")
    end
    local position = snapshot.position
    if type(position) ~= "table" then
        return failure("save snapshot position is missing")
    end
    for _, axis in ipairs({ "x", "y", "z" }) do
        if not is_integer(position[axis]) or position[axis] < -65536 or position[axis] > 65536 then
            return failure("save snapshot position is outside its bounded fixed-point range")
        end
    end
    local facing_valid = false
    for _, facing in ipairs(FACING_NAMES) do
        facing_valid = facing_valid or snapshot.facing == facing
    end
    if not facing_valid then
        return failure("save snapshot facing is invalid")
    end
    local vitals_result = validate_resource(snapshot.player_vitals, "current_hp", "max_hp", "player HP")
    if not vitals_result.ok then return vitals_result end
    local mana_result = validate_resource(snapshot.player_mana, "current_mana", "max_mana", "player mana")
    if not mana_result.ok then return mana_result end
    local stats_result = validate_stats(snapshot.player_stats)
    if not stats_result.ok then return stats_result end
    local will_result = validate_will(snapshot.will)
    if not will_result.ok then return will_result end
    local status_result = validate_status(snapshot.status)
    if not status_result.ok then
        return status_result
    end
    local progression_result = validate_progression(snapshot.progression)
    if not progression_result.ok then return progression_result end
    local inventory_result = validate_inventory(snapshot.inventory)
    if not inventory_result.ok then return inventory_result end
    local random = snapshot.random
    if type(random) ~= "table" or not is_u8(random.state0) or not is_u8(random.state1) then
        return failure("save snapshot random state requires two unsigned bytes")
    end
    return { ok = true }
end

local function status_values(status, field)
    local values = {}
    for _, flag in ipairs(PlayerStatus.STATUS_ORDER) do
        values[#values + 1] = tostring(status[field][flag] or 0)
    end
    return table.concat(values, ",")
end

local function status_from_values(flags, durations, ticks)
    local duration_remaining = {}
    local tick_remaining = {}
    for index, flag in ipairs(PlayerStatus.STATUS_ORDER) do
        local active = math.floor(flags / flag) % 2 == 1
        local duration = durations[index]
        local tick = ticks[index]
        if active then
            duration_remaining[flag] = duration
            if flag == PlayerStatus.POISON or flag == PlayerStatus.FUJI_ASK then
                tick_remaining[flag] = tick
            end
        elseif duration ~= 0 or tick ~= 0 then
            return nil, "save status contains timing for an inactive status"
        end
    end
    return { flags = flags, duration_remaining = duration_remaining, tick_remaining = tick_remaining }
end

local function array_values(values)
    local result = {}
    for _, value in ipairs(values) do result[#result + 1] = tostring(value) end
    return table.concat(result, ",")
end

function SaveCodec.encode(snapshot, generation)
    local valid = SaveCodec.validate(snapshot)
    if not valid.ok then
        return valid
    end
    if not is_integer(generation) or generation < 1 or generation > 0x7FFFFFFF then
        return failure("save generation is outside its bounded range")
    end
    local body = table.concat({
        SaveCodec.MAGIC,
        "version=" .. SaveCodec.VERSION,
        "generation=" .. generation,
        string.format("position=%d,%d,%d", snapshot.position.x, snapshot.position.y, snapshot.position.z),
        "facing=" .. snapshot.facing,
        "player_vitals=" .. snapshot.player_vitals.current_hp .. "," .. snapshot.player_vitals.max_hp,
        "player_mana=" .. snapshot.player_mana.current_mana .. "," .. snapshot.player_mana.max_mana,
        "player_stats=" .. table.concat({ snapshot.player_stats.stamina, snapshot.player_stats.power,
            snapshot.player_stats.wisdom, snapshot.player_stats.will }, ","),
        "will=" .. snapshot.will.charge .. "," .. snapshot.will.subpoint,
        "status_flags=" .. snapshot.status.flags,
        "status_duration=" .. status_values(snapshot.status, "duration_remaining"),
        "status_tick=" .. status_values(snapshot.status, "tick_remaining"),
        string.format("random_state=%d,%d", snapshot.random.state0, snapshot.random.state1),
        string.format("progression=%d,%d,%d", snapshot.progression.level, snapshot.progression.experience,
            snapshot.progression.money),
        "script_flags=" .. array_values(snapshot.progression.script_flags),
        "inventory_items=" .. array_values(snapshot.inventory.item_slots),
        "inventory_amounts=" .. array_values(snapshot.inventory.item_amounts),
        "inventory_magic=" .. array_values(snapshot.inventory.magic_slots),
        "inventory_equipment=" .. array_values(snapshot.inventory.equipment_slots),
        "inventory_powers=" .. array_values(snapshot.inventory.equipment_powers),
        "equipped=" .. table.concat({ snapshot.inventory.equipped_weapon_id, snapshot.inventory.equipped_magic_id,
            snapshot.inventory.equipped_helm_id, snapshot.inventory.equipped_armor_id,
            snapshot.inventory.equipped_shield_id, snapshot.inventory.equipped_item_id }, ","),
        "",
    }, "\n")
    local encoded = body .. "checksum=" .. string.format("%08x", SaveCodec.hash(body)) .. "\n"
    if #encoded > SaveCodec.MAX_BYTES then
        return failure("save exceeds the bounded private size")
    end
    return { ok = true, bytes = encoded }
end

function SaveCodec.decode(encoded)
    if type(encoded) ~= "string" or #encoded == 0 then
        return failure("save is empty")
    end
    if #encoded > SaveCodec.MAX_BYTES then
        return failure("save exceeds the bounded private size")
    end
    local body, checksum = encoded:match("^(.*\n)checksum=([0-9a-f]+)\n$")
    if not body or #checksum ~= 8 or tonumber(checksum, 16) ~= SaveCodec.hash(body) then
        return failure("save checksum mismatch")
    end
    local fields = {}
    for line in body:gmatch("([^\n]+)\n") do
        local key, value = line:match("^([^=]+)=(.*)$")
        if line == SaveCodec.MAGIC then
            key, value = "magic", line
        end
        if not key or fields[key] ~= nil then
            return failure("save contains a malformed or duplicate field")
        end
        fields[key] = value
    end
    for key in pairs(fields) do
        if not REQUIRED_FIELDS[key] then
            return failure("save contains an unsupported field: " .. key)
        end
    end
    for key in pairs(REQUIRED_FIELDS) do
        if fields[key] == nil then
            return failure("save is missing field: " .. key)
        end
    end
    if fields.magic ~= SaveCodec.MAGIC or tonumber(fields.version) ~= SaveCodec.VERSION then
        return failure("save schema is unsupported")
    end
    local generation = tonumber(fields.generation)
    if not is_integer(generation) or generation < 1 or generation > 0x7FFFFFFF then
        return failure("save generation is invalid")
    end
    local position, position_error = split_numbers(fields.position or "", 3, "save position")
    if not position then
        return failure(position_error)
    end
    local durations, duration_error = split_numbers(fields.status_duration or "", #PlayerStatus.STATUS_ORDER,
        "save status durations")
    if not durations then
        return failure(duration_error)
    end
    local ticks, tick_error = split_numbers(fields.status_tick or "", #PlayerStatus.STATUS_ORDER,
        "save status ticks")
    if not ticks then
        return failure(tick_error)
    end
    local random, random_error = split_numbers(fields.random_state or "", 2, "save random state")
    if not random then
        return failure(random_error)
    end
    local vitals, vitals_error = split_numbers(fields.player_vitals or "", 2, "save player vitals")
    if not vitals then return failure(vitals_error) end
    local mana, mana_error = split_numbers(fields.player_mana or "", 2, "save player mana")
    if not mana then return failure(mana_error) end
    local stats, stats_error = split_numbers(fields.player_stats or "", 4, "save player stats")
    if not stats then return failure(stats_error) end
    local will, will_error = split_numbers(fields.will or "", 2, "save Will state")
    if not will then return failure(will_error) end
    local progression_values, progression_error = split_numbers(fields.progression or "", 3, "save progression")
    if not progression_values then return failure(progression_error) end
    local script_flags, flags_error = split_numbers(fields.script_flags or "", Progression.SCRIPT_FLAG_BYTES,
        "save script flags")
    if not script_flags then return failure(flags_error) end
    local inventory_items, items_error = split_numbers(fields.inventory_items or "", Inventory.ITEM_CAPACITY,
        "save item slots")
    if not inventory_items then return failure(items_error) end
    local inventory_amounts, amounts_error = split_numbers(fields.inventory_amounts or "", Inventory.ITEM_CAPACITY,
        "save item amounts")
    if not inventory_amounts then return failure(amounts_error) end
    local inventory_magic, magic_error = split_numbers(fields.inventory_magic or "", Inventory.MAGIC_CAPACITY,
        "save magic slots")
    if not inventory_magic then return failure(magic_error) end
    local inventory_equipment, equipment_error = split_numbers(fields.inventory_equipment or "", Inventory.EQUIPMENT_CAPACITY,
        "save equipment slots")
    if not inventory_equipment then return failure(equipment_error) end
    local inventory_powers, powers_error = split_numbers(fields.inventory_powers or "", Inventory.EQUIPMENT_CAPACITY,
        "save equipment powers")
    if not inventory_powers then return failure(powers_error) end
    local equipped, equipped_error = split_numbers(fields.equipped or "", 6, "save equipped IDs")
    if not equipped then return failure(equipped_error) end
    local flags = tonumber(fields.status_flags)
    if not is_u8(flags) then
        return failure("save status flags are invalid")
    end
    local status, status_error = status_from_values(flags, durations, ticks)
    if not status then
        return failure(status_error)
    end
    local snapshot = { version = SaveCodec.VERSION,
        position = { x = position[1], y = position[2], z = position[3] },
        facing = fields.facing,
        player_vitals = { current_hp = vitals[1], max_hp = vitals[2] },
        player_mana = { current_mana = mana[1], max_mana = mana[2] },
        player_stats = { stamina = stats[1], power = stats[2], wisdom = stats[3], will = stats[4] },
        will = { charge = will[1], subpoint = will[2] }, status = status,
        random = { state0 = random[1], state1 = random[2] },
        progression = { level = progression_values[1], experience = progression_values[2],
            money = progression_values[3], script_flags = script_flags },
        inventory = { item_slots = inventory_items, item_amounts = inventory_amounts,
            magic_slots = inventory_magic, equipment_slots = inventory_equipment,
            equipment_powers = inventory_powers, equipped_weapon_id = equipped[1],
            equipped_magic_id = equipped[2], equipped_helm_id = equipped[3], equipped_armor_id = equipped[4],
            equipped_shield_id = equipped[5], equipped_item_id = equipped[6] } }
    local valid = SaveCodec.validate(snapshot)
    if not valid.ok then
        return valid
    end
    return { ok = true, generation = generation, snapshot = snapshot }
end

function SaveCodec.hash(value)
    local hash = 2166136261
    for index = 1, #value do
        hash = (hash + value:byte(index) * 16777619) % 4294967296
        hash = (hash * 16777619) % 4294967296
    end
    return hash
end

return SaveCodec
