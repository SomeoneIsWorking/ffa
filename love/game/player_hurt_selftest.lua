-- wPlayerDamagedTimer through one hit, one spike and an interrupted throw (01:4F9D, 01:4B38, 00:1778).
local CollisionDirection = require("love.game.collision_direction")
local PlayerHurt = require("love.game.player_hurt")

local Selftest = {}

local function phases(hurt)
    local count, order = {}, {}
    for _ = 1, 0x80 do
        local effect = hurt:tick()
        if effect.phase == "none" then break end
        if not count[effect.phase] then order[#order + 1] = effect.phase end
        count[effect.phase] = (count[effect.phase] or 0) + 1
    end
    return count, table.concat(order, " ")
end

function Selftest.run()
    local hurt = PlayerHurt.new()
    assert(not hurt:is_active() and hurt:tick().phase == "none")
    hurt:hit("west")
    assert(hurt:is_active() and hurt:is_thrown())
    local first = hurt:tick()
    assert(first.phase == "thrown" and first.facing == "west" and first.pose == "hurt" and not first.hidden)
    hurt:hit("west")
    local count, order = phases(hurt)
    assert(order == "thrown stopped blinking over" and count.thrown == 8 and count.stopped == 1
        and count.blinking == PlayerHurt.STOP_TIMER - 2 and count.over == 1, "a hit's phases: " .. order)

    hurt:hit("west")
    for _ = 1, 8 do hurt:tick() end
    local stopped = hurt:tick()
    assert(stopped.phase == "stopped" and stopped.facing == "east", "the thrown player turns back to the blow")

    hurt:spike()
    assert(hurt:is_active() and not hurt:is_thrown())
    local _, spiked = phases(hurt)
    assert(spiked == "blinking over", "a spike does not throw: " .. spiked)

    hurt:hit("north")
    hurt:tick()
    hurt:stop_throw()
    assert(not hurt:is_active() or hurt:tick().phase == "stopped", "a door script ends the throw")

    local at, attacker = { x = 5, y = 0, z = 5 }, { x = 6, y = 0, z = 5 }
    assert(PlayerHurt.throw_facing(at, attacker, CollisionDirection.EAST) == "west", "thrown away from the attacker")
    return true
end

return Selftest
