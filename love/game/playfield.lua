-- checkPlayfieldBoundaryCollision's edges, in a room's source pixels: where FFA's objects stop inside its picture.
local Playfield = { MIN_X = 8, MAX_X = 152, MIN_Y = 16, MAX_Y = 128 }

local ROOM_HEIGHT = 8

-- An object may stand on its room's lower edge (MAX_Y) but never on the upper one, so what stands on the line between two rooms
-- belongs to the upper room; the world, which goes by the player, gives that line to the lower one.
local function on_lower_edge(position) return position.z > 0 and position.z % ROOM_HEIGHT == 0 end

local function inside(position) return { x = position.x, y = position.y, z = position.z - 0.5 } end

-- The source pixels of an object other than the player, in its own room.
function Playfield.source_of(world, position)
    if type(position) ~= "table" or not position.z or not on_lower_edge(position) then return world:source_pixel_position(position) end
    local source = world:source_pixel_position(inside(position))
    return source and { x = source.x, y = Playfield.MAX_Y }
end

-- Whether an object with these collision flags stands at the edge that way; flag $40 lets one half outside.
function Playfield.at_edge(source, way, collision_flags)
    local out = math.floor((collision_flags or 0) / 0x40) % 2 * 8
    return way == "west" and source.x <= Playfield.MIN_X - out or way == "east" and source.x >= Playfield.MAX_X + out
        or way == "north" and source.y <= Playfield.MIN_Y - out or way == "south" and source.y >= Playfield.MAX_Y + out
end

function Playfield.room_of(world, position)
    return world:room_position(on_lower_edge(position) and inside(position) or position)
end

return Playfield
