local StatusPalette = require("love.render.status_palette")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local TerrainArtGpu = {}
TerrainArtGpu.__index = TerrainArtGpu

-- One image per distinct colour table. The base ramp and the decoded BGP are two interned tables,
-- so Dark is a texture swap instead of a per-frame atlas re-encode.
function TerrainArtGpu:image_for(colors)
    local image = self.images[colors]
    if not image then
        local width, height = self.geometry.atlas_width, self.geometry.atlas_height
        local resolved = TerrainArtGeometry.atlas_colors(self.geometry, colors)
        local data = love.image.newImageData(width, height)
        for y = 0, height - 1 do
            for x = 0, width - 1 do
                local color = resolved[y * width + x + 1]
                data:setPixel(x, y, color[1], color[2], color[3], color[4])
            end
        end
        image = love.graphics.newImage(data)
        image:setFilter("nearest", "nearest")
        self.images[colors] = image
    end
    return image
end

function TerrainArtGpu.new(geometry)
    assert(type(geometry) == "table" and geometry.atlas_pixels and geometry.vertices,
        "terrain art needs its decoded atlas geometry")
    local mesh = love.graphics.newMesh(WorldMeshGpu.vertex_format(true), geometry.vertices,
        "triangles", "static")
    local gpu = setmetatable({ geometry = geometry, mesh = mesh, images = {}, colors = nil,
        image = nil, program = WorldMeshGpu.new(true) }, TerrainArtGpu)
    local base = StatusPalette.base_colors()
    gpu.image, gpu.colors = gpu:image_for(base), base
    mesh:setTexture(gpu.image)
    return gpu
end

-- `colors` is the BGP surface's shade-resolved colour table; nil keeps the base ramp.
function TerrainArtGpu:draw(projection, colors)
    colors = colors or StatusPalette.base_colors()
    if colors ~= self.colors then
        self.colors, self.image = colors, self:image_for(colors)
        self.mesh:setTexture(self.image)
    end
    self.program:draw(self.mesh, projection, { x = 0, y = 0, z = 0 }, "less")
end

function TerrainArtGpu:release()
    self.mesh:release()
    for _, image in pairs(self.images) do image:release() end
    self.images = {}
    self.image = nil
    self.program:release()
end

return TerrainArtGpu