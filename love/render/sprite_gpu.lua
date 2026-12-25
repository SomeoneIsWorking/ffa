local Projection = require("love.render.projection")
local SpriteGeometry = require("love.render.sprite_geometry")
local SunShadow = require("love.render.sun_shadow")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local SpriteGpu = {}
SpriteGpu.__index = SpriteGpu

local function drop(entry)
    if entry.mesh then entry.mesh:release() end
end

function SpriteGpu.new()
    return setmetatable({ program = WorldMeshGpu.new(), entries = {}, frame = 0,
        -- A pose's outline has no colours of its own and is the same for all who strike it.
        outlines = setmetatable({}, { __mode = "k" }) }, SpriteGpu)
end

function SpriteGpu:begin_frame()
    self.frame = self.frame + 1
end

-- `colors` is part of the cache key: the Dark register changes the actor's pixels without changing
-- its pose, and the decoded shade tables are interned, so identity is the transition.
local function entry_for(self, actor, pose, colors)
    local entry = self.entries[actor]
    if not entry or entry.pose ~= pose or entry.colors ~= colors then
        local vertices = SpriteGeometry.build(pose, colors)
        local mesh = #vertices > 0
            and love.graphics.newMesh(WorldMeshGpu.vertex_format(), vertices, "triangles", "static") or nil
        if entry then drop(entry) end
        entry = { pose = pose, colors = colors, mesh = mesh }
        self.entries[actor] = entry
    end
    entry.seen = self.frame
    return entry
end

-- The figure as the sun sees it, for the map of the shadows (love/render/sun_shadow.lua).
local HERE = { x = 0, y = 0, z = 0 }
function SpriteGpu:cast(figure, light, matrix)
    local entry = entry_for(self, figure.item, figure.pose, figure.colors)
    if entry.mesh then
        local turned = SunShadow.figure(light, matrix, figure.anchor, figure.foot, Projection.UPRIGHT)
        self.program:draw(entry.mesh, { matrix = turned }, HERE, "less")
    end
end

-- Figures are lit by `sun` from here on, or evenly without one.
function SpriteGpu:under(sun)
    if sun and not self.sunlit then self.sunlit = WorldMeshGpu.new(false, false, true) end
    if sun then self.sunlit:light(sun) end
    self.lit = sun and self.sunlit or nil
end

function SpriteGpu:draw(actor, pose, anchor, projection, colors)
    if not pose then return end
    local entry = entry_for(self, actor, pose, colors)
    if entry.mesh then (self.lit or self.program):draw(entry.mesh, projection, anchor, "lequal") end
end

-- A figure's outline shows through whatever stands well before it: NEAR units toward the camera, so
-- grass round the feet does not count.
local NEAR = 0.5
function SpriteGpu:draw_behind(actor, pose, anchor, projection, colors)
    local entry, toward = entry_for(self, actor, pose, colors), projection.toward
    if not entry.mesh then return end
    local outline = self.outlines[entry.pose]
    if not outline then
        outline = love.graphics.newMesh(WorldMeshGpu.vertex_format(), SpriteGeometry.outline(entry.pose), "triangles", "static")
        self.outlines[entry.pose] = outline
    end
    self.program:draw(outline, projection, { x = anchor.x + toward[1] * NEAR, y = anchor.y + toward[2] * NEAR, z = anchor.z + toward[3] * NEAR },
        "greater", false)
end

function SpriteGpu:end_frame()
    for actor, entry in pairs(self.entries) do
        if entry.seen ~= self.frame then
            drop(entry)
            self.entries[actor] = nil
        end
    end
end

function SpriteGpu:release()
    for actor, entry in pairs(self.entries) do
        drop(entry)
        self.entries[actor] = nil
    end
    self.outlines = setmetatable({}, { __mode = "k" })
end

return SpriteGpu
