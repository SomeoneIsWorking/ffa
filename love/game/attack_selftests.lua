local PlacementSelftest = require("love.game.attack_record_placement_selftest")
local CollisionSelftest = require("love.game.attack_object_tile_collision_selftest")
local MagicDamageSelftest = require("love.game.magic_damage_selftest")

local Selftests = {}

function Selftests.run()
    assert(PlacementSelftest.run())
    assert(CollisionSelftest.run())
    assert(MagicDamageSelftest.run())
    return true
end

return Selftests
