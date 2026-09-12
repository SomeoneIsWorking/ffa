local Spawn = require("love.assets.npc_spawn")

local RoomSpawns = {}
RoomSpawns.__index = RoomSpawns

function RoomSpawns.new(decoded, random)
    local result = setmetatable({ rows = {}, random = random, error = nil, active_table = -1, active_types = nil }, RoomSpawns)
    local valid = Spawn.validate(decoded)
    if not valid.ok then result.error = valid.error end
    if not random or type(random.next_byte) ~= "function" then result.error = "room NPC spawns require the shared FFA random owner" end
    if not result.error then result.rows = decoded.rows end
    return result
end

function RoomSpawns:activate(table_index)
    if self.error then return { ok = false, error = self.error } end
    if type(table_index) ~= "number" or table_index ~= math.floor(table_index)
        or not self.rows[table_index + 1] then
        return { ok = false, error = "room NPC spawn table index is outside the decoded rows" }
    end
    local selected, rolls = {}, {}
    for column = 1, 3 do
        local roll = self.random:next_byte()
        local choices = self.rows[table_index + 1][column].choices
        selected[column], rolls[column] = choices[roll % 4 + 1], roll
    end
    self.active_table, self.active_types = table_index, selected
    return { ok = true, table_index = table_index, spawn_types = selected, random_bytes = rolls }
end

function RoomSpawns:clear()
    self.active_table, self.active_types = -1, nil
end

return RoomSpawns
