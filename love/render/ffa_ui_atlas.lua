-- FFA's UI tiles as images, one per colour table (love/render/status_palette.lua). Colour number 0
-- is left clear so the window panel under it shows.
local StatusPalette = require("love.render.status_palette")

local Atlas = {}
Atlas.__index = Atlas
Atlas.COLUMNS, Atlas.TILE_SIZE = 16, 8

function Atlas.new(tiles, first_tile_id)
    assert(type(tiles) == "table" and #tiles > 0, "FFA UI atlas needs decoded tiles")
    assert(type(first_tile_id) == "number" and first_tile_id == math.floor(first_tile_id),
        "FFA UI atlas needs an integer tile base")
    return setmetatable({ tiles = tiles, first_tile_id = first_tile_id, colors = StatusPalette.base_colors(),
        images = {}, quads = nil }, Atlas)
end

function Atlas:set_colors(colors)
    self.colors = colors
end

function Atlas:_ensure_image()
    if self.images[self.colors] then return end
    local width = Atlas.COLUMNS * Atlas.TILE_SIZE
    local height = math.ceil(#self.tiles / Atlas.COLUMNS) * Atlas.TILE_SIZE
    local data = love.image.newImageData(width, height)
    for tile_index, tile in ipairs(self.tiles) do
        local tile_x = ((tile_index - 1) % Atlas.COLUMNS) * Atlas.TILE_SIZE
        local tile_y = math.floor((tile_index - 1) / Atlas.COLUMNS) * Atlas.TILE_SIZE
        for y = 0, Atlas.TILE_SIZE - 1 do
            for x = 0, Atlas.TILE_SIZE - 1 do
                local number = tile[y * Atlas.TILE_SIZE + x + 1]
                local color = assert(StatusPalette.resolve(self.colors, number))
                data:setPixel(tile_x + x, tile_y + y, color[1], color[2], color[3], number == 0 and 0 or 1)
            end
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    local quads = {}
    for index = 0, #self.tiles - 1 do
        quads[index + 1] = love.graphics.newQuad((index % Atlas.COLUMNS) * Atlas.TILE_SIZE,
            math.floor(index / Atlas.COLUMNS) * Atlas.TILE_SIZE, Atlas.TILE_SIZE, Atlas.TILE_SIZE,
            width, height)
    end
    self.images[self.colors], self.quads = image, quads
end

function Atlas:draw(tile_id, x, y, scale)
    if type(tile_id) ~= "number" or tile_id ~= math.floor(tile_id)
        or tile_id < self.first_tile_id or tile_id >= self.first_tile_id + #self.tiles then
        return false, "FFA UI tile ID is outside its decoded atlas"
    end
    local tile_index = tile_id - self.first_tile_id + 1
    self:_ensure_image()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.images[self.colors], self.quads[tile_index], x, y, 0, scale, scale)
    return true
end

function Atlas:release()
    for _, image in pairs(self.images) do image:release() end
    self.images, self.quads = {}, nil
end

return Atlas
