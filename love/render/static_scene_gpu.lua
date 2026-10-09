-- The static world of one map: terrain painted with FFA's pixels, the diorama base, the props and the
-- trees standing where AoM has them. Without ROM art (tests) the terrain and props draw their
-- untextured presentation.
local TerrainGeometry = require("love.render.terrain_geometry")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local TerrainArtGpu = require("love.render.terrain_art_gpu")
local PropGeometry = require("love.render.prop_geometry")
local PropPaint = require("love.render.prop_paint")
local MeshGeometry = require("love.render.mesh_geometry")
local PictureClasses = require("love.render.picture_classes")
local SurfaceModels = require("love.render.surface_models")
local TerrainPictures = require("love.render.terrain_pictures")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local StaticSceneGpu = {}
StaticSceneGpu.__index = StaticSceneGpu

local function mesh_of(vertices)
    if #vertices == 0 then return nil end
    return love.graphics.newMesh(WorldMeshGpu.vertex_format(), vertices, "triangles", "static")
end

-- `with_base` raises the diorama base under the world's open edges; `tree` is the parsed voxel tree
-- (love/render/surface_models.lua). The art's depth extent gains two units of headroom for props and
-- models standing above the terrain.
function StaticSceneGpu.new(world, props, art, with_base, tree)
    local terrain = TerrainGeometry.build(world, art == nil)
    local bases = with_base and TerrainGeometry.base_levels(world) or nil
    local classes = art and PictureClasses.of(world, art)
    local faces = art and PictureClasses.faces(world, art, classes)
    local grounds = art and PictureClasses.grounds(world, art, classes)
    local art_geometry = art and TerrainArtGeometry.build(world, art, TerrainGeometry.surfaces(world, bases),
        TerrainPictures.new(world, art, classes, faces, grounds, PictureClasses.climb(world, art, faces, grounds)))
    local scene = setmetatable({ props = props, art = art, classes = classes, terrain_mesh = mesh_of(terrain.vertices),
        program = WorldMeshGpu.new(), art_gpu = art_geometry and TerrainArtGpu.new(art_geometry, classes),
        prop_meshes = {}, model_groups = art and SurfaceModels.groups(world, tree) or {} }, StaticSceneGpu)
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

-- Props and models are coloured on the CPU, so one mesh per scheme and shade table.
function StaticSceneGpu:_meshes_for(scheme, shades)
    local key = tostring(scheme) .. "|" .. table.concat(shades, ",")
    local meshes = self.prop_meshes[key]
    if meshes == nil then
        local paint = PropPaint.new(self.art, scheme, shades, self.classes)
        meshes = { props = mesh_of(PropGeometry.build(self.props, paint).vertices), models = {} }
        for index, group in ipairs(self.model_groups) do
            meshes.models[index] = mesh_of(PropGeometry.build({ group.entry }, paint).vertices)
        end
        self.prop_meshes[key] = meshes
    end
    return meshes
end

-- A model's cell is drawn when its base lands within MODEL_MARGIN units of the frame.
local MODEL_MARGIN = 3

function StaticSceneGpu:_draw_models(meshes, projection)
    local margin = MODEL_MARGIN * projection.scale
    for index, group in ipairs(self.model_groups) do
        local mesh = meshes.models[index]
        for _, origin in ipairs(group.origins) do
            local x, y = projection:screen(origin)
            if x > -margin and x < projection.width + margin and y > -margin and y < projection.height + margin then
                self.program:draw(mesh, projection, origin, "less")
            end
        end
    end
end

-- `scheme` is the active love/render/colour_scheme; `shades` the BG surface's shade table.
function StaticSceneGpu:draw(projection, scheme, shades)
    local origin = { x = 0, y = 0, z = 0 }
    if self.art_gpu then
        self.art_gpu:draw(projection, scheme, shades)
        local meshes = self:_meshes_for(scheme, shades)
        if meshes.props then self.program:draw(meshes.props, projection, origin, "less") end
        self:_draw_models(meshes, projection)
    elseif self.untextured_props then
        self.program:draw(self.untextured_props, projection, origin, "less")
    end
    if self.terrain_mesh then self.program:draw(self.terrain_mesh, projection, origin, "less") end
end

function StaticSceneGpu:release()
    if self.art_gpu then self.art_gpu:release() end
    if self.terrain_mesh then self.terrain_mesh:release() end
    if self.untextured_props then self.untextured_props:release() end
    for _, meshes in pairs(self.prop_meshes) do
        if meshes.props then meshes.props:release() end
        for _, mesh in pairs(meshes.models) do mesh:release() end
    end
    self.program:release()
end

return StaticSceneGpu
