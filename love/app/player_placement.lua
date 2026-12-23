-- Where a script's tile operands put an object in the authored world. FFA's scripts also use tiles past the
-- edge of the screen to take someone out of the picture (sSET_PLAYER_POSITION 20, 16 in script_0538); there
-- is no floor out there, so the object keeps a place in the room and is marked out of view.
local PlayerPlacement = {}

PlayerPlacement.ROOM_PIXELS_X, PlayerPlacement.ROOM_PIXELS_Y = 160, 128
-- The first tile column and row whose 16x16 object no longer touches the room's picture.
PlayerPlacement.HIDDEN_X, PlayerPlacement.HIDDEN_Y = 168, 144

-- showPlayerAtTile 01:44A5, scriptPlayerSetPosition 00:120B, scriptNpcSetPosition 00:123E: x = tile x * 8
-- + 8 and y = tile y * 8 + 16, 8-bit room-local source pixels.
function PlayerPlacement.source_of_tile(tile_x, tile_y)
    return { x = (tile_x * 8 + 8) % 0x100, y = (tile_y * 8 + 16) % 0x100 }
end

function PlayerPlacement.is_out_of_view(source)
    return source.x >= PlayerPlacement.HIDDEN_X or source.y >= PlayerPlacement.HIDDEN_Y
end

-- How far the built room's floor may lie from FFA's own spot: rooms are built by hand
-- (docs/plans/0188), so a wall or a step can stand where the guest's flat picture has ground.
PlayerPlacement.TOLERANCE = 32

-- The room's floor nearest `source`, within `limit` pixels when one is given.
local function nearest_floor(world, room, source, limit)
    local best, best_distance = nil, limit and limit + 1 or math.huge
    for y = 16, PlayerPlacement.ROOM_PIXELS_Y - 8, 8 do
        for x = 8, PlayerPlacement.ROOM_PIXELS_X - 8, 8 do
            local distance = math.abs(x - source.x) + math.abs(y - source.y)
            if distance < best_distance then
                local position = world:position_from_source(room, { x = x, y = y })
                if position then best, best_distance = position, distance end
            end
        end
    end
    return best
end

-- The authored position of room-local source pixels and whether they are out of view, or nil when the
-- place is in view and has no floor near it.
function PlayerPlacement.locate(world, room, source)
    if not PlayerPlacement.is_out_of_view(source) then
        -- An object's feet on the last row or column are the map edge itself, which the authored world gives to
        -- the next room, so it stands on the nearest half tile inside this one.
        local inside = { x = math.min(source.x, PlayerPlacement.ROOM_PIXELS_X - 8),
            y = math.min(source.y, PlayerPlacement.ROOM_PIXELS_Y - 8) }
        return world:position_from_source(room, inside)
            or nearest_floor(world, room, inside, PlayerPlacement.TOLERANCE), false
    end
    return nearest_floor(world, room, { x = 80, y = 64 }), true
end

return PlayerPlacement
