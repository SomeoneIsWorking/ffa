local Coordinates = require("love.game.room_spawn_coordinates")
local CollisionMode = require("love.game.object_collision_mode")
local Walkability = require("love.world.walkability")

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
        if Walkability.ground_at(self.world, self.obstruction, coordinates.position_xz) == nil then
            return { ok = true, allowed = false, reason = "authored_ground" }
        end
    end
    local far_y = math.abs(source_tile.y - player_tile.y) >= 4
    local far_x = math.abs(source_tile.x - player_tile.x) >= 4
    return { ok = true, allowed = far_y or far_x,
        reason = (far_y or far_x) and "source_collision" or "player_proximity" }
end

return Placement
