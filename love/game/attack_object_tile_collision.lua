local AttackTile = require("love.game.attack_tile")
local CollisionMode = require("love.game.object_collision_mode")
local MetatileAttributes = require("love.game.room_metatile_attributes")
local Walkability = require("love.world.walkability")

-- checkProjectileTileCollisions (bank00 $18dd, called at $0938): authored ground under the probe tile.
local Collision = {}
Collision.__index = Collision

-- What flies in modes 2 to 4 passes the tiles with this bit (00:1936-1956): water, chasms, the stump of a tree.
local SHOT_BITS = { [2] = 0x100, [3] = 0x400, [4] = 0x200 }

local function failure(message)
    return { ok = false, error = message }
end

local function finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- `room_tiles` is the live room's { attribute(room, tile_x, tile_y), set_tile(room, command) } seam, or
-- nil with no decoded map; an attack object of class $40 needs it.
function Collision.new(world, obstruction, room_tiles)
    local error_message
    if type(world) ~= "table" or type(world.room_position) ~= "function"
        or type(world.ground_at) ~= "function" then
        error_message = "attack-object tile collision requires the authored world"
    end
    return setmetatable({ world = world, obstruction = obstruction, room_tiles = room_tiles,
        error = error_message }, Collision)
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
    -- $18E1: an attack object ($40 in the high nibble) also reads the tile's attack class.
    local attack_class
    if math.floor(flags / 0x10) == 4 then
        if not self.room_tiles then return failure("an attack object's tile probe has no room tiles") end
        local word, word_error = self.room_tiles.attribute(room, source_tile.x % 0x100, source_tile.y % 0x100)
        if not word then return failure(word_error) end
        attack_class = word % 8
    end
    local verdict = CollisionMode.verdict(flags)
    if verdict ~= CollisionMode.WORLD then
        return { ok = true, allowed = verdict == CollisionMode.FREE, reason = verdict,
            source_tile = source_tile, attack_class = attack_class, room = room }
    end
    local clamped_x = MetatileAttributes.clamp_tile(source_tile.x, MetatileAttributes.TILE_COLUMNS)
    local clamped_y = MetatileAttributes.clamp_tile(source_tile.y, MetatileAttributes.TILE_ROWS)
    local probe = { x = room.x * 10 + math.floor(clamped_x / 2) + 0.5,
        y = anchor.y, z = room.z * 8 + math.floor(clamped_y / 2) + 0.5 }
    local ground = Walkability.ground_at(self.world, self.obstruction, probe)
    local passes = SHOT_BITS[CollisionMode.of(flags)]
    if ground == nil and passes and self.room_tiles then
        local word = self.room_tiles.attribute(room, clamped_x, clamped_y)
        if word and math.floor(word / passes) % 2 == 1 then
            return { ok = true, allowed = true, reason = "over_the_tile",
                source_tile = source_tile, authored_probe = probe, attack_class = attack_class, room = room }
        end
    end
    return { ok = true, allowed = ground ~= nil, reason = "authored_ground",
        source_tile = source_tile, authored_probe = probe, attack_class = attack_class, room = room }
end

-- moveGridlessObject 00:0938-093D: the preflight, then attackTile 01:51E1 when the object passes.
-- `launch` is what love/game/attack_tile.lua asks of the attack.
function Collision:probe(flags, runtime_position, anchor, launch)
    local verdict = self:preflight(flags, runtime_position, anchor)
    if not verdict.ok or not verdict.allowed or not verdict.attack_class or verdict.attack_class == 0 then
        return verdict
    end
    if type(launch) ~= "table" then return failure("an attack object's probe has no launch") end
    local resolved = AttackTile.resolve(verdict.attack_class, launch,
        verdict.source_tile.y % 0x100, verdict.source_tile.x % 0x100)
    if not resolved.ok then return resolved end
    if resolved.write then
        local written = self.room_tiles.set_tile(verdict.room, resolved.write)
        if not written.ok then return written end
        verdict.tile_write = resolved.write
    end
    verdict.pull, verdict.script = resolved.pull, resolved.script
    return verdict
end

return Collision
