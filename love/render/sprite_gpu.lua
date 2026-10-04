local SpriteGeometry = require("love.render.sprite_geometry")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local SpriteGpu = {}
SpriteGpu.__index = SpriteGpu

function SpriteGpu.new()
    return setmetatable({ program = WorldMeshGpu.new(), entries = {}, frame = 0 }, SpriteGpu)
end

function SpriteGpu:begin_frame()
    self.frame = self.frame + 1
end

-- `colors` is part of the cache key: the Dark register changes the actor's pixels without changing
-- its pose, and the decoded shade tables are interned, so identity is the transition.
function SpriteGpu:draw(actor, pose, anchor, projection, kind, colors)
    if not pose then return end
    local entry = self.entries[actor]
    if not entry or entry.pose ~= pose or entry.kind ~= kind or entry.colors ~= colors then
        local vertices = SpriteGeometry.build(pose, kind, colors)
        local mesh = #vertices > 0
            and love.graphics.newMesh(WorldMeshGpu.vertex_format(), vertices, "triangles", "static") or nil
        if entry and entry.mesh then entry.mesh:release() end
        entry = { pose = pose, kind = kind, colors = colors, mesh = mesh }
        self.entries[actor] = entry
    end
    entry.seen = self.frame
    if entry.mesh then self.program:draw(entry.mesh, projection, anchor, "lequal") end
end

function SpriteGpu:end_frame()
    for actor, entry in pairs(self.entries) do
        if entry.seen ~= self.frame then
            if entry.mesh then entry.mesh:release() end
            self.entries[actor] = nil
        end
    end
end

function SpriteGpu:release()
    for actor, entry in pairs(self.entries) do
        if entry.mesh then entry.mesh:release() end
        self.entries[actor] = nil
    end
    self.program:release()
end

return SpriteGpu
