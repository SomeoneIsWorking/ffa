local Atlas = {}
Atlas.__index = Atlas
Atlas.COLUMNS, Atlas.TILE_SIZE = 16, 8
Atlas.OPACITY = { 0, 0.38, 0.72, 1 }

function Atlas.new(tiles, first_tile_id)
    assert(type(tiles) == "table" and #tiles > 0, "FFA UI atlas needs decoded tiles")
    assert(type(first_tile_id) == "number" and first_tile_id == math.floor(first_tile_id),
        "FFA UI atlas needs an integer tile base")
    return setmetatable({ tiles = tiles, first_tile_id = first_tile_id,
        image = nil, quads = nil }, Atlas)
end

function Atlas:_ensure_image()
    if self.image then return end
    local width = Atlas.COLUMNS * Atlas.TILE_SIZE
    local height = math.ceil(#self.tiles / Atlas.COLUMNS) * Atlas.TILE_SIZE
    local data = love.image.newImageData(width, height)
    for tile_index, tile in ipairs(self.tiles) do
        local tile_x = ((tile_index - 1) % Atlas.COLUMNS) * Atlas.TILE_SIZE
        local tile_y = math.floor((tile_index - 1) / Atlas.COLUMNS) * Atlas.TILE_SIZE
        for y = 0, Atlas.TILE_SIZE - 1 do
            for x = 0, Atlas.TILE_SIZE - 1 do
                local alpha = Atlas.OPACITY[tile[y * Atlas.TILE_SIZE + x + 1] + 1]
                data:setPixel(tile_x + x, tile_y + y, 1, 1, 1, alpha)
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
    self.image, self.quads = image, quads
end

function Atlas:draw(tile_id, x, y, scale)
    if type(tile_id) ~= "number" or tile_id ~= math.floor(tile_id)
        or tile_id < self.first_tile_id or tile_id >= self.first_tile_id + #self.tiles then
        return false, "FFA UI tile ID is outside its decoded atlas"
    end
    local tile_index = tile_id - self.first_tile_id + 1
    self:_ensure_image()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.image, self.quads[tile_index], x, y, 0, scale, scale)
    return true
end

function Atlas:release()
    if self.image then self.image:release() end
    self.image, self.quads = nil, nil
end

return Atlas
