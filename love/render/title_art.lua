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
-- palette change in the guest cannot silently leave this drawing a different colour. The page's four colours
-- are the interface's (ColourScheme:hud_ramp).

local NativeMenuRender = require("love.render.native_menu")
local Window = require("love.render.ffa_window")

local TitleArtRender = {}
TitleArtRender.__index = TitleArtRender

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

-- The rows of the picture that hold the logo; the rest of the title room is blank paper.
function TitleArtRender.drawn_rows(art)
    local first, last
    for index, pixel in ipairs(art.picture) do
        if pixel ~= 0 then
            local row = math.floor((index - 1) / art.width)
            first, last = first or row, row
        end
    end
    return first, last
end

-- The page in FFA's pixels, 160 x 144 as its screen: logo above, the choices below it, two lines at the foot.
local LOGO_TOP, CHOICES, LINE, TILE = 5, 82, 13, 8
local NOTE, HINT = 20, 10 -- up from the foot

-- Where the page's top and left lie and how large one of its pixels is, whole so that every pixel is as large as the next.
function TitleArtRender.metrics(screen_width, screen_height)
    local scale = math.max(1, math.floor(math.min(screen_width / 160, screen_height / 144)))
    return { scale = scale, left = math.floor((screen_width - 160 * scale) / 2), top = math.floor((screen_height - 144 * scale) / 2) }
end

-- Uploads the logo, point filtered, its paper left clear; made again when the colours change.
function TitleArtRender:_ensure_image(ramp)
    if self.image and self.ramp == ramp then return end
    self:release()
    local art = self.art
    local first, last = TitleArtRender.drawn_rows(art)
    local data = love.image.newImageData(art.width, last - first + 1)
    for y = first, last do
        for x = 0, art.width - 1 do
            local shade = art.shades[art.picture[y * art.width + x + 1] + 1]
            local colour = ramp[shade + 1]
            data:setPixel(x, y - first, colour[1], colour[2], colour[3], shade == 0 and 0 or 1)
        end
    end
    self.image, self.ramp = love.graphics.newImage(data), ramp
    self.image:setFilter("nearest", "nearest")
end

-- FFA's title page: its logo on paper in the interface's four colours, and what `view` (love/game/title_screen.lua) offers in its
-- letters. `font` has the same colours.
function TitleArtRender:draw(view, screen_width, screen_height, font, ramp)
    self:_ensure_image(ramp)
    local page = TitleArtRender.metrics(screen_width, screen_height)
    local scale, middle = page.scale, screen_width / 2
    local paper, ink = ramp[1], ramp[4]
    love.graphics.clear(paper[1], paper[2], paper[3], 1)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(self.image, page.left, page.top + LOGO_TOP * scale, 0, scale, scale)
    local longest = 0
    for _, option in ipairs(view.options) do longest = math.max(longest, #option.label) end
    local left = math.floor(middle - longest * TILE * scale / 2)
    for index, option in ipairs(view.options) do
        local y = page.top + (CHOICES + (index - 1) * LINE) * scale
        love.graphics.setColor(1, 1, 1, 1)
        assert(font:draw_text(option.label, left, y, scale))
        if option.selected then
            Window.pointer(font, left - 1.75 * TILE * scale, y, scale)
        end
    end
    -- The lines at the foot are half as large as the choices. A refusal has words FFA's letters may lack.
    local refused = view.message ~= nil and view.message ~= ""
    love.graphics.setColor(ink[1], ink[2], ink[3], refused and 1 or 0.7)
    local size = love.graphics.getFont():getHeight()
    local small = math.max(1, math.floor(scale / 2))
    for up, text in pairs({ [NOTE] = refused and view.message or view.note, [HINT] = NativeMenuRender.hint(view.hint) }) do
        local y = page.top + (144 - up) * scale
        if not font:draw_text(text, math.floor(middle - #text * TILE * small / 2), math.floor(y + (HINT * scale - TILE * small) / 2), small) then
            love.graphics.printf(text, 0, math.floor(y + (HINT * scale - size) / 2), screen_width, "center")
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

function TitleArtRender:release()
    if self.image then self.image:release() end
    self.image, self.ramp = nil, nil
end

return TitleArtRender
