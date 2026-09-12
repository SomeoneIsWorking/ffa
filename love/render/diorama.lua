local Diorama = {}
local PlayerRender = require("love.render.player")
local NpcRender = require("love.render.npc")
local ProjectileRender = require("love.render.projectile")
local Projection = require("love.render.projection")
local StaticSceneGpu = require("love.render.static_scene_gpu")

local cached_world
local cached_props
local cached_scene

local function scene_for(world, props)
    if cached_world ~= world or cached_props ~= props then
        local replacement = StaticSceneGpu.new(world, props)
        if cached_scene then cached_scene:release() end
        cached_world, cached_props, cached_scene = world, props, replacement
    end
    return cached_scene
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
    local scene = scene_for(world, props)
    local projection = Projection.new(camera, width, height, scene.depth_extent)
    scene:draw(projection)
    draw_actors(world, actors, projection)
    draw_actors(world, chests, projection)
    draw_projectiles(world, projectiles, projection)
    local px, py = projection:screen({ x = camera.x + 0.5, y = camera.y, z = camera.z + 0.5 })
    PlayerRender.draw(player.poses, player, px, py, projection.scale)
end

return Diorama
