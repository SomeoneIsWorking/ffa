-- The player moving into a class-$8x object, in room-local source pixels. friendlyCollisionHandling
-- 03:4574 either pushes the object clear (the player keeps moving) or asks for its script; for the
-- script, playerCollisionHandling .scriptOnTouch 01:5010 snaps the player to the 8 px grid, refuses the
-- move and puts the object 16 px from the player, facing it.
local Collision = require("love.game.room_object_collision")
local Direction = require("love.game.collision_direction")

local Touch = {}

-- The only mover that talks: the human player, unhurt ($C9, createPlayerObject 01:509C).
Touch.PLAYER_COLLISION_FLAGS = 0xC9
Touch.CLASS = 0x80
Touch.REACH = 0x10
-- Direction-byte bit 7: a step is in progress (00:06E8).
Touch.STEPPING = 0x80
-- The pushed object's direction byte gets $30; bit 5 shows it facing away from the player.
Touch.PUSHED_DIRECTION_BITS = 0x30

local function failure(message)
    return { ok = false, error = message }
end

local function source_position(position)
    return type(position) == "table" and type(position.x) == "number"
        and type(position.y) == "number" and position.x == math.floor(position.x)
        and position.y == math.floor(position.y) and position.x >= 0 and position.x <= 0xFF
        and position.y >= 0 and position.y <= 0xFF
end

local function has(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end

-- checkNpcsForCollisions 02:4244: strictly less than 16 px apart on both axes.
function Touch.overlaps(a, b)
    return math.abs(a.x - b.x) < Touch.REACH and math.abs(a.y - b.y) < Touch.REACH
end

-- 03:4574: `direction_byte` is the player's (bit 7 stepping, low nibble the stepping direction);
-- `object_facing` answers checkObjectsCollisionDirection when the two positions are equal.
-- Returns `push` with the object's move, or `script` with the player's side of the object.
function Touch.decide(player, object, direction_byte, object_facing)
    if not source_position(player) or not source_position(object) then
        return failure("script-on-touch positions must contain unsigned X/Y bytes")
    end
    local side = Direction.between({ x = object.x, z = object.y }, { x = player.x, z = player.y }, object_facing)
    local stepping = has(direction_byte, Touch.STEPPING)
    local function push(dx, dy)
        return { ok = true, action = "push", delta = { x = dx, y = dy },
            object_direction = side + Touch.PUSHED_DIRECTION_BITS }
    end
    -- The Y stage keeps four bits of the offset and the X stage three; `| $F8` makes the low three negative.
    local y_bits = (player.y - object.y) % 0x10
    if y_bits ~= 0 then
        local toward_north = stepping and has(direction_byte, Direction.NORTH)
        local toward_south = stepping and has(direction_byte, Direction.SOUTH)
        local north, south = has(side, Direction.NORTH), has(side, Direction.SOUTH)
        if north and not toward_south then return push(0, y_bits) end
        if south and not toward_north then return push(0, y_bits % 8 - 8) end
    end
    local x_bits = (player.x - object.x) % 8
    if x_bits ~= 0 then
        local toward_east = stepping and has(direction_byte, Direction.EAST)
        local toward_west = stepping and has(direction_byte, Direction.WEST)
        local east, west = has(side, Direction.EAST), has(side, Direction.WEST)
        if east and not toward_west then return push(x_bits - 8, 0) end
        if west and not toward_east then return push(x_bits, 0) end
    end
    return { ok = true, action = "script", direction = side }
end

-- 01:5010 from the positions before the refused move. `player_facing` answers the direction check when
-- the snapped player and the object coincide.
function Touch.face_off(player, object, player_facing)
    if not source_position(player) or not source_position(object) then
        return failure("script-on-touch positions must contain unsigned X/Y bytes")
    end
    local snapped = Collision.snap_position_to_nearest_tile_8px(player)
    if not snapped.ok then return snapped end
    local object_snapped = Collision.snap_position_to_nearest_tile_8px(object)
    if not object_snapped.ok then return object_snapped end
    local at, near = snapped.position, object_snapped.position
    local side = Direction.between({ x = at.x, z = at.y }, { x = object.x, z = object.y }, player_facing)
    local placed, facing
    if has(side, Direction.EAST) then
        placed, facing = { x = (at.x + Touch.REACH) % 0x100, y = near.y }, Direction.WEST
    elseif has(side, Direction.WEST) then
        placed, facing = { x = (at.x - Touch.REACH) % 0x100, y = near.y }, Direction.EAST
    elseif has(side, Direction.NORTH) then
        placed, facing = { x = near.x, y = (at.y - Touch.REACH) % 0x100 }, Direction.SOUTH
    else
        placed, facing = { x = near.x, y = (at.y + Touch.REACH) % 0x100 }, Direction.NORTH
    end
    return { ok = true, player_source = at, object_source = placed, object_facing = facing }
end

return Touch
