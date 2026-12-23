local Conversion = require("love.game.death_chest_conversion")
local Position = require("love.game.death_chest_position")
local Terrain = require("love.world.terrain")

local Selftest = {}

function Selftest.run()
    local position = { x = 4, y = 1, z = 3 }
    local types = { 0x11, 0x12, 0x14 }
    assert(Conversion.resolve(false, 0x12, types, 0x438, position).reason == "drop_roll_missed")
    assert(Conversion.resolve(true, 0x12, types, 0, position).reason == "no_chest_script")
    local match = Conversion.resolve(true, 0x12, types, 0x438, position)
    assert(match.ok and match.converted and match.spawn_slot == 1 and match.chest_actor_id == 0x0D
        and match.open_script_index == 0x438 and match.position.x == 4)
    local duplicate = Conversion.resolve(true, 0x12, { 0x12, 0x14, 0x12 }, 0x438, position)
    assert(duplicate.spawn_slot == 0 and duplicate.chest_actor_id == 0x0C)
    local unmatched = Conversion.resolve(true, 0x15, types, 0x44B, position)
    assert(unmatched.spawn_slot == 0 and unmatched.chest_actor_id == 0x0C)
    assert(not Conversion.resolve(true, 0x100, types, 1, position).ok)
    assert(not Conversion.resolve(true, 1, { 1, 2 }, 1, position).ok)
    assert(not Conversion.resolve(true, 1, types, 0x10000, position).ok)
    local world = {
        room_position = function() return { x = 7, z = 5 } end,
        source_pixel_position = function() return { x = 60, y = 44 } end,
        floor_at = function() return 3 end,
        position_from_source = Terrain.position_from_source,
    }
    local nearest = Position.nearest_authored(world, position)
    assert(nearest.ok and nearest.source.x == 64 and nearest.source.y == 48
        and nearest.position.x == 74 and nearest.position.y == 3 and nearest.position.z == 43)
    world.source_pixel_position = function() return { x = 156, y = 44 } end
    assert(Position.nearest_authored(world, position).source.x == 152, "a chest stays in its room's picture")
    world.floor_at = function() return nil end
    nearest = Position.nearest_authored(world, position)
    assert(nearest.ok and nearest.floorless and nearest.position.y == position.y, "a monster knocked off the ground leaves its chest there")
    return true
end

return Selftest
