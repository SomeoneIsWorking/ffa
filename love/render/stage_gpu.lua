-- The GPU side of a hand-designed stage: its chunks, built as the camera nears them and dropped once it is
-- far off, in FFA's pictures and with moving water.
local Kit = require("love.render.kit")
local StageArt = require("love.render.stage_art")
local StageFelling = require("love.render.stage_felling")
local StageGeometry = require("love.render.stage_geometry")
local StageWater = require("love.render.stage_water")
local StatusPalette = require("love.render.status_palette")
local TerrainArtGpu = require("love.render.terrain_art_gpu")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local StageGpu = {}
StageGpu.__index = StageGpu

-- Distances from the frame's middle in half frames: a chunk in the frame is built before it is drawn, one
-- nearer than AHEAD in the spare time of each frame, one farther than DROPPED is let go.
local FRAME, AHEAD, DROPPED = 1.05, 2.4, 6
local SPARE_SECONDS = 0.003
-- What stands on the ground reaches this far above it.
local STANDING = 5
-- World units of depth the frame's own height adds to the stage's.
local FRAME_DEPTH = 40

-- `outdoor` is the overworld's art, whose pictures every outdoor place is built of.
function StageGpu.new(stage, art, outdoor)
    local pictures = StageArt.of(stage, art, outdoor)
    local field = StageGeometry.field(stage, pictures)
    return setmetatable({ map = stage.map, indoors = stage.indoors, kit = stage.kit, colours = stage.kit and Kit.colours(stage), field = field, atlas = field.atlas, images = {},
        chunks = stage.kit and { Kit.chunk(field) } or StageGeometry.chunks(field),
        program = WorldMeshGpu.new(true, true), water = StageWater.new(stage.kit and outdoor or pictures),
        depth_extent = 2 * (field.highest - field.block_bottom) + FRAME_DEPTH }, StageGpu)
end

function StageGpu:classes(sheet)
    if self.kit then return self.colours end
    local classes = {}
    for id = 0, self.atlas.base_slot - 1 do classes[id] = sheet.colours[id] end
    if self.indoors then for id, palette in pairs(Kit.swatches({})) do classes[id] = palette end end
    for id, slot in pairs(self.atlas.cutout_slots) do classes[slot] = sheet.colours[id] end
    for id, slot in pairs(self.atlas.light_slots) do classes[slot] = sheet.colours[id] end
    return classes
end

function StageGpu:image(sheet, scheme, shades)
    local key = table.concat({ sheet.name, tostring(scheme), table.concat(shades, ",") }, "|")
    if not self.images[key] then
        local classes = self:classes(sheet)
        self.images[key] = TerrainArtGpu.atlas_image(self.atlas, scheme, shades, function(slot) return classes[slot] end)
    end
    return self.images[key]
end

-- The map's live rooms, whose changes the chunks show.
function StageGpu:dress(art)
    self.art = art
end

function StageGpu:dress_chunk(chunk)
    if chunk.dressed == self.art then return end
    local key = chunk:dressing_key(self.art)
    if key ~= chunk.dressing_name then
        if chunk.plant_mesh then chunk.plant_mesh:release() end
        local vertices = chunk:dressing(self.art)
        chunk.plant_mesh = #vertices > 0
            and love.graphics.newMesh(WorldMeshGpu.vertex_format(true), vertices, "triangles", "static") or nil
        chunk.dressing_name = key
    end
    chunk.dressed = self.art
end

local function build(chunk, pause, art)
    if chunk.kit then
        Kit.build(chunk, art, pause)
        chunk.kit_key = Kit.key(chunk, art)
    else StageGeometry.build(chunk, pause) end
    chunk.water = StageWater.mesh(StageWater.vertices(chunk, pause))
    chunk.mesh = #chunk.solid > 0
        and love.graphics.newMesh(WorldMeshGpu.vertex_format(true), chunk.solid, "triangles", "static") or nil
    chunk.solid, chunk.water_tops, chunk.water_falls, chunk.pools_wet = nil, nil, nil, nil
    chunk.built = true
end

local function drop(chunk)
    for _, name in ipairs({ "mesh", "water", "plant_mesh" }) do
        if chunk[name] then chunk[name]:release() end
        chunk[name] = nil
    end
    chunk.built, chunk.dressed, chunk.dressing_name = nil, nil, nil
end

-- Which vines grow here: FFA's own or the twining ones. What is built grows anew when that changes.
function StageGpu:grow(ffa_vines)
    if (self.field.ffa_vines or false) == ffa_vines then return end
    self.field.ffa_vines, self.work = ffa_vines, nil
    for _, chunk in ipairs(self.chunks) do drop(chunk) end
end

-- How far a chunk is from the frame's middle, in half frames.
local function distance(chunk, projection)
    local across, up = projection.matrix[1], projection.matrix[2]
    -- The least and the most of a clip axis over the chunk's box, whichever way the camera leans.
    local function reach(row)
        local least, most = row[4], row[4]
        for axis, ends in ipairs({ { chunk.x0, chunk.x1 }, { chunk.low, chunk.high + STANDING }, { chunk.z0, chunk.z1 } }) do
            local a, b = row[axis] * ends[1], row[axis] * ends[2]
            least, most = least + math.min(a, b), most + math.max(a, b)
        end
        return least, most
    end
    local left, right = reach(across)
    local bottom, top = reach(up)
    return math.max(left, -right, bottom, -top)
end

-- Builds one more chunk's worth of what the camera nears, a little each frame.
function StageGpu:work_ahead(ahead)
    local finish = love.timer.getTime() + SPARE_SECONDS
    while love.timer.getTime() < finish do
        if not self.work then
            local nearest
            for _, near in ipairs(ahead) do
                if not near.chunk.built and (not nearest or near.distance < nearest.distance) then nearest = near end
            end
            if not nearest then return end
            local chunk = nearest.chunk
            self.work = { chunk = chunk, thread = coroutine.create(function() build(chunk, coroutine.yield, self.art) end) }
        end
        while self.work and love.timer.getTime() < finish do
            local ok, problem = coroutine.resume(self.work.thread)
            assert(ok, problem)
            if coroutine.status(self.work.thread) == "dead" then self.work = nil end
        end
    end
end

-- `copies` are the shifts at which the land shows a second time, over the edge of the round overworld.
function StageGpu:draw(projection, scheme, shades, copies)
    local views, ahead = { { projection = projection, chunks = {} } }, {}
    for _, shift in ipairs(copies or {}) do views[#views + 1] = { projection = projection:moved(shift), chunks = {} } end
    for _, chunk in ipairs(self.chunks) do
        local away = math.huge
        for _, view in ipairs(views) do
            local off = distance(chunk, view.projection)
            if off <= FRAME then view.chunks[#view.chunks + 1] = chunk end
            away = math.min(away, off)
        end
        if away > FRAME and away <= AHEAD then
            ahead[#ahead + 1] = { chunk = chunk, distance = away }
        elseif away > DROPPED and chunk.built then
            drop(chunk)
        end
    end
    for _, view in ipairs(views) do self:draw_view(view, scheme, shades) end
    self:work_ahead(ahead)
end

-- The trees and leaves falling now (love/game/tree_felling.lua).
function StageGpu:fell(trees) self.trees = trees end

function StageGpu:draw_falling(chunk, image, projection)
    for _, tree in ipairs(self.trees or {}) do
        local plant = tree.map == self.map and not chunk.kit and StageFelling.plant(chunk, tree)
        if plant then
            local function draw(vertices, seen)
                if #vertices == 0 then return end
                local mesh = love.graphics.newMesh(WorldMeshGpu.vertex_format(true), vertices, "triangles", "stream")
                mesh:setTexture(image)
                self.program:draw(mesh, seen, { x = 0, y = 0, z = 0 }, "less")
                mesh:release()
            end
            if not tree.vertices then
                tree.vertices = {}
                chunk:plant(plant, tree.vertices)
                chunk:stand_on(tree.vertices, 1, plant.x + 0.5, plant.z + 0.5)
            end
            if tree.kind == "leaves" then
                draw(StageFelling.leaves(tree.vertices, tree, plant), projection)
                draw(StageFelling.shreds(chunk, tree, plant), projection)
            else
                draw(tree.vertices, StageFelling.projection(projection, tree, plant))
                draw(StageFelling.litter(chunk, tree, plant), projection)
            end
        end
    end
end

function StageGpu:draw_view(view, scheme, shades)
    local projection, waters = view.projection, {}
    for _, chunk in ipairs(view.chunks) do
        if self.work and self.work.chunk == chunk then self.work = nil end
        -- A dungeon room is built of its live tiles and built anew when one of them changes.
        if chunk.kit and chunk.built and chunk.kit_key ~= Kit.key(chunk, self.art) then drop(chunk) end
        if not chunk.built then build(chunk, nil, self.art) end
        if not chunk.kit then self:dress_chunk(chunk) end
        local image = self:image(chunk.sheet, scheme, shades)
        for _, name in ipairs({ "mesh", "plant_mesh" }) do
            if chunk[name] then
                chunk[name]:setTexture(image)
                self.program:draw(chunk[name], projection, { x = 0, y = 0, z = 0 }, "less")
            end
        end
        self:draw_falling(chunk, image, projection)
        waters[#waters + 1] = chunk.water
    end
    if #waters > 0 then
        local class = self.kit and self.kit.colours.water or self.field.stage.gloom and "sump" or "water"
        local colors = StatusPalette.colors(scheme:class_ramp(self.map, class), shades)
        local ramp = {}
        for number = 0, 3 do ramp[number + 1] = StatusPalette.resolve(colors, number) end
        self.water:draw(waters, projection, ramp, love.timer.getTime())
    end
end

function StageGpu:release()
    for _, chunk in ipairs(self.chunks) do drop(chunk) end
    self.program:release()
    self.water:release()
    for _, image in pairs(self.images) do image:release() end
end

return StageGpu
