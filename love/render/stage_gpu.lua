-- The GPU side of a hand-designed stage: its chunks, built as the camera nears them and dropped once it is
-- far off, in FFA's pictures and with moving water.
local Kit = require("love.render.kit")
local Projection = require("love.render.projection")
local StageArt = require("love.render.stage_art")
local StageCurtains = require("love.render.stage_curtains")
local StageFelling = require("love.render.stage_felling")
local StageFire = require("love.render.stage_fire")
local StageGeometry = require("love.render.stage_geometry")
local StageHearthFire = require("love.render.stage_hearth_fire")
local StageWater = require("love.render.stage_water")
local SunShadow = require("love.render.sun_shadow")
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
local HERE = { x = 0, y = 0, z = 0 }

-- `outdoor` is the overworld's art, whose pictures every outdoor place is built of.
function StageGpu.new(stage, art, outdoor)
    local pictures = StageArt.of(stage, art, outdoor)
    local field = StageGeometry.field(stage, pictures)
    return setmetatable({ map = stage.map, indoors = stage.indoors, kit = stage.kit, colours = stage.kit and Kit.colours(stage), field = field, atlas = field.atlas, images = {},
        chunks = stage.kit and { Kit.chunk(field) } or StageGeometry.chunks(field),
        program = WorldMeshGpu.new(true, true, true), caster = WorldMeshGpu.new(true, true), plain = WorldMeshGpu.new(), water = StageWater.new(stage.kit and outdoor or pictures), fire = StageFire.new(), hearth = StageHearthFire.new(),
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

local function cells_of(chunk)
    if not chunk.kit then return chunk.cells end
    local cells = {}
    for z = chunk.z0, chunk.z1 - 1 do
        for x = chunk.x0, chunk.x1 - 1 do cells[#cells + 1] = { x = x, z = z } end
    end
    return cells
end

local function build(chunk, pause, art)
    if chunk.kit then
        Kit.build(chunk, art, pause)
        chunk.kit_key = Kit.key(chunk, art)
    else StageGeometry.build(chunk, pause) end
    chunk.water = StageWater.mesh(StageWater.vertices(chunk, pause))
    chunk.fire, chunk.hearth = StageFire.mesh(chunk.flames), StageHearthFire.mesh(chunk.hearths)
    chunk.mesh = #chunk.solid > 0
        and love.graphics.newMesh(WorldMeshGpu.vertex_format(true), chunk.solid, "triangles", "static") or nil
    local curtains = StageCurtains.vertices(chunk, cells_of(chunk), chunk.block_bottom, pause)
    chunk.curtains = #curtains > 0 and love.graphics.newMesh(WorldMeshGpu.vertex_format(), curtains, "triangles", "static") or nil
    chunk.solid, chunk.water_tops, chunk.water_falls, chunk.pools_wet, chunk.flames, chunk.hearths = nil, nil, nil, nil, nil, nil
    chunk.built = true
end

local function drop(chunk)
    for _, name in ipairs({ "mesh", "water", "fire", "hearth", "plant_mesh", "curtains" }) do
        if chunk[name] then chunk[name]:release() end
        chunk[name] = nil
    end
    chunk.built, chunk.dressed, chunk.dressing_name = nil, nil, nil
end

-- The player's choices of how things look: FFA's own vines or the twining ones, drawn fires or burning ones, which Mana Tree. What is built is
-- built anew when one changes.
function StageGpu:choose(ffa_vines, drawn_fire, mana_tree)
    local field = self.field
    if (field.ffa_vines or false) == ffa_vines and (field.drawn_fire or false) == drawn_fire
        and (field.mana_tree or "ffa") == mana_tree then return end
    field.ffa_vines, field.drawn_fire, field.mana_tree, self.work = ffa_vines, drawn_fire, mana_tree, nil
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

-- What a chunk needs before it is drawn or casts a shadow.
function StageGpu:ready(chunk)
    if self.work and self.work.chunk == chunk then self.work = nil end
    -- A dungeon room is built of its live tiles and built anew when one of them changes.
    if chunk.kit and chunk.built and chunk.kit_key ~= Kit.key(chunk, self.art) then drop(chunk) end
    if not chunk.built then build(chunk, nil, self.art) end
    if not chunk.kit then self:dress_chunk(chunk) end
end

-- All a chunk may fill, where it lies in a view.
local function box_of(chunk, shift)
    return { x0 = chunk.x0 + shift.x, x1 = chunk.x1 + shift.x, z0 = chunk.z0 + shift.z, z1 = chunk.z1 + shift.z,
        low = chunk.low + shift.y, high = chunk.high + shift.y + STANDING }
end

-- What of the stage this frame shows, before any of it is drawn. `copies` are the shifts at which the land shows a second time, over
-- the edge of the round overworld. What shows is added to `footprints`, under `light` (love/render/sun_shadow.lua).
function StageGpu:look(projection, copies, light, footprints)
    self.views = { { projection = projection, shift = { x = 0, y = 0, z = 0 }, chunks = {} } }
    for _, shift in ipairs(copies or {}) do
        self.views[#self.views + 1] = { projection = projection:moved(shift), shift = shift, chunks = {} }
    end
    self.ahead = {}
    for _, chunk in ipairs(self.chunks) do
        local away = math.huge
        for _, view in ipairs(self.views) do
            local off = distance(chunk, view.projection)
            if off <= FRAME then
                view.chunks[#view.chunks + 1] = chunk
                footprints[#footprints + 1] = SunShadow.footprint(light, projection, box_of(chunk, view.shift))
            end
            away = math.min(away, off)
        end
        if away > FRAME and away <= AHEAD then
            self.ahead[#self.ahead + 1] = { chunk = chunk, distance = away }
        elseif away > DROPPED and chunk.built then
            drop(chunk)
        end
    end
end

-- Draws all whose shadow can fall in the frame, as the sun sees it.
function StageGpu:cast(sun_view, scheme, shades)
    for _, view in ipairs(self.views) do
        local seen = Projection.moved(sun_view, view.shift)
        for _, chunk in ipairs(self.chunks) do
            if SunShadow.reaches(sun_view.light, box_of(chunk, view.shift), sun_view.footprints) then
                self:ready(chunk)
                self:draw_chunk(chunk, self:image(chunk.sheet, scheme, shades), seen, self.caster)
                if chunk.curtains then self.plain:draw(chunk.curtains, seen, HERE, "less") end
            end
        end
    end
end

-- Draws what `look` found, lit by `sun`.
function StageGpu:draw(scheme, shades, sun)
    for _, view in ipairs(self.views) do self:draw_view(view, scheme, shades, sun) end
    self:work_ahead(self.ahead)
end

-- The trees and leaves falling now (love/game/tree_felling.lua).
function StageGpu:fell(trees) self.trees = trees end

function StageGpu:draw_falling(chunk, image, projection, program)
    for _, tree in ipairs(self.trees or {}) do
        local plant = tree.map == self.map and not chunk.kit and StageFelling.plant(chunk, tree)
        if plant then
            local function draw(vertices, seen)
                if #vertices == 0 then return end
                local mesh = love.graphics.newMesh(WorldMeshGpu.vertex_format(true), vertices, "triangles", "stream")
                mesh:setTexture(image)
                program:draw(mesh, seen, HERE, "less")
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

-- A chunk's solid things, seen by the camera or by the sun.
function StageGpu:draw_chunk(chunk, image, projection, program)
    for _, name in ipairs({ "mesh", "plant_mesh" }) do
        if chunk[name] then
            chunk[name]:setTexture(image)
            program:draw(chunk[name], projection, HERE, "less")
        end
    end
    self:draw_falling(chunk, image, projection, program)
end

-- A class's four colours through the scene's shade table.
function StageGpu:ramp(scheme, class, shades)
    local colors, ramp = StatusPalette.colors(scheme:class_ramp(self.map, class), shades), {}
    for number = 0, 3 do ramp[number + 1] = StatusPalette.resolve(colors, number) end
    return ramp
end

function StageGpu:draw_view(view, scheme, shades, sun)
    local projection, waters, fires, hearths = view.projection, {}, {}, {}
    local sun_matrix = Projection.moved(sun, view.shift).matrix
    self.program:light(sun, sun_matrix)
    for _, chunk in ipairs(view.chunks) do
        self:ready(chunk)
        self:draw_chunk(chunk, self:image(chunk.sheet, scheme, shades), projection, self.program)
        waters[#waters + 1], fires[#fires + 1], hearths[#hearths + 1] = chunk.water, chunk.fire, chunk.hearth
    end
    if #waters > 0 then
        local class = self.kit and self.kit.colours.water or self.field.stage.gloom and "sump" or "water"
        self.water:draw(waters, projection, self:ramp(scheme, class, shades), love.timer.getTime(), sun, sun_matrix)
    end
    if #fires + #hearths > 0 then
        local class = self.kit and self.kit.colours.fire or "fire"
        local ramp, now = self:ramp(scheme, class, shades), love.timer.getTime()
        if #hearths > 0 then self.hearth:draw(hearths, projection, ramp, now, scheme.mode == "gb") end
        if #fires > 0 then self.fire:draw(fires, projection, ramp, now, scheme.mode == "gb") end
    end
end

function StageGpu:release()
    for _, chunk in ipairs(self.chunks) do drop(chunk) end
    for _, name in ipairs({ "program", "caster", "plain" }) do self[name]:release() end
    self.water:release()
    self.fire:release()
    self.hearth:release()
    for _, image in pairs(self.images) do image:release() end
end

return StageGpu
