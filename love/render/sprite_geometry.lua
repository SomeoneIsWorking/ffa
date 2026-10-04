local MeshGeometry = require("love.render.mesh_geometry")
local StatusPalette = require("love.render.status_palette")

local SpriteGeometry = {}
local OAM_X_FLIP = 0x20
local HEIGHT_SLOPE = 0.85
local VISUAL_RAISE = 0.2 -- Preserve the source billboard's existing screen-space foot lift.

local function has_x_flip(attributes)
    return math.floor((attributes or 0) / OAM_X_FLIP) % 2 == 1
end

local function world_offset(pixel_x, pixel_y, width, height)
    local horizontal = (pixel_x - width * 0.5) / 16
    local vertical = ((height - pixel_y) / 16 + VISUAL_RAISE) / HEIGHT_SLOPE
    return { horizontal * 0.5, vertical, -horizontal * 0.5 }
end

local function append_pixel(vertices, x, y, width, height, color)
    local top_left = world_offset(x, y, width, height)
    local top_right = world_offset(x + 1, y, width, height)
    local bottom_right = world_offset(x + 1, y + 1, width, height)
    local bottom_left = world_offset(x, y + 1, width, height)
    MeshGeometry.quad(vertices, top_left, top_right, bottom_right, bottom_left, color)
end

-- `colors` is the OBJ surface's shade-resolved colour table (love/render/status_palette.lua). Nil
-- resolves to the base ramp, which is the authorial palette every sprite has drawn with.
function SpriteGeometry.build(pose, kind, colors)
    assert(kind == "actor" or kind == "projectile", "unknown sprite geometry kind")
    local tile_count = #pose.tiles
    local width = kind == "projectile" and math.min(2, tile_count) * 8 or 16
    local height = kind == "projectile" and math.ceil(tile_count / 2) * 8 or 16
    local flip_x = kind == "actor" and has_x_flip(pose.attr)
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
