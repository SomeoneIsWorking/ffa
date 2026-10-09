-- The static world of one map: terrain painted with FFA's pixels, the diorama base, and the props.
-- Without ROM art (tests) the terrain and props draw their untextured presentation.
local TerrainGeometry = require("love.render.terrain_geometry")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local TerrainArtGpu = require("love.render.terrain_art_gpu")
local PropGeometry = require("love.render.prop_geometry")
local PropPaint = require("love.render.prop_paint")
local MeshGeometry = require("love.render.mesh_geometry")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local StaticSceneGpu = {}
StaticSceneGpu.__index = StaticSceneGpu

local function mesh_of(vertices)
    if #vertices == 0 then return nil end
    return love.graphics.newMesh(WorldMeshGpu.vertex_format(), vertices, "triangles", "static")
end

-- `with_base` raises the diorama base under the world's open edges. The art's depth extent gains two
-- units of headroom for props standing above the terrain.
function StaticSceneGpu.new(world, props, art, with_base)
    local terrain = TerrainGeometry.build(world, art == nil)
    local base_level = with_base and TerrainGeometry.base_level(world) or nil
    local art_geometry = art and TerrainArtGeometry.build(world, art, TerrainGeometry.surfaces(world, base_level))
    local scene = setmetatable({ props = props, art = art, terrain_mesh = mesh_of(terrain.vertices),
        program = WorldMeshGpu.new(), art_gpu = art_geometry and TerrainArtGpu.new(art_geometry),
        prop_meshes = {}, base_level = base_level }, StaticSceneGpu)
    local untextured_props = PropGeometry.build(props)
    if not art then scene.untextured_props = mesh_of(untextured_props.vertices) end
    if art_geometry then
        scene.depth_extent = MeshGeometry.depth_extent(art_geometry.tops, art_geometry.sides) + 2
    else
        scene.depth_extent = MeshGeometry.depth_extent(terrain.vertices, untextured_props.vertices)
    end
    scene.face_count = terrain.face_count + untextured_props.face_count
        + (art_geometry and art_geometry.face_count or 0)
    return scene
end

-- Props are coloured on the CPU, so one mesh per scheme and shade table.
function StaticSceneGpu:_props_for(scheme, shades)
    local key = tostring(scheme) .. "|" .. table.concat(shades, ",")
    local mesh = self.prop_meshes[key]
    if mesh == nil then
        mesh = mesh_of(PropGeometry.build(self.props, PropPaint.new(self.art, scheme, shades)).vertices) or false
        self.prop_meshes[key] = mesh
    end
    return mesh or nil
end

-- `scheme` is the active love/render/colour_scheme; `shades` the BG surface's shade table.
function StaticSceneGpu:draw(projection, scheme, shades)
    local origin = { x = 0, y = 0, z = 0 }
    if self.art_gpu then
        self.art_gpu:draw(projection, scheme, shades)
        local props = self:_props_for(scheme, shades)
        if props then self.program:draw(props, projection, origin, "less") end
    elseif self.untextured_props then
        self.program:draw(self.untextured_props, projection, origin, "less")
    end
    if self.terrain_mesh then self.program:draw(self.terrain_mesh, projection, origin, "less") end
end

function StaticSceneGpu:release()
    if self.art_gpu then self.art_gpu:release() end
    if self.terrain_mesh then self.terrain_mesh:release() end
    if self.untextured_props then self.untextured_props:release() end
    for _, mesh in pairs(self.prop_meshes) do
        if mesh then mesh:release() end
    end
    self.program:release()
end

return StaticSceneGpu
