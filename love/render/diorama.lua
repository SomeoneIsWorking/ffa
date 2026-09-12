local Diorama = {}
local PlayerRender = require("love.render.player")
local NpcRender = require("love.render.npc")
local ProjectileRender = require("love.render.projectile")
local Projection = require("love.render.projection")
local TerrainGpu = require("love.render.terrain_gpu")

local cached_world
local cached_terrain

local function terrain_for(world)
    if cached_world ~= world then
        local replacement = TerrainGpu.new(world)
        if cached_terrain then cached_terrain:release() end
        cached_world, cached_terrain = world, replacement
    end
    return cached_terrain
end

local function draw_prop_voxel(voxel, model, anchor, projection)
    local half_x = model.size.x * 0.5 / 16
    local half_z = model.size.y * 0.5 / 16
    local x = anchor.x - half_x + voxel.x / 16
    local z = anchor.z - half_z + (model.size.y - 1 - voxel.y) / 16
    local y = anchor.y + voxel.z / 16
    local sx, sy = projection:screen({ x = x, y = y, z = z })
    local radius = math.max(1.5, projection.scale / 16 * 0.55)
    local color = model.palette[voxel.color] or { 0.8, 0.8, 0.8, 1 }
    love.graphics.setColor(color[1], color[2], color[3], color[4])
    love.graphics.polygon("fill", sx, sy - radius * 0.42, sx + radius, sy,
        sx, sy + radius * 0.42, sx - radius, sy)
end

local function draw_props(props, projection)
    for _, entry in ipairs(props or {}) do
        for _, voxel in ipairs(entry.model.voxels) do
            draw_prop_voxel(voxel, entry.model, entry.position, projection)
        end
    end
end

local function presentation_position(world, position)
    return world:project_position(position) or position
end

local function draw_actors(world, actors, projection)
    for _, actor in ipairs(actors or {}) do
        if actor.active ~= false then
            local position = presentation_position(world, actor.position)
            local sx, sy = projection:screen({ x = position.x + 0.5,
                y = position.y, z = position.z + 0.5 })
            NpcRender.draw(actor, sx, sy, projection.scale)
        end
    end
end

local function draw_projectiles(world, projectiles, projection)
    for _, projectile in ipairs(projectiles or {}) do
        local position = presentation_position(world, projectile.position)
        local sx, sy = projection:screen({ x = position.x + 0.5,
            y = position.y, z = position.z + 0.5 })
        ProjectileRender.draw(projectile, sx, sy, projection.scale)
    end
end

function Diorama.draw(world, player, width, height, props, actors, projectiles, chests)
    love.graphics.clear(0.035, 0.047, 0.075, 1)
    local camera = assert(world:project_position(player.position), "player has no authored presentation surface")
    local terrain = terrain_for(world)
    local projection = Projection.new(camera, width, height, terrain.depth_extent)
    terrain:draw(projection)
    draw_props(props, projection)
    draw_actors(world, actors, projection)
    draw_actors(world, chests, projection)
    draw_projectiles(world, projectiles, projection)
    local px, py = projection:screen({ x = camera.x + 0.5, y = camera.y, z = camera.z + 0.5 })
    PlayerRender.draw(player.poses, player, px, py, projection.scale)
end

return Diorama
