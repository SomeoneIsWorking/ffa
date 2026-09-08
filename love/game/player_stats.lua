local PlayerStats = {}
PlayerStats.__index = PlayerStats
PlayerStats.NAMES = { "stamina", "power", "wisdom", "will" }
PlayerStats.MAX_VALUE = 0x63

local function failure(message)
    return { ok = false, error = message }
end

local function valid_stat(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0
        and value <= PlayerStats.MAX_VALUE
end

function PlayerStats.new(values)
    values = values or { stamina = 2, power = 2, wisdom = 2, will = 2 }
    local stats = setmetatable({ values = {} }, PlayerStats)
    local valid = stats:validate(values)
    if not valid.ok then return nil, valid.error end
    for _, name in ipairs(PlayerStats.NAMES) do stats.values[name] = values[name] end
    return stats
end

function PlayerStats:validate(values)
    if type(values) ~= "table" then return failure("player stats must be a table") end
    for _, name in ipairs(PlayerStats.NAMES) do
        if not valid_stat(values[name]) then return failure("player stat " .. name .. " is invalid") end
    end
    return { ok = true }
end

function PlayerStats:snapshot()
    local result = {}
    for _, name in ipairs(PlayerStats.NAMES) do result[name] = self.values[name] end
    return result
end

function PlayerStats:restore(values)
    local valid = self:validate(values)
    if not valid.ok then return valid end
    for _, name in ipairs(PlayerStats.NAMES) do self.values[name] = values[name] end
    return { ok = true, stats = self:snapshot() }
end

return PlayerStats
