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

-- The room's floor nearest `source`. Rooms are built by hand (docs/plans/0188), so a wall or a step can stand
-- where the guest's flat picture has ground, and scenes put the player on rock nobody walks (map $01 room (7,3)).
local function nearest_floor(world, room, source)
    local best, best_distance = nil, math.huge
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

-- Scenes also play in rooms nobody can stand in, a lake before a temple: the view is then on the middle of its water.
local function over_water(world, room)
    local position = { x = room.x * 10 + 5, z = room.z * 8 + 4 }
    local stage = world:stage_at(position)
    local water = stage and stage:water_at(5 + room.x * 10, 3 + room.z * 8)
    if not water then return nil end
    position.y = water.level
    return position
end

-- The authored position of room-local source pixels and whether they are out of view, or nil when the
-- room has neither floor nor water.
function PlayerPlacement.locate(world, room, source)
    if not PlayerPlacement.is_out_of_view(source) then
        -- An object's feet on the last row or column are the map edge itself, which the authored world gives to
        -- the next room, so it stands on the nearest half tile inside this one.
        local inside = { x = math.min(source.x, PlayerPlacement.ROOM_PIXELS_X - 8),
            y = math.min(source.y, PlayerPlacement.ROOM_PIXELS_Y - 8) }
        return world:position_from_source(room, inside)
            or nearest_floor(world, room, inside) or over_water(world, room), false
    end
    return nearest_floor(world, room, { x = 80, y = 64 }) or over_water(world, room), true
end

return PlayerPlacement
