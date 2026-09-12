local Placement = {}
Placement.__index = Placement

function Placement.new(map_collision, definitions, room)
    return setmetatable({ map_collision = map_collision, definitions = definitions, room = room, error = nil }, Placement)
end

function Placement:allow(actor_id, source_tile, player_tile)
    local definition = self.definitions[actor_id]
    if not definition then return { ok = false, error = string.format("room placement type $%02x has no definition", actor_id) } end
    local terrain = self.map_collision:object_allows(definition.collision_byte, actor_id, source_tile)
    if not terrain.ok or not terrain.allowed then return terrain end
    local far_y = math.abs(source_tile.y - player_tile.y) >= 4
    local far_x = math.abs(source_tile.x - player_tile.x) >= 4
    return { ok = true, allowed = far_y or far_x,
        reason = (far_y or far_x) and "source_collision" or "player_proximity" }
end

return Placement
