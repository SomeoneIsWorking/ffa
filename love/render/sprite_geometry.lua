local MeshGeometry = require("love.render.mesh_geometry")
local Projection = require("love.render.projection")
local StatusPalette = require("love.render.status_palette")

local SpriteGeometry = {}
local OAM_X_FLIP = 0x20

local function has_x_flip(attributes)
    return math.floor((attributes or 0) / OAM_X_FLIP) % 2 == 1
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

-- Every inked pixel of a pose, as visit(x, y, colour number); returns the picture's width and height.
local function each_pixel(pose, kind, visit)
    assert(kind == "actor" or kind == "projectile", "unknown sprite geometry kind")
    local tile_count = #pose.tiles
    local width = kind == "projectile" and math.min(2, tile_count) * 8 or 16
    local height = kind == "projectile" and math.ceil(tile_count / 2) * 8 or 16
    local flip_x = kind == "actor" and has_x_flip(pose.attr)
    -- An actor is its two 8x16 OAM columns, left then right (love/assets/tile_2bpp.lua obj16_pair).
    assert(kind ~= "actor" or (tile_count == 2 and #pose.tiles[1] == 128 and #pose.tiles[2] == 128),
        "an actor pose is two 8x16 columns")
    for tile_index, pixels in ipairs(pose.tiles) do
        local tile_x = ((tile_index - 1) % 2) * 8
        local tile_y = math.floor((tile_index - 1) / 2) * 8
        for pixel_index, color_index in ipairs(pixels) do
            if color_index ~= 0 then
                local source_x = (pixel_index - 1) % 8
                local x = flip_x and 7 - source_x or source_x
                visit(tile_x + x, tile_y + math.floor((pixel_index - 1) / 8), color_index, width, height)
            end
        end
    end
    return width, height
end

-- `colors` is the OBJ surface's shade-resolved colour table (love/render/status_palette.lua). Nil
-- resolves to the Game Boy ramp's base.
function SpriteGeometry.build(pose, kind, colors)
    local vertices = {}
    each_pixel(pose, kind, function(x, y, color_index, width, height)
        local color, color_error = StatusPalette.resolve(colors, color_index)
        assert(color, color_error)
        append_pixel(vertices, x, y, width, height, color)
    end)
    return vertices
end

-- A pose's outline alone: the figure's own edge pixels, light, and a dark line round them, so that it reads on pale ground and
-- on dark. Gaps inside the figure get none.
local LIGHT, DARK = { 1, 1, 1 }, { 0.09, 0.06, 0.08 }
function SpriteGeometry.outline(pose, kind)
    local filled, outside = {}, {}
    local width, height = each_pixel(pose, kind, function(x, y) filled[y * 64 + x] = true end)
    local open = { { -2, -2 } }
    while #open > 0 do
        local at = table.remove(open)
        local x, y = at[1], at[2]
        local key = y * 64 + x
        if x >= -2 and x <= width + 1 and y >= -2 and y <= height + 1 and not filled[key] and not outside[key] then
            outside[key] = true
            for _, step in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do open[#open + 1] = { x + step[1], y + step[2] } end
        end
    end
    local vertices = {}
    local function beside(set, key) return set[key - 1] or set[key + 1] or set[key - 64] or set[key + 64] end
    for y = -1, height do
        for x = -1, width do
            local key = y * 64 + x
            if filled[key] and beside(outside, key) then
                append_pixel(vertices, x, y, width, height, LIGHT)
            elseif outside[key] and beside(filled, key) then
                append_pixel(vertices, x, y, width, height, DARK)
            end
        end
    end
    return vertices
end

return SpriteGeometry
