-- love/game/room_door.lua against the guest's door rule on a templated room's south door, the case the
-- SameBoy oracle traces in Topple's inn 04(0,1): from (80,112) a down request reaches runScriptAndStopKnockback
-- with B = 4 (the door byte) and C = $08.
local Door = require("love.game.room_door")

local Selftest = {}

local OPEN, DOOR_DEPENDENT, PASSAGE = 0x0530, 0x0000, 0x0008

-- A 10x8 room of open floor whose south door metatiles (4,7) and (5,7) carry `door_word`.
local function room(bytes, states, door_word)
    return { bytes = bytes, states = states, attribute = function(tile_y, tile_x)
        local x, y = math.floor(math.min(tile_x, 0x13) / 2), math.floor(math.min(tile_y, 0x0F) / 2)
        if y == 7 and (x == 4 or x == 5) then return door_word end
        return OPEN
    end }
end

function Selftest.run()
    local inn = room({ 2, 2, 2, 4 }, 0, PASSAGE)
    local found = Door.script(inn, { x = 80, y = 112 }, Door.SOUTH, 0xC9)
    assert(found and found.script_index == 4 and found.trigger == Door.SOUTH,
        "the inn's south door must run door byte 4 with A = $08")
    assert(Door.script(inn, { x = 80, y = 104 }, Door.SOUTH, 0xC9) == nil,
        "a request one tile short of the door probes open floor")
    assert(Door.script(inn, { x = 81, y = 112 }, Door.SOUTH, 0xC9) == nil, "an unaligned object does not probe")
    assert(Door.script(inn, { x = 80, y = 112 }, Door.SOUTH, 0xF5) == nil, "the water mode reads no door")
    assert(Door.script(inn, { x = 80, y = 112 }, Door.EAST, 0xC9) == nil, "an east request probes no door")
    -- getDoorStatus: an opened door's B is 0, so nothing runs.
    assert(Door.script(room({ 2, 2, 2, 4 }, Door.SOUTH, PASSAGE), { x = 80, y = 112 }, Door.SOUTH, 0xC9) == nil,
        "a door wDoorStates holds open runs no script")
    -- Without bit $08 the move is blocked (Z) and a byte above 16 still runs from .blocked.
    local blocked = Door.script(room({ 2, 2, 2, 0x89 }, 0, DOOR_DEPENDENT), { x = 80, y = 112 }, Door.SOUTH, 0xC9)
    assert(blocked and blocked.script_index == 0x89, "a blocked door move runs its byte")
    assert(Door.script(room({ 2, 2, 2, 0x89 }, 0, PASSAGE), { x = 80, y = 112 }, Door.SOUTH, 0xC9) == nil,
        "an open move with a byte above 16 passes without a script")
    -- checkMovingInPossibleDoorLocation: slot order S N W E, bit 7 for the second metatile.
    local south = Door.location(4, 7)
    assert(south.c == 0x88 and south.direction == 3)
    assert(Door.location(9, 3).c == 0x81 and Door.location(9, 3).direction == 0)
    assert(Door.location(0xFF, 4).c == Door.WEST and Door.location(3, 3) == nil)
    -- loadRoomMetaTilesTemplated: bit-7 doors and the entered door start open.
    assert(Door.initial_states({ 0x80, 2, 2, 4 }, 0) == Door.EAST)
    assert(Door.initial_states({ 2, 2, 2, 4 }, Door.entered_through({ x = 0, z = 0 }, { x = 0, z = 1 }))
        == Door.NORTH)
    assert(Door.entered_through({ x = 1, z = 0 }, { x = 0, z = 0 }) == Door.EAST)
    print("room doors: getDoorStatus slots and wDoorStates, the land door branch and .blocked's script "
        .. "choice match the guest; the inn's south door runs byte 4 with A = $08 from (80,112)")
    return true
end

return Selftest
