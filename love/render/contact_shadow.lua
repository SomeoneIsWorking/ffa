-- Outside hand-designed places, which have love/render/sun_shadow.lua: a soft oval under each standing actor, so a billboard
-- reads as resting on the diorama. It darkens the ground with the scene ramp's darkest shade at partial opacity; it never adds
-- a new hue.
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local ContactShadow = {}
ContactShadow.__index = ContactShadow

ContactShadow.RADIUS_X, ContactShadow.RADIUS_Z = 0.34, 0.2
ContactShadow.SEGMENTS = 16
ContactShadow.OPACITY = 0.38
-- Lifted off the ground so the oval never fights the floor for depth.
ContactShadow.LIFT = 1 / 64

-- Triangles of a fan: a solid centre fading to clear at the rim.
function ContactShadow.vertices(color)
    local vertices = {}
    local centre = { 0, 0, 0, color[1], color[2], color[3], ContactShadow.OPACITY }
    for segment = 0, ContactShadow.SEGMENTS - 1 do
        local function rim(index)
            local angle = 2 * math.pi * index / ContactShadow.SEGMENTS
            return { math.cos(angle) * ContactShadow.RADIUS_X, 0, math.sin(angle) * ContactShadow.RADIUS_Z,
                color[1], color[2], color[3], 0 }
        end
        vertices[#vertices + 1] = centre
        vertices[#vertices + 1] = rim(segment)
        vertices[#vertices + 1] = rim(segment + 1)
    end
    return vertices
end

function ContactShadow.new()
    return setmetatable({ program = WorldMeshGpu.new(), meshes = {} }, ContactShadow)
end

-- `color` is the shadow's ramp colour; one mesh per colour.
function ContactShadow:draw(anchors, projection, color)
    local mesh = self.meshes[color]
    if not mesh then
        mesh = love.graphics.newMesh(WorldMeshGpu.vertex_format(), ContactShadow.vertices(color), "triangles", "static")
        self.meshes[color] = mesh
    end
    for _, anchor in ipairs(anchors) do
        self.program:draw(mesh, projection, { x = anchor.x, y = anchor.y + ContactShadow.LIFT, z = anchor.z },
            "lequal", false)
    end
end

function ContactShadow:release()
    for _, mesh in pairs(self.meshes) do mesh:release() end
    self.meshes = {}
    self.program:release()
end

return ContactShadow
