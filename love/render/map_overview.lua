-- Draws FFA's map screen (love/assets/overview.lua) as large as whole pixels allow, on its own darkest ground.
local MapOverviewRender = {}

local uploaded = setmetatable({}, { __mode = "k" })

local function image_of(pixels, width, height, ramp, clear)
    local data = love.image.newImageData(width, height)
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local index = pixels[y * width + x + 1]
            local shade = ramp[index + 1]
            data:setPixel(x, y, shade[1], shade[2], shade[3], clear and index == 0 and 0 or 1)
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    return image
end

-- `ramp` is the scheme's four colours, lightest first.
function MapOverviewRender.draw(picture, marker_shown, ramp, width, height)
    local images = uploaded[picture]
    if not images or images.ramp ~= ramp or images.version ~= picture.version then
        images = { ramp = ramp, version = picture.version, sheet = image_of(picture.pixels, picture.width, picture.height, ramp),
            marker = picture.marker and image_of(picture.marker.tile, 8, 8, ramp, true) }
        uploaded[picture] = images
    end
    local scale = math.max(1, math.floor(math.min(width / picture.width, height / picture.height)))
    local left, top = math.floor((width - picture.width * scale) / 2), math.floor((height - picture.height * scale) / 2)
    local ground = ramp[4]
    love.graphics.clear(ground[1], ground[2], ground[3], 1)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(images.sheet, left, top, 0, scale, scale)
    if marker_shown then
        love.graphics.draw(images.marker, left + picture.marker.x * scale, top + picture.marker.y * scale, 0, scale, scale)
    end
end

return MapOverviewRender
