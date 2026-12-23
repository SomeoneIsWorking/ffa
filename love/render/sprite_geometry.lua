local MeshGeometry = require("love.render.mesh_geometry")
local Projection = require("love.render.projection")
local StatusPalette = require("love.render.status_palette")

local SpriteGeometry = {}
local OAM_X_FLIP, OAM_Y_FLIP = 0x20, 0x40
local WIDTH, HEIGHT = 16, 16

local function has_flag(attributes, flag)
    return math.floor((attributes or 0) / flag) % 2 == 1
end

-- A source pixel is 1/16 of a world unit on screen. The billboard stands upright through its feet and is
-- taller by the camera's pitch, so FFA's pixels stay square on screen while the figure is in front of a
-- wall behind its feet from foot to head.
local function world_offset(pixel_x, pixel_y, width, height)
    return { (pixel_x - width * 0.5) / 16, (height - pixel_y) / 16 * Projection.UPRIGHT, 0 }
end

local function append_pixel(vertices, x, y, width, height, color)
    local top_left = world_offset(x, y, width, height)
    local top_right = world_offset(x + 1, y, width, height)
    local bottom_right = world_offset(x + 1, y + 1, width, height)
    local bottom_left = world_offset(x, y + 1, width, height)
    MeshGeometry.quad(vertices, top_left, top_right, bottom_right, bottom_left, color)
end

-- `colors` is the OBJ surface's shade-resolved colour table (love/render/status_palette.lua). Nil
-- resolves to the Game Boy ramp's base.
function SpriteGeometry.build(pose, colors)
    -- A sprite is its two 8x16 OAM columns, left then right (love/assets/tile_2bpp.lua obj16_pair); a flip
    -- turns each column over in its own place, and FFA's rows already name them in flipped order.
    assert(#pose.tiles == 2 and #pose.tiles[1] == 128 and #pose.tiles[2] == 128, "a sprite is two 8x16 columns")
    local flip_x, flip_y = has_flag(pose.attr, OAM_X_FLIP), has_flag(pose.attr, OAM_Y_FLIP)
    local vertices = {}
    for column, pixels in ipairs(pose.tiles) do
        for pixel_index, color_index in ipairs(pixels) do
            if color_index ~= 0 then
                local color, color_error = StatusPalette.resolve(colors, color_index)
                assert(color, color_error)
                local x, y = (pixel_index - 1) % 8, math.floor((pixel_index - 1) / 8)
                if flip_x then x = 7 - x end
                if flip_y then y = HEIGHT - 1 - y end
                append_pixel(vertices, (column - 1) * 8 + x, y, WIDTH, HEIGHT, color)
            end
        end
    end
    return vertices
end

return SpriteGeometry
