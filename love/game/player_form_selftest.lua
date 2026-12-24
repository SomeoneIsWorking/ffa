local PlayerForm = require("love.game.player_form")
local Simulation = require("love.game.simulation")

local Selftest = {}

function Selftest.run()
    assert(PlayerForm.is_valid(PlayerForm.NORMAL))
    assert(PlayerForm.is_valid(PlayerForm.CHOCOBO))
    assert(PlayerForm.is_valid(PlayerForm.CHOCOBOT))
    assert(PlayerForm.is_valid(PlayerForm.CHOCOBOAT))
    assert(not PlayerForm.is_valid("unknown"))
    assert(PlayerForm.source_collision_flags(PlayerForm.NORMAL) == 0xC9)
    assert(PlayerForm.source_collision_flags(PlayerForm.CHOCOBO) == 0xE1)
    assert(PlayerForm.source_collision_flags(PlayerForm.CHOCOBOT) == 0xF1)
    assert(PlayerForm.source_collision_flags(PlayerForm.CHOCOBOAT) == 0xF5)
    assert(PlayerForm.can_combat(PlayerForm.NORMAL)
        and not PlayerForm.can_combat(PlayerForm.CHOCOBO))
    local navigation = {
        source_pixel_position = function() return { x = 5, y = 13 } end,
        room_position = function() return { x = 0, z = 0 } end,
        position_from_source = function(_, room, source)
            assert(room.x == 0 and room.z == 0 and source.x == 8 and source.y == 16)
            return { x = 0.5, y = 0, z = 1 }
        end,
        ground_at = function() return 0 end,
    }
    local simulation = Simulation.new({ x = 0.3125, y = 0, z = 0.8125 }, navigation)
    local mounted = simulation:set_form(PlayerForm.CHOCOBO)
    assert(mounted.ok and mounted.changed and mounted.collision_flags == 0xE1
        and simulation.form == PlayerForm.CHOCOBO and simulation.position.x == 0.5
        and not simulation:can_combat())
    assert(not simulation:set_form("invalid").ok and simulation.form == PlayerForm.CHOCOBO)
    return true
end

return Selftest
