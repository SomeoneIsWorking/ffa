local Placement = require("love.game.attack_record_placement")

local Selftest = {}

function Selftest.run()
    local anchor = { x = 4, y = 0, z = 4 }
    local slot = {
        collision_flags = 0x58,
        record = { sprite_selector = 0x91, source_x_offset = -10, source_y_offset = 3 },
    }
    local seen = false
    local placement = Placement.place(slot, anchor,
        function(position)
            assert(position == anchor)
            return { x = 64, y = 64 }
        end,
        function(flags, source, source_anchor)
            seen = flags == 0x58 and source.x == 54 and source.y == 67
                and source_anchor == anchor
            return { ok = true, allowed = true }
        end)
    assert(seen and placement.ok and placement.slot.runtime_position.x == 54
        and placement.slot.position.x == 4 - 10 / 16 and placement.slot.direction == 0x11)
    assert(not Placement.place(slot, anchor, function() return nil end,
        function() return { ok = true, allowed = true } end).ok)
    return true
end

return Selftest
