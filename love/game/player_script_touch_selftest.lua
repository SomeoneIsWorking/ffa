-- friendlyCollisionHandling 03:4574 and .scriptOnTouch 01:5010 over room-local source pixels: a head-on
-- step asks for the script, an idle or crossing contact pushes the object clear (four bits of Y offset,
-- three of X), and the face-off snaps the player and puts the object 16 px away facing it, E/W first.
local Direction = require("love.game.collision_direction")
local Touch = require("love.game.player_script_touch")

local Selftest = {}

local STEP_NORTH, STEP_SOUTH = Touch.STEPPING + Direction.NORTH, Touch.STEPPING + Direction.SOUTH

function Selftest.run()
    assert(Touch.overlaps({ x = 112, y = 79 }, { x = 112, y = 64 })
        and not Touch.overlaps({ x = 112, y = 80 }, { x = 112, y = 64 }), "the reach is strictly under 16 px")
    -- Stepping north from 16 px below: the Y stage sees no offset, so it is a talk from the south.
    local head_on = Touch.decide({ x = 112, y = 80 }, { x = 112, y = 64 }, STEP_NORTH, Direction.SOUTH)
    assert(head_on.ok and head_on.action == "script" and head_on.direction == Direction.SOUTH)
    -- Standing 12 px below: the object is pushed up to 16 px apart and shown facing away.
    local idle = Touch.decide({ x = 112, y = 76 }, { x = 112, y = 64 }, 0, Direction.SOUTH)
    assert(idle.ok and idle.action == "push" and idle.delta.x == 0 and idle.delta.y == -4
        and idle.object_direction == Direction.SOUTH + Touch.PUSHED_DIRECTION_BITS)
    -- Stepping south into it from above is a talk, not a push.
    local from_north = Touch.decide({ x = 112, y = 52 }, { x = 112, y = 64 }, STEP_SOUTH, Direction.NORTH)
    assert(from_north.ok and from_north.action == "script" and from_north.direction == Direction.NORTH)
    -- A diagonal contact pushes on Y first.
    local diagonal = Touch.decide({ x = 120, y = 72 }, { x = 112, y = 64 }, 0, Direction.SOUTH)
    assert(diagonal.ok and diagonal.action == "push" and diagonal.delta.y == -8)
    -- Walking east along a row with three bits of X offset pushes the object east.
    local crossing = Touch.decide({ x = 101, y = 64 }, { x = 112, y = 64 }, Touch.STEPPING + Direction.SOUTH,
        Direction.WEST)
    assert(crossing.ok and crossing.action == "push" and crossing.delta.x == 5 and crossing.delta.y == 0)

    local south = Touch.face_off({ x = 113, y = 81 }, { x = 110, y = 66 }, Direction.NORTH)
    assert(south.ok and south.player_source.x == 112 and south.player_source.y == 80
        and south.object_source.x == 112 and south.object_source.y == 64 and south.object_facing == Direction.SOUTH)
    local corner = Touch.face_off({ x = 104, y = 104 }, { x = 114, y = 94 }, Direction.NORTH)
    assert(corner.ok and corner.object_source.x == 120 and corner.object_source.y == 96
        and corner.object_facing == Direction.WEST, "a diagonal resolves east/west first")
    local same = Touch.face_off({ x = 16, y = 16 }, { x = 16, y = 16 }, Direction.WEST)
    assert(same.ok and same.object_source.x == 0 and same.object_facing == Direction.EAST,
        "coincident objects use the player's facing")
    assert(not Touch.decide({ x = -1, y = 0 }, { x = 0, y = 0 }, 0, 1).ok)
    print("script touch: a head-on step talks, idle and crossing contacts push the object to 16 px, and the "
        .. "face-off snaps the player and puts the object in front of it, east/west first")
    return true
end

return Selftest
