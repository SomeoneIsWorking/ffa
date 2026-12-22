-- The GPU side of a hand-designed stage: its solid blocks in FFA's pictures and its moving water.
local MeshGeometry = require("love.render.mesh_geometry")
local StageGeometry = require("love.render.stage_geometry")
local StageWater = require("love.render.stage_water")
local StatusPalette = require("love.render.status_palette")
local TerrainArtGpu = require("love.render.terrain_art_gpu")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local StageGpu = {}
StageGpu.__index = StageGpu

function StageGpu.new(stage, art)
    local builder = StageGeometry.build(stage, art)
    local classes = {}
    for id, class in pairs(stage.colours) do classes[id] = class end
    for id, slot in pairs(builder.atlas.cutout_slots) do classes[slot] = stage.colours[id] end
    for id, slot in pairs(builder.atlas.light_slots) do classes[slot] = stage.colours[id] end
    return setmetatable({ builder = builder, atlas = builder.atlas, classes = classes, map = stage.map, images = {},
        solid = love.graphics.newMesh(WorldMeshGpu.vertex_format(true), builder.solid, "triangles", "static"),
        program = WorldMeshGpu.new(true, true), water = StageWater.new(builder, art),
        depth_extent = MeshGeometry.depth_extent(builder.solid) + 2 }, StageGpu)
end

-- The changing part, rebuilt when the map's live rooms change.
function StageGpu:dress(art)
    if self.dressed == art then return end
    if self.dressing then self.dressing:release() end
    local vertices = self.builder:dressing(art)
    self.dressing = #vertices > 0
        and love.graphics.newMesh(WorldMeshGpu.vertex_format(true), vertices, "triangles", "static") or nil
    self.dressed = art
end

function StageGpu:draw(projection, scheme, shades)
    local key = tostring(scheme) .. "|" .. table.concat(shades, ",")
    if not self.images[key] then
        self.images[key] = TerrainArtGpu.atlas_image(self.atlas, scheme, shades, function(slot) return self.classes[slot] end)
    end
    self.solid:setTexture(self.images[key])
    self.program:draw(self.solid, projection, { x = 0, y = 0, z = 0 }, "less")
    if self.dressing then
        self.dressing:setTexture(self.images[key])
        self.program:draw(self.dressing, projection, { x = 0, y = 0, z = 0 }, "less")
    end
    if self.water then
        local colors = StatusPalette.colors(scheme:class_ramp(self.map, "water"), shades)
        local ramp = {}
        for number = 0, 3 do ramp[number + 1] = StatusPalette.resolve(colors, number) end
        self.water:draw(projection, ramp, love.timer.getTime())
    end
end

function StageGpu:release()
    self.solid:release()
    if self.dressing then self.dressing:release() end
    self.program:release()
    if self.water then self.water:release() end
    for _, image in pairs(self.images) do image:release() end
end

return StageGpu
