-- wNumberOfLivingEnemies ($C5AF) and checkAllEnemiesDefeated 03:4BE0 over wNpcRuntimeData's records.
-- The guest also counts one for a live boss (wBossFirstObjectID != $FF); the port has no boss owner,
-- so that term is absent rather than assumed zero by a stand-in.
local Slots = require("love.game.room_object_slots")

local Census = {}
Census.__index = Census
Census.ENEMY_CLASSES = { [0x10] = true, [0x90] = true, [0xB0] = true }

local function failure(message)
    return { ok = false, error = message }
end

function Census.new()
    return setmetatable({ living = 0 }, Census)
end

function Census.count(records)
    if type(records) ~= "table" or #records > Slots.RUNTIME_LIMIT then
        return nil, "enemy census requires at most eight NPC runtime records"
    end
    local count = 0
    for _, record in ipairs(records) do
        local flags = type(record) == "table" and record.collision_flags
        if type(flags) ~= "number" or flags ~= math.floor(flags) or flags < 0 or flags > 0xFF then
            return nil, "enemy census record has no collision flags byte"
        end
        if Census.ENEMY_CLASSES[flags - flags % 16] then count = count + 1 end
    end
    return count
end

-- An unchanged count answers "not defeated"; a new count is stored and answers "defeated" only at
-- zero. The checkForFollower branch at 03:4C26 is unreachable (cp $01 leaves NZ for a zero count).
function Census:check(records)
    local count, count_error = Census.count(records)
    if not count then return failure(count_error) end
    if count == self.living then return { ok = true, all_defeated = false, count = count } end
    self.living = count
    return { ok = true, all_defeated = count == 0, count = count }
end

-- initEnemiesCounterAndMoveFolower 03:4C38 stores the entry count and discards the answer.
function Census:prime(records)
    local checked = self:check(records)
    if not checked.ok then return checked end
    return { ok = true, count = checked.count }
end

return Census
