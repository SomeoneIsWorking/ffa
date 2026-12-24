local Projection = require("love.render.projection")
local SpriteGeometry = require("love.render.sprite_geometry")
local SunShadow = require("love.render.sun_shadow")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local SpriteGpu = {}
SpriteGpu.__index = SpriteGpu

local function drop(entry)
    if entry.mesh then entry.mesh:release() end
    if entry.outline then entry.outline:release() end
end

function SpriteGpu.new()
    return setmetatable({ program = WorldMeshGpu.new(), entries = {}, frame = 0 }, SpriteGpu)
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
        -- The outline has no colours of the pose's own, so it outlives a change of them.
        local outline = entry and entry.pose == pose and entry.outline or nil
        if outline then entry.outline = nil end
        if entry then drop(entry) end
        entry = { pose = pose, colors = colors, mesh = mesh, outline = outline }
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

-- The outline of what was drawn this frame shows through whatever stands well before it: NEAR units toward the camera, so
-- grass round the feet does not count.
local NEAR = 0.8
function SpriteGpu:draw_behind(actor, anchor, projection)
    local entry, toward = self.entries[actor], projection.toward
    if not (entry and entry.mesh) then return end
    if not entry.outline then
        entry.outline = love.graphics.newMesh(WorldMeshGpu.vertex_format(), SpriteGeometry.outline(entry.pose), "triangles", "static")
    end
    self.program:draw(entry.outline, projection, { x = anchor.x + toward[1] * NEAR, y = anchor.y + toward[2] * NEAR, z = anchor.z + toward[3] * NEAR },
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
    self.program:release()
    if self.sunlit then self.sunlit:release() end
end

return SpriteGpu
