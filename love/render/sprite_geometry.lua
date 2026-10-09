local MeshGeometry = require("love.render.mesh_geometry")
local Projection = require("love.render.projection")
local StatusPalette = require("love.render.status_palette")

local SpriteGeometry = {}
local OAM_X_FLIP = 0x20

local function has_x_flip(attributes)
    return math.floor((attributes or 0) / OAM_X_FLIP) % 2 == 1
end

-- A source pixel is 1/16 of a world unit along the camera's right and up axes, so a billboard stands
-- in one depth plane through its feet and shows FFA's pixels square at the cell's own size.
local function world_offset(pixel_x, pixel_y, width, height)
    local horizontal = (pixel_x - width * 0.5) / 16
    local vertical = (height - pixel_y) / 16
    local right, up = Projection.RIGHT, Projection.UP
    return { right[1] * horizontal + up[1] * vertical, right[2] * horizontal + up[2] * vertical,
        right[3] * horizontal + up[3] * vertical }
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
function SpriteGeometry.build(pose, kind, colors)
    assert(kind == "actor" or kind == "projectile", "unknown sprite geometry kind")
    local tile_count = #pose.tiles
    local width = kind == "projectile" and math.min(2, tile_count) * 8 or 16
    local height = kind == "projectile" and math.ceil(tile_count / 2) * 8 or 16
    local flip_x = kind == "actor" and has_x_flip(pose.attr)
    -- An actor is its two 8x16 OAM columns, left then right (love/assets/tile_2bpp.lua obj16_pair).
    assert(kind ~= "actor" or (tile_count == 2 and #pose.tiles[1] == 128 and #pose.tiles[2] == 128),
        "an actor pose is two 8x16 columns")
    local vertices = {}
    for tile_index, pixels in ipairs(pose.tiles) do
        local tile_x = ((tile_index - 1) % 2) * 8
        local tile_y = math.floor((tile_index - 1) / 2) * 8
        for pixel_index, color_index in ipairs(pixels) do
            if color_index ~= 0 then
                local color, color_error = StatusPalette.resolve(colors, color_index)
                assert(color, color_error)
                local source_x = (pixel_index - 1) % 8
                local x = flip_x and 7 - source_x or source_x
                local y = math.floor((pixel_index - 1) / 8)
                append_pixel(vertices, tile_x + x, tile_y + y, width, height, color)
            end
        end
    end
    return vertices
end

return SpriteGeometry
