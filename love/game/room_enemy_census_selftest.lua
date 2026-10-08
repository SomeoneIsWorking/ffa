local Census = require("love.game.room_enemy_census")

local Selftest = {}

local function records(...)
    local list = {}
    for index, flags in ipairs({ ... }) do list[index] = { collision_flags = flags } end
    return list
end

function Selftest.run()
    assert(Census.count(records(0x90, 0x93, 0xB0, 0x10, 0x80, 0xD0, 0x00, 0xC0)) == 4,
        "only collision classes $90, $B0 and $10 count, whatever the low nibble")
    assert(not Census.count(records(0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90, 0x90)))
    assert(not Census.count({ { collision_flags = 0x100 } }))

    local census = Census.new()
    assert(census:prime(records(0x90, 0xB0, 0x80)).count == 2 and census.living == 2)
    assert(not census:check(records(0x90, 0xB0, 0x80)).all_defeated)
    local one_left = census:check(records(0xB0, 0x80))
    assert(one_left.ok and not one_left.all_defeated and census.living == 1,
        "a count change that does not reach zero does not fire")
    local cleared = census:check(records(0x80))
    assert(cleared.ok and cleared.all_defeated and census.living == 0, "the drop to zero fires")
    assert(not census:check(records(0x80)).all_defeated, "zero fires once")
    assert(not census:check(records(0x90)).all_defeated and census.living == 1,
        "a count rising from zero does not fire")

    -- Entering an empty area primes the count to zero, so nothing ever fires there.
    local empty = Census.new()
    assert(empty:prime(records(0x90, 0x90)).ok)
    assert(empty:prime(records()).count == 0 and empty.living == 0)
    assert(not empty:check(records()).all_defeated and not empty:check(records(0x80)).all_defeated)
    assert(not empty:check({ 7 }).ok)
    return true
end

return Selftest
