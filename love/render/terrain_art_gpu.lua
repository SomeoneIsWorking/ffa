local Palette = require("love.render.palette")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local TerrainArtGpu = {}
TerrainArtGpu.__index = TerrainArtGpu

function TerrainArtGpu.new(geometry)
    local width, height = geometry.atlas_width, geometry.atlas_height
    local data = love.image.newImageData(width, height)
    for y = 0, height - 1 do
        for x = 0, width - 1 do
            local index = geometry.atlas_pixels[y * width + x + 1] or 0
            local color = assert(Palette.FFA[index + 1], "source terrain palette index is invalid")
            data:setPixel(x, y, color[1], color[2], color[3], 1)
        end
    end
    local image = love.graphics.newImage(data)
    image:setFilter("nearest", "nearest")
    local mesh = love.graphics.newMesh(WorldMeshGpu.vertex_format(true),
        geometry.vertices, "triangles", "static")
    mesh:setTexture(image)
    return setmetatable({ mesh = mesh, image = image, program = WorldMeshGpu.new(true) }, TerrainArtGpu)
end

function TerrainArtGpu:draw(projection)
    self.program:draw(self.mesh, projection, { x = 0, y = 0, z = 0 }, "less")
end

function TerrainArtGpu:release()
    self.mesh:release()
    self.image:release()
    self.program:release()
end

return TerrainArtGpu
