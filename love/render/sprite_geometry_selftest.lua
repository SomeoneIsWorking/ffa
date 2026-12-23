local Palette = require("love.render.palette")
local Projection = require("love.render.projection")
local SpriteGeometry = require("love.render.sprite_geometry")

local Selftest = {}

local function pixel_tile(color_index)
    local pixels = {}
    for index = 1, 128 do pixels[index] = 0 end
    pixels[1] = color_index
    return pixels
end

function Selftest.run()
    local pose = { tiles = { pixel_tile(3), pixel_tile(2) }, attr = 0 }
    local vertices = SpriteGeometry.build(pose)
    assert(#vertices == 12 and vertices[1][4] == Palette.GB_RAMP[4][1] and vertices[7][4] == Palette.GB_RAMP[3][1],
        "only two opaque source pixels should produce colored actor quads")
    local projection = Projection.new({ x = 0, y = 0, z = 0 }, 800, 600, 10)
    local anchor = { x = 0.5, y = 0, z = 0.5 }
    local first = vertices[1]
    local sx, sy = projection:screen({ x = anchor.x + first[1],
        y = anchor.y + first[2], z = anchor.z + first[3] })
    local anchor_x, anchor_y = projection:screen(anchor)
    local pixel_size = projection.scale / 16
    assert(math.abs(sx - (anchor_x - 8 * pixel_size)) < 0.001
        and math.abs(sy - (anchor_y - 16 * pixel_size)) < 0.001,
        "the 3D actor corner must project to the FFA pixel position above its feet")
    local flipped = SpriteGeometry.build({ tiles = pose.tiles, attr = 0x20 })
    local fx = projection:screen({ x = anchor.x + flipped[1][1],
        y = anchor.y + flipped[1][2], z = anchor.z + flipped[1][3] })
    assert(math.abs(fx - sx - 7 * pixel_size) < 0.001,
        "the source OAM X-flip must stay within its tile")
    local turned = SpriteGeometry.build({ tiles = pose.tiles, attr = 0x40 })
    local _, ty = projection:screen({ x = anchor.x + turned[1][1],
        y = anchor.y + turned[1][2], z = anchor.z + turned[1][3] })
    assert(math.abs(ty - sy - 15 * pixel_size) < 0.001, "the source OAM Y-flip turns the 8x16 column over")
    return true
end

return Selftest
