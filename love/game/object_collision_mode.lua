-- checkTileCollision (bank00 $190f) mode: 0 passes ($192f), 6-7 block ($192b), 1-5 ask the authored world.
local Mode = {}

Mode.FREE = "no_collision_mode"
Mode.BLOCKED = "blocked_collision_mode"
Mode.WORLD = "world"

function Mode.of(flags)
    return flags % 8
end

function Mode.verdict(flags)
    local mode = Mode.of(flags)
    if mode == 0 then
        return Mode.FREE
    elseif mode >= 6 then
        return Mode.BLOCKED
    end
    return Mode.WORLD
end

return Mode
