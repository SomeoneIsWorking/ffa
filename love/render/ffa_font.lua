local Codes = require("love.assets.ffa_text_codes")
local HudTiles = require("love.assets.hud_tiles")

local Font = {}
Font.__index = Font
Font.ATLAS_COLUMNS = 16
Font.TILE_SIZE = 8
Font.OPACITY = { 0, 0.38, 0.72, 1 }

function Font.new(assets)
    local valid, err = HudTiles.validate(assets)
    if not valid then return nil, err end
    return setmetatable({ tiles = assets.font, image = nil, quads = nil }, Font)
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

function Font:_ensure_image()
    if self.image then return end
    local width = Font.ATLAS_COLUMNS * Font.TILE_SIZE
    local height = math.ceil(#self.tiles / Font.ATLAS_COLUMNS) * Font.TILE_SIZE
    local data = love.image.newImageData(width, height)
    for tile_index, tile in ipairs(self.tiles) do
        local tile_x = ((tile_index - 1) % Font.ATLAS_COLUMNS) * Font.TILE_SIZE
        local tile_y = math.floor((tile_index - 1) / Font.ATLAS_COLUMNS) * Font.TILE_SIZE
        for y = 0, Font.TILE_SIZE - 1 do
            for x = 0, Font.TILE_SIZE - 1 do
                local alpha = Font.OPACITY[tile[y * Font.TILE_SIZE + x + 1] + 1]
                data:setPixel(tile_x + x, tile_y + y, 1, 1, 1, alpha)
            end
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    local quads = {}
    for index = 0, #self.tiles - 1 do
        quads[index + 1] = love.graphics.newQuad((index % Font.ATLAS_COLUMNS) * Font.TILE_SIZE,
            math.floor(index / Font.ATLAS_COLUMNS) * Font.TILE_SIZE, Font.TILE_SIZE, Font.TILE_SIZE,
            width, height)
    end
    self.image, self.quads = image, quads
end

function Font:draw_tile(tile_id, x, y, scale)
    if type(tile_id) ~= "number" or tile_id ~= math.floor(tile_id)
        or tile_id < HudTiles.FONT_TILE_BASE
        or tile_id >= HudTiles.FONT_TILE_BASE + #self.tiles then
        return false, "FFA font tile ID is outside $20..$7f"
    end
    local tile_index = tile_id - HudTiles.FONT_TILE_BASE + 1
    self:_ensure_image()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.image, self.quads[tile_index], x, y, 0, scale, scale)
    return true
end

function Font:draw_text(text, x, y, scale, allow_partial_icon)
    local tiles, err = Font.layout(text, allow_partial_icon)
    if not tiles then return false, err end
    for index, tile_id in ipairs(tiles) do
        if tile_id then
            local drawn, draw_error = self:draw_tile(tile_id, x + (index - 1) * Font.TILE_SIZE * scale,
                y, scale)
            if not drawn then return false, draw_error end
        end
    end
    return true
end

function Font:release()
    if self.image then self.image:release() end
    self.image, self.quads = nil, nil
end

return Font
