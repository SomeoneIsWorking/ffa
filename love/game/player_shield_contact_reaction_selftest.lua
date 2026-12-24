local Reaction = require("love.game.player_shield_contact_reaction")

local Selftest = {}

local function floor_everywhere()
    return 0
end

local function target(overrides)
    local entry = {
        object_id = 7, direction = 0x02, collision_flags = 0x91, object_speed = 6,
        behavior_delay = 3, damage_timer = 0,
        position = { x = 4.5, y = 0, z = 4.0 },
        source = { x = 72, y = 64 },
    }
    for key, value in pairs(overrides or {}) do
        if key == "source" then
            entry.source = { x = value.x, y = value.y }
        elseif key == "position" then
            entry.position = { x = value.x, y = value.y or 0, z = value.z }
        else
            entry[key] = value
        end
    end
    return entry
end

local function react(player_direction, entry, floor_query)
    return Reaction.apply({ player = { direction = player_direction }, target = entry,
        floor_query = floor_query or floor_everywhere })
end

-- A clear push moves the target by its object speed, writes the $90 object direction byte and sets
-- the player's $40 bit; the two timers and the collision class are written either way.
function Selftest.run()
    local pushed = react(0x01, target())
    assert(pushed.ok and pushed.target.behavior_delay == 1 and pushed.target.damage_timer == 1
        and pushed.target.collision_flags == 0xB1)
    assert(pushed.push.direction == 0x81 and pushed.push.object_id == 7 and pushed.push.moved
        and pushed.push.movement == "forward")
    assert(pushed.target.direction == 0x91 and pushed.target.source.x == 78 and pushed.target.source.y == 64
        and pushed.player.direction == 0x41)

    -- The playfield boundary is the guest's blocked case: no displacement, no direction writes.
    -- Source pixels on the class-$b0 playfield edge: east $98, west $08, north $10, south $80.
    local blocked_source = { east = 152, west = 8 }
    local blocked = react(0x01, target({ source = { x = blocked_source.east, y = 64 },
        position = { x = 9.5, z = 4.0 } }))
    assert(blocked.ok and not blocked.push.moved and blocked.push.movement == "playfield_boundary")
    assert(blocked.target.behavior_delay == 1 and blocked.target.damage_timer == 1
        and blocked.target.collision_flags == 0xB1)
    assert(blocked.target.direction == 0x02 and blocked.target.source.x == blocked_source.east
        and blocked.player.direction == 0x01)

    local west = react(0x02, target({ source = { x = blocked_source.west, y = 64 },
        position = { x = 0.5, z = 4.0 } }))
    assert(west.ok and not west.push.moved and west.push.movement == "playfield_boundary"
        and west.player.direction == 0x02 and west.target.source.x == blocked_source.west)

    for _, case in ipairs({
        { player = 0x04, source = { x = 64, y = 64 }, position = { x = 4.0, z = 4.0 },
            direction = 0x08, moved_direction = 0x94, key = "y" },
        { player = 0x08, source = { x = 64, y = 64 }, position = { x = 4.0, z = 4.0 },
            direction = 0x04, moved_direction = 0x98, key = "y" },
    }) do
        local step = react(case.player, target({ source = case.source, position = case.position,
            direction = case.direction }))
        assert(step.ok and step.push.moved and step.target.direction == case.moved_direction
            and step.player.direction == case.player + 0x40)
        local sign = case.player == 0x04 and -6 or 6
        assert(step.target.source[case.key] == 64 + sign)
    end

    -- The authored floor is the guest's source-tile gate: a missing floor blocks the push.
    local obstructed = react(0x01, target(), function() return nil end)
    assert(obstructed.ok and not obstructed.push.moved
        and obstructed.push.movement == "authored_obstruction" and obstructed.player.direction == 0x01)
    assert(obstructed.target.source.x == 72 and obstructed.target.direction == 0x02)

    -- In the middle of a stride a creature is asked for the wall on both sides of it, and goes on where there is none.
    local function wall_below(_, to) return to.z <= 4.0 and 0 or nil end
    local stride = { source = { x = 70, y = 64 }, position = { x = 4.375, z = 4.0 }, object_speed = 2 }
    local held = react(0x08, target(stride), wall_below)
    assert(held.ok and not held.push.moved and held.target.position.z == 4.0 and held.player.direction == 0x08,
        "a shield pushes a striding creature into the wall")
    local shoved = react(0x08, target(stride))
    assert(shoved.ok and shoved.push.moved and shoved.target.position.z == 4.125, "a striding creature stands against the shield")

    -- A zero object speed moves nothing, which the guest reads as a blocked push.
    local idle = react(0x01, target({ object_speed = 0 }))
    assert(idle.ok and not idle.push.moved and idle.player.direction == 0x01
        and idle.target.direction == 0x02)

    -- Byte algebra: the $80 flip, the $0f|$b0 class and the player's $40 bit.
    assert(Reaction.push_direction(0x01) == 0x81 and Reaction.push_direction(0xC1) == 0x41
        and Reaction.push_direction(0x81) == 0x01 and Reaction.push_direction(0x100) == nil)
    assert(Reaction.target_collision_class(0x91) == 0xB1 and Reaction.target_collision_class(0x00) == 0xB0
        and Reaction.target_collision_class(0xFF) == 0xBF and Reaction.target_collision_class(1.5) == nil)
    assert(Reaction.player_pushed_direction(0x01) == 0x41 and Reaction.player_pushed_direction(0x41) == 0x41
        and Reaction.player_pushed_direction(nil) == nil)

    -- Negatives: a reaction with an unusable player byte, target byte, position or floor query
    -- reports why instead of pushing something.
    for _, bad in ipairs({
        react(0x100, target()), react("east", target()), react(0x01, nil),
        react(0x01, target({ collision_flags = 0x1FF })), react(0x01, target({ object_speed = -1 })),
        react(0x01, target({ position = { x = 0 / 0, z = 4.0 } })),
        react(0x01, target({ source = { x = 300, y = 64 } })),
        react(0x01, target(), "floor"),
        Reaction.apply("east"),
    }) do
        assert(not bad.ok and type(bad.error) == "string" and #bad.error > 0)
    end
    return true
end

return Selftest
