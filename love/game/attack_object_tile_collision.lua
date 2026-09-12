local MapCollision = require("love.game.map00_tile_collision")

local Collision = {}
Collision.__index = Collision

local function failure(message)
    return { ok = false, error = message }
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Collision.new(decoded, room_query, floor_query)
    local error_message
    if type(room_query) ~= "function" or type(floor_query) ~= "function" then
        error_message = "attack-object tile collision requires room and floor queries"
    end
    return setmetatable({ decoded = decoded, room_query = room_query, floor_query = floor_query,
        room_collisions = {}, error = error_message }, Collision)
end

function Collision.projectile_probe_tile(runtime_position)
    return { x = math.floor(((runtime_position.x + 8) % 256) / 8) - 1,
        y = math.floor(((runtime_position.y + 8) % 256) / 8) - 2 }
end

function Collision:preflight(flags, runtime_position, anchor)
    if self.error then return failure(self.error) end
    if type(flags) ~= "number" or flags < 0 or flags > 0xFF or flags ~= math.floor(flags) then
        return failure("attack-object collision flags must be an unsigned byte")
    end
    if type(runtime_position) ~= "table" or type(runtime_position.x) ~= "number"
        or type(runtime_position.y) ~= "number" or runtime_position.x < 0
        or runtime_position.x > 0xFF or runtime_position.y < 0 or runtime_position.y > 0xFF
        or runtime_position.x ~= math.floor(runtime_position.x)
        or runtime_position.y ~= math.floor(runtime_position.y) then
        return failure("attack-object runtime position must be unsigned source bytes")
    end
    if type(anchor) ~= "table" or not finite(anchor.x) or not finite(anchor.y)
        or not finite(anchor.z) then
        return failure("attack-object motion anchor must be finite")
    end
    local room = self.room_query(anchor)
    if type(room) ~= "table" or room.x == nil or room.z == nil then
        return failure("attack-object motion anchor has no authored room")
    end
    local source_tile = Collision.projectile_probe_tile(runtime_position)
    local room_key = room.x .. "," .. room.z
    local source = self.room_collisions[room_key]
    if not source then
        source = MapCollision.new(self.decoded, room.x, room.z)
        self.room_collisions[room_key] = source
    end
    local source_result = source:projectile_allows(flags, source_tile)
    if not source_result.ok then return source_result end
    if not source_result.allowed then
        source_result.source_tile = source_tile
        return source_result
    end
    local clamped_x = math.max(0, math.min(0x13, source_tile.x))
    local clamped_y = math.max(0, math.min(0x0F, source_tile.y))
    local probe = { x = room.x * 10 + math.floor(clamped_x / 2) + 0.5,
        y = anchor.y, z = room.z * 8 + math.floor(clamped_y / 2) + 0.5 }
    local floor = self.floor_query(probe, probe)
    return { ok = true, allowed = floor ~= nil, reason = "authored_floor_occupancy",
        source_tile = source_tile, authored_probe = probe }
end

return Collision
