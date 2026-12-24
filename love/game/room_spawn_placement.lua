local Coordinates = require("love.game.room_spawn_coordinates")
local CollisionMode = require("love.game.object_collision_mode")
local Walkability = require("love.world.walkability")

-- Half of FFA's tested half-tile: the object's lower 8 px, on both of its 8 px columns.
local LOWER, SIDE = 1 / 4, 1 / 4

-- A hand-designed stage keeps FFA's picture, so there FFA's own test holds: the lower half of the object
-- stands on ground, not merely its feet on the edge of some (a river's bank, seen from the water).
local function lower_half_grounded(world, obstruction, position)
    if not world.stage_at or not world:stage_at(position) then return true end
    for _, side in ipairs({ -SIDE, SIDE }) do
        if Walkability.ground_at(world, obstruction, { x = position.x + side, z = position.z - LOWER }) == nil then
            return false
        end
    end
    return true
end

-- checkNpcPotentialPlacement (bank03 $4488): authored ground at the tile, then 4 tiles from the player.
local Placement = {}
Placement.__index = Placement

function Placement.new(world, obstruction, definitions, room)
    return setmetatable({ world = world, obstruction = obstruction, definitions = definitions, room = room,
        error = nil }, Placement)
end

function Placement:allow(actor_id, source_tile, player_tile)
    local definition = self.definitions[actor_id]
    if not definition then return { ok = false, error = string.format("room placement type $%02x has no definition", actor_id) } end
    local verdict = CollisionMode.verdict(definition.collision_byte)
    if verdict == CollisionMode.BLOCKED then return { ok = true, allowed = false, reason = verdict } end
    if verdict == CollisionMode.WORLD then
        local coordinates = Coordinates.to_authored(self.room, source_tile)
        if not coordinates.ok then return coordinates end
        local world, obstruction = Walkability.medium(self.world, self.obstruction, definition.collision_byte)
        if Walkability.ground_at(world, obstruction, coordinates.position_xz) == nil
            or not lower_half_grounded(world, obstruction, coordinates.position_xz) then
            return { ok = true, allowed = false, reason = "authored_ground" }
        end
    end
    local far_y = math.abs(source_tile.y - player_tile.y) >= 4
    local far_x = math.abs(source_tile.x - player_tile.x) >= 4
    return { ok = true, allowed = far_y or far_x,
        reason = (far_y or far_x) and "source_collision" or "player_proximity" }
end

return Placement
