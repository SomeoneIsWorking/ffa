-- The GPU side of a hand-designed stage: its chunks, which love/render/stage_workshop.lua builds as the camera nears them, and which
-- are dropped once it is far off, in FFA's pictures and with moving water.
local Kit = require("love.render.kit")
local Projection = require("love.render.projection")
local StageBuild = require("love.render.stage_build")
local StageFelling = require("love.render.stage_felling")
local StageFire = require("love.render.stage_fire")
local StageHearthFire = require("love.render.stage_hearth_fire")
local StageWater = require("love.render.stage_water")
local StageWorkshop = require("love.render.stage_workshop")
local SunShadow = require("love.render.sun_shadow")
local StatusPalette = require("love.render.status_palette")
local TerrainArtGpu = require("love.render.terrain_art_gpu")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local StageGpu = {}
StageGpu.__index = StageGpu

-- Distances from the frame's middle in half frames: a chunk in the frame is needed at once, one nearer than AHEAD is built when
-- nothing else is asked for, one farther than DROPPED is let go.
local FRAME, AHEAD, DROPPED = 1.05, 2.4, 6
-- What stands on the ground reaches this far above it.
local STANDING = 5
-- World units of depth the frame's own height adds to the stage's.
local FRAME_DEPTH = 40
local HERE = { x = 0, y = 0, z = 0 }
local FORMATS -- by part of a chunk
local function formats()
    FORMATS = FORMATS or { mesh = WorldMeshGpu.vertex_format(true), plant_mesh = WorldMeshGpu.vertex_format(true), curtains = WorldMeshGpu.vertex_format(),
    water = StageWater.FORMAT, fire = StageFire.FORMAT, hearth = StageHearthFire.FORMAT }
    return FORMATS
end
-- The pictures of the places, which many rooms share: by what they show and in which colours.
local images = {}

function StageGpu.new(stage, art, outdoor)
    local field, chunks, pictures = StageBuild.open(stage, art, outdoor)
    return setmetatable({ map = stage.map, name = stage.name, indoors = stage.indoors, kit = stage.kit, colours = stage.kit and Kit.colours(stage), field = field,
        atlas = field.atlas, images = {}, choices = {}, chunks = chunks,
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
    -- One look at a time is shown; it changes with a setting or the Dark status.
    if self.scheme ~= scheme or self.shades ~= shades then self.scheme, self.shades, self.images = scheme, shades, {} end
    local key = sheet
    if not self.images[key] then
        local classes, names = self:classes(sheet), {}
        for slot, class in pairs(classes) do names[#names + 1] = slot .. "=" .. tostring(class) end
        table.sort(names)
        local shown = table.concat({ self.atlas.name, tostring(scheme), table.concat(shades, ","), table.concat(names, " ") }, "|")
        images[shown] = images[shown] or TerrainArtGpu.atlas_image(self.atlas, scheme, shades, function(slot) return classes[slot] end)
        self.images[key] = images[shown]
    end
    return self.images[key]
end

-- The map's live rooms, whose changes the chunks show.
function StageGpu:dress(art)
    self.art = art
end

local function drop(chunk)
    for part in pairs(formats()) do
        if chunk[part] then chunk[part]:release() end
        chunk[part] = nil
    end
    chunk.ground_key, chunk.plants_key, chunk.asked = nil, nil, nil
end

-- The player's choices of how things look (love/render/stage_build.lua). What is built is built anew when one changes.
function StageGpu:choose(choices)
    local now = self.choices
    if now.ffa_vines == choices.ffa_vines and now.drawn_fire == choices.drawn_fire and now.mana_tree == choices.mana_tree then return end
    self.choices = choices
    StageBuild.choose(self.field, choices)
    for _, chunk in ipairs(self.chunks) do drop(chunk) end
end

local function put(chunk, part, data)
    if chunk[part] then chunk[part]:release() end
    chunk[part] = data and love.graphics.newMesh(formats()[part], data, "triangles", "static") or nil
    if data then data:release() end
end

-- Whether a chunk shows what the running game does. If not, it is ordered; what it showed before stays till then.
function StageGpu:ready(chunk, early)
    if chunk.keyed ~= self.art then
        chunk.keyed = self.art
        chunk.ground_now, chunk.plants_now = StageBuild.keys(chunk, self.art)
    end
    local ground, plants = chunk.ground_now, chunk.plants_now
    if chunk.ground_key == ground and chunk.plants_key == plants then return true end
    local asked = chunk.asked
    if asked and asked.ground == ground and asked.plants == plants then return false end
    local order = { ground = ground, plants = plants }
    if StageWorkshop.ask({ map = self.map, name = self.name, chunk = chunk.number, choices = self.choices, ground = chunk.ground_key ~= ground and ground or nil,
        plants = chunk.plants_key ~= plants and plants or nil }, function(answer)
            -- It may have been let go or have changed again since.
            if chunk.asked ~= order then return end
            if answer.ground then
                for _, part in ipairs(StageBuild.GROUND) do put(chunk, part, answer.ground[part]) end
                for side, reach in pairs(answer.box) do chunk[side] = reach end
            end
            if answer.plants then put(chunk, "plant_mesh", answer.plants.plant_mesh) end
            chunk.ground_key, chunk.plants_key, chunk.asked = ground, plants, nil
        end, early) then chunk.asked = order end
    return false
end

-- Has all these chunks built; the second result is how many are not there yet at all.
function StageGpu:need(chunks)
    local missing
    repeat
        missing = 0
        local late = 0
        for _, chunk in ipairs(chunks) do
            if not self:ready(chunk) then
                late = late + 1
                if not chunk.ground_key then missing = missing + 1 end
            end
        end
        if late > 0 and StageWorkshop.patient then StageWorkshop.collect(true) end
    until late == 0 or not StageWorkshop.patient
    return missing
end

-- How far a chunk is from the frame's middle, in half frames.
local function distance(chunk, projection)
    -- The middle of the chunk's box and half its reach on both clip axes, whichever way the camera leans.
    local x, wide = (chunk.x0 + chunk.x1) / 2, (chunk.x1 - chunk.x0) / 2
    local y, tall = (chunk.low + chunk.high + STANDING) / 2, (chunk.high + STANDING - chunk.low) / 2
    local z, deep = (chunk.z0 + chunk.z1) / 2, (chunk.z1 - chunk.z0) / 2
    local across, up = projection.matrix[1], projection.matrix[2]
    local aside = math.abs(across[1] * x + across[2] * y + across[3] * z + across[4])
        - math.abs(across[1]) * wide - math.abs(across[2]) * tall - math.abs(across[3]) * deep
    local above = math.abs(up[1] * x + up[2] * y + up[3] * z + up[4]) - math.abs(up[1]) * wide - math.abs(up[2]) * tall - math.abs(up[3]) * deep
    return math.max(aside, above)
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
    local needed = {}
    for _, chunk in ipairs(self.chunks) do
        local away = math.huge
        for _, view in ipairs(self.views) do
            local off = distance(chunk, view.projection)
            if off <= FRAME then
                view.chunks[#view.chunks + 1], needed[#needed + 1] = chunk, chunk
                footprints[#footprints + 1] = SunShadow.footprint(light, projection, box_of(chunk, view.shift))
            end
            away = math.min(away, off)
        end
        if away > FRAME and away <= AHEAD then
            self.ahead[#self.ahead + 1] = { chunk = chunk, distance = away }
        elseif away > DROPPED and (chunk.ground_key or chunk.asked) then
            drop(chunk)
        end
    end
    table.sort(self.ahead, function(one, other) return one.distance < other.distance end)
    self.missing = self:need(needed)
end

-- Orders what the camera nears.
function StageGpu:work_ahead()
    for _, near in ipairs(self.ahead) do self:ready(near.chunk, true) end
end

-- Draws all whose shadow can fall in the frame, as the sun sees it.
function StageGpu:cast(sun_view, scheme, shades)
    for _, view in ipairs(self.views) do
        local seen, casting = Projection.moved(sun_view, view.shift), {}
        for _, chunk in ipairs(self.chunks) do
            if SunShadow.reaches(sun_view, chunk, view.shift, STANDING) then casting[#casting + 1] = chunk end
        end
        self.missing = self.missing + self:need(casting)
        self:draw_chunks(casting, seen, self.caster, scheme, shades)
        self.plain:begin(seen, HERE, "less")
        for _, chunk in ipairs(casting) do
            if chunk.curtains then love.graphics.draw(chunk.curtains) end
        end
        self.plain:finish()
    end
end

-- Draws what `look` found, lit by `sun`.
function StageGpu:draw(scheme, shades, sun)
    for _, view in ipairs(self.views) do self:draw_view(view, scheme, shades, sun) end
    self:work_ahead()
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

-- The solid things of chunks, seen by the camera or by the sun.
function StageGpu:draw_chunks(chunks, projection, program, scheme, shades)
    program:begin(projection, HERE, "less")
    for _, chunk in ipairs(chunks) do
        local image = self:image(chunk.sheet, scheme, shades)
        if chunk.mesh then
            chunk.mesh:setTexture(image)
            love.graphics.draw(chunk.mesh)
        end
        if chunk.plant_mesh then
            chunk.plant_mesh:setTexture(image)
            love.graphics.draw(chunk.plant_mesh)
        end
    end
    program:finish()
    if self.trees and self.trees[1] then
        for _, chunk in ipairs(chunks) do self:draw_falling(chunk, self:image(chunk.sheet, scheme, shades), projection, program) end
    end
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
    self:draw_chunks(view.chunks, projection, self.program, scheme, shades)
    for _, chunk in ipairs(view.chunks) do
        waters[#waters + 1], fires[#fires + 1], hearths[#hearths + 1] = chunk.water, chunk.fire, chunk.hearth
    end
    if #waters > 0 then
        local class = self.kit and self.kit.colours.water or self.field.stage.gloom and "sump" or "water"
        local ramp, now = self:ramp(scheme, class, shades), love.timer.getTime()
        if self.field.stage.lava then ramp, now = StageWater.molten(self:ramp(scheme, "lava", shades)), now * StageWater.LAVA_PACE end
        self.water:draw(waters, projection, ramp, now, sun, sun_matrix)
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
    self.water:release()
end

return StageGpu
