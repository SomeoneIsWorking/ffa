local CollisionMode = require("love.game.object_collision_mode")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local Walkability = require("love.world.walkability")

-- checkProjectileTileCollisions (bank00 $18dd, called at $0938): authored ground under the probe tile.
local Collision = {}
Collision.__index = Collision

local function failure(message)
    return { ok = false, error = message }
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Collision.new(world, obstruction)
    local error_message
    if type(world) ~= "table" or type(world.room_position) ~= "function"
        or type(world.ground_at) ~= "function" then
        error_message = "attack-object tile collision requires the authored world"
    end
    return setmetatable({ world = world, obstruction = obstruction, error = error_message }, Collision)
end

-- $0925-$0934: the runtime position plus 8 on both axes, through pixelToTilePosition.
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
    local room = self.world:room_position(anchor)
    if type(room) ~= "table" or room.x == nil or room.z == nil then
        return failure("attack-object motion anchor has no authored room")
    end
    local source_tile = Collision.projectile_probe_tile(runtime_position)
    local verdict = CollisionMode.verdict(flags)
    if verdict ~= CollisionMode.WORLD then
        return { ok = true, allowed = verdict == CollisionMode.FREE, reason = verdict,
            source_tile = source_tile }
    end
    local clamped_x = MetatileAttributes.clamp_tile(source_tile.x, MetatileAttributes.TILE_COLUMNS)
    local clamped_y = MetatileAttributes.clamp_tile(source_tile.y, MetatileAttributes.TILE_ROWS)
    local probe = { x = room.x * 10 + math.floor(clamped_x / 2) + 0.5,
        y = anchor.y, z = room.z * 8 + math.floor(clamped_y / 2) + 0.5 }
    local ground = Walkability.ground_at(self.world, self.obstruction, probe)
    return { ok = true, allowed = ground ~= nil, reason = "authored_ground",
        source_tile = source_tile, authored_probe = probe }
end

return Collision
