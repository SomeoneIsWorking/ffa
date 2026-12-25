-- The script-tile probe rule (love/game/room_touch_trigger.lua) against hand-worked guest cases:
-- moveObject's 8px gate and direction, prepareTileScriptOrSpikeDamage's tiles and tileScriptOrSpikeDamage's lookup.
local Touch = require("love.game.room_touch_trigger")

local Selftest = {}

local function same(probes, expected)
    if #probes ~= #expected then return false end
    for index, probe in ipairs(probes) do
        local want = expected[index]
        if probe.x ~= want[1] or probe.y ~= want[2] or probe.direction ~= want[3] then return false end
    end
    return true
end

local function probes(from_x, from_y, to_x, to_y)
    return assert(Touch.probes({ x = from_x, y = from_y }, { x = to_x, y = to_y }))
end

-- 00(8,7): metatile (4,1) carries script_0271's $8530; every other metatile is open ground $07c0.
local function attribute_at(tile_x, tile_y)
    if math.floor(tile_x / 2) == 4 and math.floor(tile_y / 2) == 1 then return 0x8530 end
    return 0x07C0
end

function Selftest.run()
    assert(Touch.direction(-1, 0) == Touch.NORTH and Touch.direction(1, 0) == Touch.SOUTH)
    assert(Touch.direction(0, 1) == Touch.EAST and Touch.direction(0, -1) == Touch.WEST)
    assert(Touch.direction(0, 0) == nil and Touch.direction(1, 1) == Touch.SOUTH)
    -- $09F2-$09FB read the byte, not a sign: $e8 has bit 3 set below $f0, so it probes south.
    assert(Touch.direction(-0x18, 0) == Touch.SOUTH and Touch.direction(0x18, 0) == Touch.SOUTH
        and Touch.direction(0x10, 0) == Touch.NORTH)

    assert(#probes(72, 33, 72, 34) == 0, "a step off the 8px grid probes nothing")
    assert(#probes(72, 32, 72, 32) == 0, "standing still probes nothing")
    assert(same(probes(71, 40, 72, 40), { { 7, 4, 0x81 } }), "east, aligned: the column left behind")
    assert(same(probes(79, 40, 80, 40), { { 10, 4, 0x01 } }), "east, straddling: the column entered")
    assert(same(probes(73, 40, 72, 40), { { 10, 4, 0x82 } }) and same(probes(81, 40, 80, 40), { { 9, 4, 0x02 } }))
    assert(same(probes(72, 33, 72, 32), { { 8, 3, 0x04 }, { 8, 4, 0x84 } }), "north onto metatile row 1")
    assert(#probes(72, 41, 72, 40) == 0, "north at an even lower row crosses no metatile edge")
    assert(same(probes(72, 39, 72, 40), { { 8, 4, 0x08 }, { 8, 3, 0x88 } }), "south off metatile row 1")
    assert(#probes(72, 31, 72, 32) == 0, "south at an odd lower row crosses no metatile edge")
    assert(same(probes(80, 39, 80, 40), { { 10, 4, 0x08 }, { 10, 3, 0x88 }, { 9, 4, 0x08 }, { 9, 3, 0x88 } }),
        "a straddling object probes the right column first")

    assert(Touch.position_byte({ x = 8, y = 3 }) == 0x14 and Touch.position_byte({ x = 14, y = 14 }) == 0x77)
    local record = { touch_scripts = { { position = 0x14, script_index = 0x0271 } } }
    local entered = Touch.find(probes(72, 33, 72, 32), attribute_at, record)
    assert(entered.ok and entered.touch.script_index == 0x0271 and entered.direction == 0x04)
    local left = Touch.find(probes(72, 39, 72, 40), attribute_at, record)
    assert(left.ok and left.touch.script_index == 0x0271 and left.direction == 0x88,
        "leaving the tile runs its script with bit 7 set")
    assert(not Touch.find(probes(72, 33, 72, 32), attribute_at, { touch_scripts = { { position = 0x41 } } }).touch,
        "the byte is (Y<<4)|X")
    assert(not Touch.find(probes(88, 33, 88, 32), attribute_at, record).touch, "metatile (5,1) has no script bit")
    local refused = Touch.find(probes(72, 33, 72, 32), function() return nil, "no word" end, record)
    assert(not refused.ok and refused.error == "no word")
    assert(not Touch.probes({ x = 72.5, y = 32 }, { x = 72, y = 32 }))
    assert(#probes(143, 33, 143, 32) == 0 and #Touch.probes(Touch.beside_wall({ x = 143, y = 33 }, { x = 143, y = 32 })) > 0,
        "a walk along a wall in the east reaches the stairs in its corner (issue 0271)")
    assert(#Touch.probes(Touch.beside_wall({ x = 142, y = 32 }, { x = 143, y = 32 })) == 0, "the way walked is as long as it is")
    print("touch triggers: 8px gate, direction bytes, prepareTileScriptOrSpikeDamage probe tiles, (Y<<4)|X lookup, on/off bit 7")
    return true
end

return Selftest
