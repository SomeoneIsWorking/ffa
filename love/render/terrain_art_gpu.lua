local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local TerrainArtGpu = {}
TerrainArtGpu.__index = TerrainArtGpu

local function mesh_of(vertices)
    if #vertices == 0 then return nil end
    return love.graphics.newMesh(WorldMeshGpu.vertex_format(true), vertices, "triangles", "static")
end

-- `classes` is love/render/picture_classes.lua's class per metatile, which picks each slot's palette.
function TerrainArtGpu.new(geometry, classes)
    assert(type(geometry) == "table" and geometry.atlas_pixels and geometry.tops,
        "terrain art needs its decoded atlas geometry")
    return setmetatable({ geometry = geometry, classes = classes, tops = mesh_of(geometry.tops),
        sides = mesh_of(geometry.sides), images = {}, program = WorldMeshGpu.new(true) }, TerrainArtGpu)
end

-- The image of an atlas under a scheme and shade table; `class_of(slot)` names each slot's palette class.
function TerrainArtGpu.atlas_image(geometry, scheme, shades, class_of)
    local resolved = TerrainArtGeometry.atlas_colors(geometry, shades, function(id)
        if id == geometry.base_slot or id == geometry.contour_slot then return scheme:base_ramp() end
        return scheme:class_ramp(geometry.map, class_of(id))
    end)
    local width, height = geometry.atlas_width, geometry.atlas_height
    local data = love.image.newImageData(width, height)
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local color = resolved[y * width + x + 1]
            if color then data:setPixel(x, y, color[1], color[2], color[3], color[4]) end
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    return image
end

-- One image per scheme and shade table, so a palette or Dark change is a texture swap.
function TerrainArtGpu:image_for(scheme, shades)
    local key = tostring(scheme) .. "|" .. table.concat(shades, ",")
    local image = self.images[key]
    if not image then
        image = TerrainArtGpu.atlas_image(self.geometry, scheme, shades, function(id) return self.classes[id] end)
        self.images[key] = image
    end
    return image
end

-- `shades` is the BG surface's shade table for this frame (BGP $e4, or Dark's register).
function TerrainArtGpu:draw(projection, scheme, shades)
    local origin = { x = 0, y = 0, z = 0 }
    if self.tops then
        self.tops:setTexture(self:image_for(scheme, shades))
        self.program:draw(self.tops, projection, origin, "less")
    end
    if self.sides then
        self.sides:setTexture(self:image_for(scheme, TerrainArtGeometry.side_shades(shades)))
        self.program:draw(self.sides, projection, origin, "less")
    end
end

function TerrainArtGpu:release()
    if self.tops then self.tops:release() end
    if self.sides then self.sides:release() end
    for _, image in pairs(self.images) do image:release() end
    self.images = {}
    self.program:release()
end

return TerrainArtGpu
