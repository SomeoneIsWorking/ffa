local Spawn = require("love.assets.npc_spawn")
local Counts = require("love.game.room_spawn_counts")
local Coordinates = require("love.game.room_spawn_coordinates")

local Transaction = {}
Transaction.__index = Transaction
-- The guest ($454b) draws tiles until one is allowed. The bound only turns a room without any allowed tile
-- into an error; a single allowed tile of the 165 is missed by this many draws once in 10^43.
Transaction.MAX_RANDOM_ATTEMPTS = 0x4000

function Transaction.new(decoded, random)
    local result = setmetatable({ rows = {}, random = random, error = nil }, Transaction)
    local valid = Spawn.validate(decoded)
    if not valid.ok then result.error = valid.error end
    if not random or type(random.next_byte) ~= "function" then result.error = "room spawn transaction requires the shared FFA random owner" end
    if not result.error then result.rows = decoded.rows end
    return result
end

function Transaction:execute(activation, player_tile, placement_query, actor_factory)
    if self.error then return { ok = false, error = self.error } end
    if type(activation) ~= "table" or type(activation.room) ~= "table"
        or type(activation.spawn_types) ~= "table" or #activation.spawn_types ~= 3
        or type(activation.spawn_columns) ~= "table" then
        return { ok = false, error = "room spawn activation is incomplete" }
    end
    local row = self.rows[activation.table_index + 1]
    if not row or type(placement_query) ~= "function" or type(actor_factory) ~= "function" then
        return { ok = false, error = "room spawn transaction dependencies are incomplete" }
    end
    local requests = {}
    for _, column_index in ipairs(activation.spawn_columns) do
        local column = row[column_index + 1]
        if not column then return { ok = false, error = "room spawn activation names an invalid column" } end
        local count_roll = column.min_count == column.max_count and nil or self.random:next_byte()
        local count = Counts.resolve(column, count_roll)
        if not count.ok then return count end
        for spawn_index = 0, count.count - 1 do
            local tile = self:_tile_for_spawn(activation.spawn_types[column_index + 1], column,
                spawn_index, player_tile, placement_query)
            if not tile.ok then return tile end
            local coordinates = Coordinates.to_authored(activation.room, tile.source_tile)
            if not coordinates.ok then return coordinates end
            local request = { npc_type = activation.spawn_types[column_index + 1], column = column_index,
                source_tile = tile.source_tile, position_xz = coordinates.position_xz,
                out_of_view = coordinates.out_of_view or nil }
            local created = actor_factory(request)
            if type(created) ~= "table" or not created.ok then
                return { ok = false, error = string.format("room spawn actor factory refused column %d spawn %d",
                    column_index, spawn_index) }
            end
            if not created.skipped then requests[#requests + 1] = request end
        end
    end
    return { ok = true, room = activation.room, requests = requests }
end

function Transaction:_tile_for_spawn(actor_id, column, spawn_index, player_tile, placement_query)
    if spawn_index < #column.locations then return { ok = true, source_tile = column.locations[spawn_index + 1] } end
    if not column.random_location then return { ok = false, error = "room spawn count exceeds fixed source locations" } end
    -- On a narrow path no place may be far enough from the player, and FFA would search for ever: then the farthest will do.
    local farthest, apart
    for _ = 1, Transaction.MAX_RANDOM_ATTEMPTS do
        local x = self.random:next_byte()
        while x % 16 == 15 do x = self.random:next_byte() end
        local y = self.random:next_byte()
        while y % 16 >= 11 do y = self.random:next_byte() end
        local tile = { x = x % 16 + 2, y = y % 16 + 2 }
        local placement = placement_query(actor_id, tile, player_tile)
        if placement.ok and placement.allowed then return { ok = true, source_tile = tile } end
        if placement.ok and placement.reason == "player_proximity" then
            local distance = math.max(math.abs(tile.x - player_tile.x), math.abs(tile.y - player_tile.y))
            if not farthest or distance > apart then farthest, apart = tile, distance end
        end
    end
    if farthest then return { ok = true, source_tile = farthest } end
    return { ok = false, error = string.format("room random placement exceeded %d attempts", Transaction.MAX_RANDOM_ATTEMPTS) }
end

return Transaction
