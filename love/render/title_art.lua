-- The render adapter for FFA's title art. It receives the plain Lua decoded by
-- love/assets/title_art.lua and uploads the picture once; it holds no ROM access and no policy
-- about where the art came from.
--
-- House pattern: love/render/status_hud.lua and love/render/player.lua receive an image plus a
-- verified tile order. This one receives a composed 160x128 colour-index picture, which is what
-- the guest's own drawRoom (00:$471d) produces for the title room, so the pixel order is the
-- source order and nothing is resampled or guessed here.
--
-- wVideoBGP is $e4 (%11_10_01_00, the identity ramp), so a 2bpp colour index N is drawn as DMG
-- shade N. The shades come from the decode, which reads them out of the BGP byte, so a future
-- palette change in the guest cannot silently leave this drawing a different colour.

local TitleArtRender = {}
TitleArtRender.__index = TitleArtRender

-- The DMG's four shades, lightest first, as the product's existing blue-black UI family.
TitleArtRender.SHADE_COLORS = {
    { 0.90, 0.94, 1.00, 1 },
    { 0.44, 0.62, 0.86, 1 },
    { 0.16, 0.30, 0.55, 1 },
    { 0.04, 0.07, 0.14, 1 },
}

local function failure(message)
    return nil, message
end

-- Validates the decoded bundle. A wrong tile index must fail here rather than render garbage, so
-- this checks that every index the picture was composed from is inside the decoded tileset.
function TitleArtRender.validate(art)
    if type(art) ~= "table" or type(art.picture) ~= "table" then
        return failure("title art needs the decoded picture")
    end
    if art.width ~= TitleArtRender.expect_width or art.height ~= TitleArtRender.expect_height then
        return failure(string.format("title art is %sx%s, not the guest's %dx%d",
            tostring(art.width), tostring(art.height),
            TitleArtRender.expect_width, TitleArtRender.expect_height))
    end
    if #art.picture ~= art.width * art.height then
        return failure(string.format("title art picture holds %d pixels, not %d",
            #art.picture, art.width * art.height))
    end
    if type(art.shades) ~= "table" or #art.shades ~= 4 then
        return failure("title art needs the four shades its BGP byte maps to")
    end
    for index, shade in ipairs(art.shades) do
        if type(shade) ~= "number" or shade ~= math.floor(shade) or shade < 0 or shade > 3 then
            return failure(string.format("title art shade %d is not a DMG shade", index - 1))
        end
    end
    if type(art.tileset) ~= "table" or #art.tileset ~= TitleArtRender.expect_tile_count then
        return failure(string.format("title art holds %s tiles, not the guest's %d",
            tostring(art.tileset and #art.tileset), TitleArtRender.expect_tile_count))
    end
    if type(art.tile_order) ~= "table" or #art.tile_order == 0 then
        return failure("title art needs the verified tile order")
    end
    for position, tile_id in ipairs(art.tile_order) do
        if type(tile_id) ~= "number" or tile_id ~= math.floor(tile_id)
            or tile_id < 0 or tile_id >= #art.tileset then
            return failure(string.format("title art tile %d is tile $%s, outside its $%02x-entry tileset",
                position, tostring(tile_id), #art.tileset))
        end
    end
    for index, pixel in ipairs(art.picture) do
        if type(pixel) ~= "number" or pixel ~= math.floor(pixel) or pixel < 0 or pixel > 3 then
            return failure(string.format("title art pixel %d is colour $%s, not a 2bpp index",
                index, tostring(pixel)))
        end
    end
    return true
end

-- The guest's own dimensions, from drawRoom (01:$471d: `ld C,$08` rows, `ld B,$0a` columns) and
-- tilesetGfxTitle's 16 x 12 tiles. A decode that produced anything else is not FFA's title art
-- and must not be drawn as if it were.
TitleArtRender.expect_width = 160
TitleArtRender.expect_height = 128
TitleArtRender.expect_tile_count = 192

-- The tile order the adapter is asked for: the order love/assets/title_art.lua verified, handed
-- back unchanged. Exists so the selftest can assert the render layer is driven by the decoder's
-- order rather than re-deriving one from the composed image.
function TitleArtRender.tile_order(art)
    if type(art) ~= "table" or type(art.tile_order) ~= "table" then return nil end
    return art.tile_order
end

-- Every tile index a bundle names, in range. A wrong index must fail here rather than render
-- whatever happened to be at that address, so this is the gate the caller runs before drawing.
function TitleArtRender.validate_tiles(art, order)
    if type(art) ~= "table" or type(art.tileset) ~= "table" then
        return failure("title art needs its decoded tileset")
    end
    if type(order) ~= "table" or #order == 0 then
        return failure("title art needs a tile order")
    end
    for position, tile_id in ipairs(order) do
        if type(tile_id) ~= "number" or tile_id ~= math.floor(tile_id) then
            return failure(string.format("title art tile %d is not an integer", position))
        end
        if tile_id < 0 or tile_id >= #art.tileset then
            return failure(string.format("title art tile $%04x is outside its $%02x-entry tileset",
                tile_id, #art.tileset))
        end
    end
    return true
end

-- The draw request the adapter would upload: plain Lua, no ROM, no re-derivation.
function TitleArtRender.request(art)
    local ok, err = TitleArtRender.validate(art)
    if not ok then return nil, err end
    local tiles_ok, tiles_error = TitleArtRender.validate_tiles(art, art.tile_order)
    if not tiles_ok then return nil, tiles_error end
    return { picture = art.picture, width = art.width, height = art.height, shades = art.shades,
        tiles = art.tileset, tile_order = art.tile_order, scroll = art.scroll }
end

-- A bundle that is not the decoded art: a truncated pixel run or an out-of-range colour index.
function TitleArtRender.validate_bundle(bundle)
    if type(bundle) ~= "table" or type(bundle.picture) ~= "table" then
        return failure("title art needs a decoded picture")
    end
    if bundle.width ~= nil and bundle.width ~= TitleArtRender.expect_width then
        return failure(string.format("title art is %s wide, not the guest's %d",
            tostring(bundle.width), TitleArtRender.expect_width))
    end
    local expected = TitleArtRender.expect_width * TitleArtRender.expect_height
    if #bundle.picture ~= expected then
        return failure(string.format("title art picture holds %d pixels, not %d", #bundle.picture, expected))
    end
    for index, pixel in ipairs(bundle.picture) do
        if type(pixel) ~= "number" or pixel ~= math.floor(pixel) or pixel < 0 or pixel > 3 then
            return failure(string.format("title art pixel %d is not a 2bpp colour index", index))
        end
    end
    return true
end

function TitleArtRender.new(art)
    local ok, err = TitleArtRender.validate(art)
    if not ok then return nil, err end
    return setmetatable({ art = art, image = nil }, TitleArtRender)
end

-- Uploads the picture as an image. Point filtered, because this is source art and the acceptance
-- in docs/orientation.md requires point filtering for source-art presentation.
function TitleArtRender:_ensure_image()
    if self.image then return end
    local art = self.art
    local data = love.image.newImageData(art.width, art.height)
    local ramp = {}
    for index = 0, 3 do
        local color = TitleArtRender.SHADE_COLORS[art.shades[index + 1] + 1]
        ramp[index] = color
    end
    for y = 0, art.height - 1 do
        for x = 0, art.width - 1 do
            local shade = ramp[art.picture[y * art.width + x + 1]]
            data:setPixel(x, y, shade[1], shade[2], shade[3], shade[4])
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    self.image = image
end

-- The rectangle the art occupies on screen: `scale` guest pixels per host pixel, integer, centred
-- horizontally and placed in the upper part of the panel the option list sits under.
function TitleArtRender.rectangle(screen_width, screen_height, scale)
    if type(screen_width) ~= "number" or type(screen_height) ~= "number"
        or screen_width <= 0 or screen_height <= 0 then
        return nil, "title art needs a positive screen size"
    end
    if type(scale) ~= "number" or scale ~= math.floor(scale) or scale < 1 then
        return nil, "title art scale must be a positive integer"
    end
    local art = self.art
    local width, height = art.width * scale, art.height * scale
    if height * 2 > screen_height then
        return nil, string.format("title art needs %dpx of the %dpx screen at scale %d",
            height, screen_height, scale)
    end
    return { x = math.floor((screen_width - width) * 0.5), y = 8, width = width, height = height }
end

-- Draws the art. Returns false with a reason rather than drawing something that is not FFA's.
function TitleArtRender:draw(screen_width, screen_height, scale)
    local ok, err = TitleArtRender.validate(self.art)
    if not ok then return false, err end
    local rect, rect_error = self:rectangle(screen_width, screen_height, scale)
    if not rect then return false, rect_error end
    self:_ensure_image()
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.image, rect.x, rect.y, 0, scale, scale)
    return true
end

function TitleArtRender:release()
    if self.image then self.image:release() end
    self.image = nil
end

return TitleArtRender