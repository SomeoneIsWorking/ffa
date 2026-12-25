local Simulation = require("love.game.simulation")
local PlayerForm = require("love.game.player_form")
local PlayerStatus = require("love.game.player_status")
local Progression = require("love.game.progression")
local Inventory = require("love.game.inventory")

local SaveCodec = {}
SaveCodec.VERSION = 4
SaveCodec.MAGIC = "FFA_LOVE_SAVE_V4"
SaveCodec.MAX_BYTES = 64 * 1024

local FACING_NAMES = { Simulation.FACING.east, Simulation.FACING.west,
    Simulation.FACING.north, Simulation.FACING.south }
-- FFA's own payload. jp_02_71fb writes four blocks -- $d7a7 (49), $d6bf (50), $d69b (16) and the
-- eight-byte $d4a7 map/room/player/form/music/metatile resume record -- then a single $c6
-- terminator. What the guest does NOT persist is excluded here for the same reason: wWillCharge
-- ($d858) and wWillChargeSubPoint ($d880) are re-primed by loadSRAMInitGame, wRndState0/1
-- ($c0b0-$c0b1) reseed on load, wEquipmentInventoryPowers ($d6b3) is recomputed by
-- loadSRAMInitGame's .loop_equipment from wEquipmentInventory, and the payload holds one
-- wStatusEffect byte rather than a timer table.
--
-- Proven by tools/check_save_contract_oracle.py against the live guest writer; see
-- love/oracle/save_contract.lua for the address-level map and the excluded-transient ranges.
local REQUIRED_FIELDS = {
    magic = true, version = true, generation = true, map = true, position = true,
    player_vitals = true, player_mana = true, player_stats = true,
    status_flags = true,
    progression = true, script_flags = true, inventory_items = true,
    inventory_amounts = true, inventory_magic = true, inventory_equipment = true,
    equipped = true,
}
-- Fields the guest recomputes or simply does not store. They are still accepted on load so an older
-- or hand-edited save stays readable, but capture never writes them.
local OPTIONAL_FIELDS = {
    facing = true, will = true, status_duration = true, status_tick = true,
    random_state = true, inventory_powers = true, inventory_key_items = true,
}
-- How the player stood there, which saves from before plan 0193 lack: the names, the form, the song and the two
-- metatiles of the resume record.
local RESUME_FIELDS = { hero = true, heroine = true, form = true, music = true, resume_tiles = true }
for key in pairs(RESUME_FIELDS) do OPTIONAL_FIELDS[key] = true end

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

-- One number for each place for gear; a save of FFA's twelve places has the rest empty.
local function split_gear(value, label)
    local _, commas = value:gsub(",", "")
    local short = commas == Inventory.GUEST_EQUIPMENT_CAPACITY - 1
    local result, problem = split_numbers(value, short and Inventory.GUEST_EQUIPMENT_CAPACITY or Inventory.EQUIPMENT_CAPACITY, label)
    for place = #(result or {}) + 1, result and Inventory.EQUIPMENT_CAPACITY or 0 do result[place] = 0 end
    return result, problem
end

local function validate_status(status)
    if type(status) ~= "table" or not is_u8(status.flags) or status.flags > PlayerStatus.EFFECT_MASK then
        return failure("save status flags must be an unsigned byte")
    end
    -- FFA stores one wStatusEffect byte and loadSRAMInitGame's startStatusEffects restarts every
    -- active timer at its full length, so a decoded save legitimately carries flags with no timing.
    if status.duration_remaining == nil and status.tick_remaining == nil then
        return { ok = true }
    end
    if type(status.duration_remaining) ~= "table" or type(status.tick_remaining) ~= "table" then
        return failure("save status timing tables are incomplete")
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
-- equipment_powers is derived, not persisted (see Inventory:validate), so a decoded snapshot
    -- legitimately omits it. Inventory:restore recomputes it from the equipment slots.
    local powers_ok = inventory.equipment_powers == nil
        or valid_array(inventory.equipment_powers, Inventory.EQUIPMENT_CAPACITY)
    if type(inventory) ~= "table" or not valid_array(inventory.item_slots, Inventory.ITEM_CAPACITY)
        or not valid_array(inventory.item_amounts, Inventory.ITEM_CAPACITY)
        or not valid_array(inventory.magic_slots, Inventory.MAGIC_CAPACITY)
        or not valid_array(inventory.equipment_slots, Inventory.EQUIPMENT_CAPACITY)
        or not powers_ok then
        return failure("save inventory slot capacities are invalid")
    end
    for _, value in ipairs(inventory.item_slots) do if not is_u8(value) then return failure("save item slots are invalid") end end
    for _, value in ipairs(inventory.item_amounts) do if not is_u8(value) then return failure("save item amounts are invalid") end end
    for _, value in ipairs(inventory.magic_slots) do if not is_u8(value) then return failure("save magic slots are invalid") end end
    for _, value in ipairs(inventory.equipment_slots) do if not is_u8(value) then return failure("save equipment slots are invalid") end end
    for _, value in ipairs(inventory.equipment_powers or {}) do
        if not is_integer(value) or value < 0 or value > 0xFFFF then return failure("save equipment powers are invalid") end
    end
    for _, key in ipairs({ "equipped_weapon_id", "equipped_magic_id", "equipped_helm_id",
        "equipped_armor_id", "equipped_shield_id", "equipped_item_id" }) do
        if not is_u8(inventory[key]) then return failure("save equipped inventory IDs are invalid") end
    end
    return { ok = true }
end

local function validate_resume(resume)
    if type(resume) ~= "table" then return failure("save resume state must be a table") end
    for _, key in ipairs({ "hero", "heroine" }) do
        local name = resume[key]
        if name ~= nil and (type(name) ~= "string" or #name < 1 or #name > 4 or name:find("[%c\128-\255]")) then
            return failure("save name is not one to four letters")
        end
    end
    if resume.form ~= nil and resume.form ~= PlayerForm.MINECART and not PlayerForm.is_valid(resume.form) then
        return failure("save form is unknown")
    end
    if resume.music ~= nil and not is_u8(resume.music) then return failure("save music is not a byte") end
    if resume.tiles ~= nil and not valid_array(resume.tiles, 2) then
        return failure("save resume tiles must be two metatiles")
    end
    return { ok = true }
end

function SaveCodec.validate(snapshot)
    if type(snapshot) ~= "table" or snapshot.version ~= SaveCodec.VERSION then
        return failure("save snapshot schema version is unsupported")
    end
    if not is_integer(snapshot.map) or snapshot.map < 0 or snapshot.map > 0xFF then
        return failure("save snapshot map is not a guest map byte")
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
    if snapshot.facing ~= nil then
        local facing_valid = false
        for _, facing in ipairs(FACING_NAMES) do
            facing_valid = facing_valid or snapshot.facing == facing
        end
        if not facing_valid then
            return failure("save snapshot facing is invalid")
        end
    end
    local vitals_result = validate_resource(snapshot.player_vitals, "current_hp", "max_hp", "player HP")
    if not vitals_result.ok then return vitals_result end
    local mana_result = validate_resource(snapshot.player_mana, "current_mana", "max_mana", "player mana")
    if not mana_result.ok then return mana_result end
    local stats_result = validate_stats(snapshot.player_stats)
    if not stats_result.ok then return stats_result end
    if snapshot.will ~= nil then
        local will_result = validate_will(snapshot.will)
        if not will_result.ok then return will_result end
    end
    local status_result = validate_status(snapshot.status)
    if not status_result.ok then
        return status_result
    end
    local progression_result = validate_progression(snapshot.progression)
    if not progression_result.ok then return progression_result end
    local inventory_result = validate_inventory(snapshot.inventory)
    if not inventory_result.ok then return inventory_result end
    if snapshot.resume ~= nil then
        local resume_result = validate_resume(snapshot.resume)
        if not resume_result.ok then return resume_result end
    end
    if snapshot.random ~= nil then
        local random = snapshot.random
        if type(random) ~= "table" or not is_u8(random.state0) or not is_u8(random.state1) then
            return failure("save snapshot random state requires two unsigned bytes")
        end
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
    local resume, lines = snapshot.resume or {}, {}
    for _, key in ipairs({ "hero", "heroine", "form", "music" }) do
        if resume[key] ~= nil then lines[#lines + 1] = key .. "=" .. resume[key] .. "\n" end
    end
    if resume.tiles then lines[#lines + 1] = "resume_tiles=" .. array_values(resume.tiles) .. "\n" end
    local body = table.concat({
        SaveCodec.MAGIC,
        "version=" .. SaveCodec.VERSION,
        "generation=" .. generation,
        "map=" .. snapshot.map,
        string.format("position=%d,%d,%d", snapshot.position.x, snapshot.position.y, snapshot.position.z),
        "player_vitals=" .. snapshot.player_vitals.current_hp .. "," .. snapshot.player_vitals.max_hp,
        "player_mana=" .. snapshot.player_mana.current_mana .. "," .. snapshot.player_mana.max_mana,
        "player_stats=" .. table.concat({ snapshot.player_stats.stamina, snapshot.player_stats.power,
            snapshot.player_stats.wisdom, snapshot.player_stats.will }, ","),
        "status_flags=" .. snapshot.status.flags,
        string.format("progression=%d,%d,%d", snapshot.progression.level, snapshot.progression.experience,
            snapshot.progression.money),
        "script_flags=" .. array_values(snapshot.progression.script_flags),
        "inventory_items=" .. array_values(snapshot.inventory.item_slots),
        "inventory_amounts=" .. array_values(snapshot.inventory.item_amounts),
        "inventory_magic=" .. array_values(snapshot.inventory.magic_slots),
        "inventory_equipment=" .. array_values(snapshot.inventory.equipment_slots),
        "equipped=" .. table.concat({ snapshot.inventory.equipped_weapon_id, snapshot.inventory.equipped_magic_id,
            snapshot.inventory.equipped_helm_id, snapshot.inventory.equipped_armor_id,
            snapshot.inventory.equipped_shield_id, snapshot.inventory.equipped_item_id }, ","),
        "",
    }, "\n") .. table.concat(lines)
    -- What only the story asks for (plan 0195); FFA has it among the items.
    local key_items = snapshot.inventory.key_items or {}
    if #key_items > 0 then body = body .. "inventory_key_items=" .. table.concat(key_items, ",") .. "\n" end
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
        if not REQUIRED_FIELDS[key] and not OPTIONAL_FIELDS[key] then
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
    local durations, ticks
    if fields.status_duration ~= nil or fields.status_tick ~= nil then
        local durations_error, ticks_error
        durations, durations_error = split_numbers(fields.status_duration or "",
            #PlayerStatus.STATUS_ORDER, "save status durations")
        if not durations then return failure(durations_error) end
        ticks, ticks_error = split_numbers(fields.status_tick or "", #PlayerStatus.STATUS_ORDER,
            "save status ticks")
        if not ticks then return failure(ticks_error) end
    end
    local random
    if fields.random_state ~= nil then
        local random_error
        random, random_error = split_numbers(fields.random_state, 2, "save random state")
        if not random then return failure(random_error) end
    end
    local vitals, vitals_error = split_numbers(fields.player_vitals or "", 2, "save player vitals")
    if not vitals then return failure(vitals_error) end
    local mana, mana_error = split_numbers(fields.player_mana or "", 2, "save player mana")
    if not mana then return failure(mana_error) end
    local stats, stats_error = split_numbers(fields.player_stats or "", 4, "save player stats")
    if not stats then return failure(stats_error) end
    -- wWillCharge and wWillChargeSubPoint are NOT in FFA's save payload (bank02 jp_02_71fb never
    -- reaches $d858/$d880), and loadSRAMInitGame re-primes the charge to $01 on load, so a save
    -- carries neither. encode stops writing them; decode tolerates their absence exactly as it does
    -- for random_state, and an older save that still has them is read rather than rejected.
    local will
    if fields.will ~= nil then
        local will_error
        will, will_error = split_numbers(fields.will, 2, "save Will state")
        if not will then return failure(will_error) end
    end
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
    local inventory_equipment, equipment_error = split_gear(fields.inventory_equipment or "", "save equipment slots")
    if not inventory_equipment then return failure(equipment_error) end
    -- wEquipmentInventoryPowers ($d6b3) sits below the saved block: loadSRAMInitGame's .loop_equipment
    -- recomputes all twelve from wEquipmentInventory. A save therefore carries none, and the owner
    -- (Inventory) re-derives them on restore; zeros here only keep the decoded shape total.
    local inventory_powers = {}
    if fields.inventory_powers ~= nil then
        local powers_error
        inventory_powers, powers_error = split_gear(fields.inventory_powers, "save equipment powers")
        if not inventory_powers then return failure(powers_error) end
    end
    local key_items = {}
    if fields.inventory_key_items ~= nil then
        local _, commas = fields.inventory_key_items:gsub(",", "")
        local keys_error
        key_items, keys_error = split_numbers(fields.inventory_key_items, commas + 1, "save key items")
        if not key_items then return failure(keys_error) end
    end
    local equipped, equipped_error = split_numbers(fields.equipped or "", 6, "save equipped IDs")
    if not equipped then return failure(equipped_error) end
    local tiles
    if fields.resume_tiles ~= nil then
        local tiles_error
        tiles, tiles_error = split_numbers(fields.resume_tiles, 2, "save resume tiles")
        if not tiles then return failure(tiles_error) end
    end
    local resume = {}
    for key in pairs(RESUME_FIELDS) do resume[key] = fields[key] end
    resume.music, resume.resume_tiles, resume.tiles = tonumber(fields.music), nil, tiles
    if fields.music ~= nil and not resume.music then return failure("save music is not a number") end
    local flags = tonumber(fields.status_flags)
    if not is_u8(flags) then
        return failure("save status flags are invalid")
    end
    local status, status_error
    if durations then
        status, status_error = status_from_values(flags, durations, ticks)
        if not status then return failure(status_error) end
    else
        -- No timing row: re-prime from the flag byte exactly as the guest's startStatusEffects does.
        status = PlayerStatus.new(flags):snapshot()
    end
    -- equipment_powers is derived, not persisted: Inventory:restore recomputes it from the
    -- equipment slots, and a decoded save that never carried one must not claim to.
    local decoded_inventory = { item_slots = inventory_items, item_amounts = inventory_amounts,
        magic_slots = inventory_magic, equipment_slots = inventory_equipment, key_items = key_items,
        equipped_weapon_id = equipped[1],
        equipped_magic_id = equipped[2], equipped_helm_id = equipped[3], equipped_armor_id = equipped[4],
        equipped_shield_id = equipped[5], equipped_item_id = equipped[6] }
    if fields.inventory_powers ~= nil then
        decoded_inventory.equipment_powers = inventory_powers
    end
    local snapshot = { version = SaveCodec.VERSION, map = tonumber(fields.map),
        position = { x = position[1], y = position[2], z = position[3] },
        facing = fields.facing or nil,
        player_vitals = { current_hp = vitals[1], max_hp = vitals[2] },
        player_mana = { current_mana = mana[1], max_mana = mana[2] },
        player_stats = { stamina = stats[1], power = stats[2], wisdom = stats[3], will = stats[4] },
        will = will and { charge = will[1], subpoint = will[2] } or nil, status = status,
        random = random and { state0 = random[1], state1 = random[2] } or nil,
        progression = { level = progression_values[1], experience = progression_values[2],
            money = progression_values[3], script_flags = script_flags },
        inventory = decoded_inventory, resume = next(resume) and resume or nil }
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
