-- The unseen keepers of FFA's secret walls (NPC types $25-$28): scripts 01FA-01FD open the wall when one dies, and take it away when
-- the player walks into it on the way back through.
local SecretWall = {}

-- By script: where the wall lies from the room, and its bit in the room's door states.
local WALLS = {
    [0x1FA] = { x = 0, z = -1, bit = 4 }, [0x1FB] = { x = 0, z = 1, bit = 8 },
    [0x1FC] = { x = 1, z = 0, bit = 1 }, [0x1FD] = { x = -1, z = 0, bit = 2 },
}

-- The wall `target` keeps, or nil.
function SecretWall.of(target)
    return target.active ~= false and target.definition and WALLS[target.definition.script_index] or nil
end

-- Whether `target` stands inside a wall that is still shut. FFA's player stops 16 pixels before it, just out of touch; the remake's
-- may lean a little nearer, and a touch would take the keeper away and leave nobody to open the wall (issue 0230).
function SecretWall.walled_in(app, target)
    local wall = SecretWall.of(target)
    return wall ~= nil and app.room_session ~= nil and math.floor(app.room_session.doors.states / wall.bit) % 2 == 0
end

return SecretWall
