-- A templated room's doors on the player's move request (issue 0171): processPhysicsForObject's tile
-- probe 00:0709-07DF, checkObjectTileCollisions 00:18C0, checkTileCollision's land door branch
-- 00:1983-1A0A with getDoorStatus 00:23B9 and checkMovingInPossibleDoorLocation 00:2385, and the
-- `.blocked` hand-off 00:07E0 to runScriptAndStopKnockback 01:51BB. Only the door script is ported:
-- whether the move lands stays the authored world's answer (love/world/walkability.lua).
local Door = {}

Door.EAST, Door.WEST, Door.NORTH, Door.SOUTH = 0x01, 0x02, 0x04, 0x08
-- checkTileCollision's collision-flag mode 1 is land; no other mode reads a door.
Door.LAND_MODE = 1
-- Attribute word bits: land class $30 ($00 door-dependent) and the door-passage bit $08.
local LAND_BITS, PASSAGE_BIT = 0x30, 0x08
local HALF_HIGH = 0x20
local SECOND_METATILE = 0x80
-- FFA's maps are 16 rooms by 16.
local LAST_ROOM = 15

-- doorMetatileLocation 00:221D read from +4: (x, y) of each slot's two metatiles; the last four slots
-- are the cells just outside the room. A slot's direction mask runs S N W E twice.
Door.LOCATIONS = {
    { 5, 7, 4, 7 }, { 5, 0, 4, 0 }, { 0, 4, 0, 3 }, { 9, 4, 9, 3 },
    { 5, 8, 4, 8 }, { 5, 0xFF, 4, 0xFF }, { 0xFF, 4, 0xFF, 3 }, { 0x0A, 4, 0x0A, 3 },
}
local SLOT_MASKS = { Door.SOUTH, Door.NORTH, Door.WEST, Door.EAST }

local function byte(value)
    return value % 0x100
end

local function sra(value)
    local shifted = math.floor(value / 2)
    return value >= 0x80 and shifted + 0x80 or shifted
end

local function bit(value, mask)
    return math.floor(value / mask) % 2 == 1
end

-- loadRoomMetaTilesTemplated 00:256F-25BC: wDoorStates starts empty; a door with bit 7 set, and the
-- door the player entered through (`entered`, a direction bit; 0 for a script load), count as open.
function Door.initial_states(bytes, entered)
    local states = 0
    for index, value in ipairs(bytes) do
        local mask = 2 ^ (index - 1)
        if value >= 0x80 or bit(entered or 0, mask) then states = states + mask end
    end
    return states
end

-- The door a walk from room `from` into room `to` comes in through: objectReverseDirection of the
-- move, the bit loadRoomMetaTilesTemplated shifts against each door.
function Door.entered_through(from, to)
    -- Over the edge of the round overworld (love/world/round_world.lua) the next room has the number farthest off.
    if math.abs(to.x - from.x) == LAST_ROOM or math.abs(to.z - from.z) == LAST_ROOM then from, to = to, from end
    if to.x > from.x then return Door.WEST end
    if to.x < from.x then return Door.EAST end
    if to.z > from.z then return Door.NORTH end
    if to.z < from.z then return Door.SOUTH end
    return 0
end

-- checkMovingInPossibleDoorLocation 00:2385: the slot holding metatile (x, y), or nil. `c` is the
-- slot's direction mask with bit 7 for its second metatile; `direction` indexes the door bytes.
function Door.location(x, y)
    for slot, cells in ipairs(Door.LOCATIONS) do
        local mask = SLOT_MASKS[(slot - 1) % 4 + 1]
        if cells[1] == x and cells[2] == y then
            return { c = mask, direction = (8 - slot) % 4 }
        end
        if cells[3] == x and cells[4] == y then
            return { c = mask + SECOND_METATILE, direction = (8 - slot) % 4 }
        end
    end
    return nil
end

local function both(a, b)
    local value = 0
    for power = 0, 15 do
        local mask = 2 ^ power
        if bit(a, mask) and bit(b, mask) then value = value + mask end
    end
    return value
end

-- getDoorStatus 00:23B9 on a templated room: nil when (x, y) is no door metatile, else B (0 when
-- wDoorStates holds C's bits, the room's door byte otherwise) and C.
function Door.status(room, x, y)
    local location = Door.location(x, y)
    if not location then return nil end
    local open = both(room.states, location.c) ~= 0
    return { b = open and 0 or room.bytes[location.direction + 1], c = location.c }
end

-- call_00_1a0b: whether a half tile blocks at 8px tile (d, e) (the Z flag); it carries no door byte.
local function half_blocks(word, d, e)
    local land = both(word, LAND_BITS)
    if land == LAND_BITS then return false end
    if land == HALF_HIGH then return not bit(both(byte(d + 1), e), 1) end
    return not bit(both(d, e), 1)
end

-- $19bc: passable when the metatile beside the door in C's horizontal direction has bit $08.
local function beside(room, d, e, c, b)
    if (math.floor(c / SECOND_METATILE) + d) % 2 ~= 0 then return { blocked = true, b = 0 } end
    c = c % SECOND_METATILE
    local word = room.attribute(d, byte(bit(c, Door.EAST) and e + 1 or e - 1))
    return { blocked = not bit(word, PASSAGE_BIT), b = b, c = c }
end

-- checkTileCollision 00:190F's land branch at 8px tile (d, e) with the AND of the two probed words.
-- Returns `blocked` (the Z flag), the door byte B and the door's C.
function Door.land(room, word, d, e)
    if both(word, LAND_BITS) ~= 0 then
        return { blocked = half_blocks(word, d, e), b = 0 }
    end
    local first = Door.status(room, sra(e), sra(d))
    local right = byte(e + 1)
    if not first then
        -- $199c: a door-dependent tile outside the door slots answers as its own half tile first.
        if half_blocks(room.attribute(d, e), d, e) then return { blocked = true, b = 0 } end
        local second = Door.status(room, sra(right), sra(d))
        if not second or bit(second.c, Door.NORTH) or bit(second.c, Door.SOUTH) then
            return { blocked = true, b = 0 }
        end
        return beside(room, d, right, second.c, second.b)
    end
    -- $19d8: the right-hand tile's status picks the branch; B and C stay the first door's.
    if bit(first.c, Door.EAST) or bit(first.c, Door.WEST) then
        return beside(room, d, right, first.c, first.b)
    end
    if not Door.status(room, sra(right), sra(d)) or bit(right, 1) then return { blocked = true, b = 0 } end
    return { blocked = not bit(room.attribute(d, right), PASSAGE_BIT), b = first.b, c = first.c % SECOND_METATILE }
end

-- The door script a player move request runs, or nil. `source` is the player's room-local object
-- Y/X, `direction` its requested direction bit, `flags` its collision byte; `room` carries the door
-- `bytes`, the live `states` and `attribute(tile_y, tile_x)` (getRoomMetaTileAttributes 00:16AF).
function Door.script(room, source, direction, flags)
    -- getObjectPositionAndCollisionInfo 00:0678: only an 8px-aligned object probes.
    if (source.x % 8) ~= 0 or (source.y % 8) ~= 0 or flags % 8 ~= Door.LAND_MODE then return nil end
    local d = byte(math.floor(source.y / 8) - 2)
    local e = byte(math.floor(source.x / 8) - 1)
    if direction == Door.EAST then
        e = byte(e + 1)
    elseif direction == Door.WEST then
        e = byte(e - 1)
    elseif direction == Door.NORTH then
        d = byte(d - 1)
    else
        d = byte(d + 1)
    end
    -- checkObjectTileCollisions 00:18C0: one row down, the AND of the tile and its right neighbour.
    d = byte(d + 1)
    local answer = Door.land(room, both(room.attribute(d, e), room.attribute(d, byte(e + 1))), d, e)
    -- 00:07F3: a blocked move with a door byte runs it; 00:081D treats B 1..16 as blocked too.
    if answer.b == 0 or not answer.blocked and math.floor((answer.b - 1) / 0x10) ~= 0 then return nil end
    return { script_index = answer.b, trigger = answer.c % SECOND_METATILE }
end

-- getDoorLocationPointers 00:225D: a direction mask's bit number (0 east, 1 west, 2 north, 3 south).
function Door.bit_number(direction)
    for number = 0, 3 do
        if direction == 2 ^ number then return number end
    end
    return nil
end

-- getObjectNearestTilePosition 00:05EF: the 8px tile D (y) and E (x) of room-local source pixels.
function Door.nearest_tile(source)
    return { d = byte(math.floor(source.y / 8) - 2), e = byte(math.floor(source.x / 8) - 1) }
end

-- loadSRAMInitScriptOpenDoorIfInDoorway 02:7ABF's (E, D) table at 02:7AED, grouped by the door the
-- init script opens: $E0 north, $E2 south, $E4 east, $E6 west. D = $FE is ours: who comes in by the north door stands on the
-- very line between the rooms, where FFA's scroll sets nobody down.
local DOORWAYS = {
    { direction = Door.NORTH, tiles = { { 0x09, 0x00 }, { 0x09, 0xFF }, { 0x09, 0xFE } } },
    { direction = Door.SOUTH, tiles = { { 0x09, 0x0D }, { 0x09, 0x0E }, { 0x09, 0x0F } } },
    { direction = Door.EAST, tiles = { { 0x11, 0x06 }, { 0x12, 0x06 }, { 0x13, 0x06 },
        { 0x11, 0x07 }, { 0x12, 0x07 }, { 0x13, 0x07 } } },
    { direction = Door.WEST, tiles = { { 0xFF, 0x06 }, { 0x00, 0x06 }, { 0x01, 0x06 },
        { 0xFF, 0x07 }, { 0x00, 0x07 }, { 0x01, 0x07 } } },
}

-- The door a loaded save's player stands in, as a direction mask, or nil.
function Door.doorway(source)
    local tile = Door.nearest_tile(source)
    for _, group in ipairs(DOORWAYS) do
        for _, pair in ipairs(group.tiles) do
            if pair[1] == tile.e and pair[2] == tile.d then return group.direction end
        end
    end
    return nil
end

-- call_00_22bb as closeDoor 00:22FE calls it: the source pixels an object at `source` is pushed back
-- to when door `direction` closes, or nil when it stands clear of the doorway.
function Door.close_push(direction, source)
    if direction == Door.WEST and source.x < 0x18 then return { x = 0x18, y = source.y } end
    if direction == Door.EAST and source.x >= 0x89 then return { x = 0x88, y = source.y } end
    if direction == Door.SOUTH and source.y >= 0x71 then return { x = source.x, y = 0x70 } end
    if direction == Door.NORTH and source.y < 0x18 then return { x = source.x, y = 0x18 } end
    return nil
end

return Door
