local Codes = require("love.assets.ffa_text_codes")
local HudTiles = require("love.assets.hud_tiles")
local Atlas = require("love.render.ffa_ui_atlas")

local Font = {}
Font.__index = Font

function Font.new(assets)
    local valid, err = HudTiles.validate(assets)
    if not valid then return nil, err end
    return setmetatable({ atlas = Atlas.new(assets.font, HudTiles.FONT_TILE_BASE) }, Font)
end

function Font.layout(text, allow_partial_icon)
    if type(text) ~= "string" then return nil, "FFA font text must be a string" end
    local tiles = {}
    local index = 1
    while index <= #text do
        local character = text:sub(index, index)
        if character == "[" then
            local closing = text:find("]", index + 1, true)
            if not closing then
                if not allow_partial_icon then return nil, "FFA font icon name is incomplete" end
                break -- the source message can be revealed mid-icon name
            end
            local tile = Codes.icon_tile(text:sub(index + 1, closing - 1))
            if not tile then return nil, "FFA font has an unknown icon name" end
            tiles[#tiles + 1] = tile
            index = closing + 1
        else
            local code = Codes.encode_direct(character)
            if not code then return nil, "FFA font cannot encode '" .. character .. "'" end
            tiles[#tiles + 1] = code == 0xFF and false or code - 0x80
            index = index + 1
        end
    end
    return tiles
end

-- The UI colour table every window and the status bar draw with this frame.
function Font:set_colors(colors)
    self.atlas:set_colors(colors)
end

function Font:panel_color()
    return self.atlas.colors[1]
end

function Font:draw_tile(tile_id, x, y, scale)
    return self.atlas:draw(tile_id, x, y, scale)
end

function Font:draw_text(text, x, y, scale, allow_partial_icon)
    local tiles, err = Font.layout(text, allow_partial_icon)
    if not tiles then return false, err end
    for index, tile_id in ipairs(tiles) do
        if tile_id then
            local drawn, draw_error = self:draw_tile(tile_id, x + (index - 1) * Atlas.TILE_SIZE * scale,
                y, scale)
            if not drawn then return false, draw_error end
        end
    end
    return true
end

function Font:release()
    self.atlas:release()
end

return Font
