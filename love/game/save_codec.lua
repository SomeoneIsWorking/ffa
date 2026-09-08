local Simulation = require("love.game.simulation")
local PlayerStatus = require("love.game.player_status")
local PlayerCombat = require("love.game.player_combat")

local SaveCodec = {}
SaveCodec.VERSION = 1
SaveCodec.MAGIC = "FFA_LOVE_SAVE_V1"
SaveCodec.MAX_BYTES = 64 * 1024
SaveCodec.MAX_PLAYER_HP = PlayerCombat.STARTING_HP

local FACING_NAMES = { Simulation.FACING.east, Simulation.FACING.west,
    Simulation.FACING.north, Simulation.FACING.south }
local REQUIRED_FIELDS = {
    magic = true, version = true, generation = true, position = true, facing = true,
    player_hp = true, status_flags = true, status_duration = true, status_tick = true,
    random_state = true,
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
    if not is_integer(snapshot.player_hp) or snapshot.player_hp < 0
        or snapshot.player_hp > SaveCodec.MAX_PLAYER_HP then
        return failure("save snapshot HP is outside the current FFA player range")
    end
    local status_result = validate_status(snapshot.status)
    if not status_result.ok then
        return status_result
    end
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
        "player_hp=" .. snapshot.player_hp,
        "status_flags=" .. snapshot.status.flags,
        "status_duration=" .. status_values(snapshot.status, "duration_remaining"),
        "status_tick=" .. status_values(snapshot.status, "tick_remaining"),
        string.format("random_state=%d,%d", snapshot.random.state0, snapshot.random.state1),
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
        facing = fields.facing, player_hp = tonumber(fields.player_hp), status = status,
        random = { state0 = random[1], state1 = random[2] } }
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
