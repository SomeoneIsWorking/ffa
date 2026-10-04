local Diorama = {}
local PlayerRender = require("love.render.player")
local Projection = require("love.render.projection")
local StaticSceneGpu = require("love.render.static_scene_gpu")
local SpriteGpu = require("love.render.sprite_gpu")
local StatusPalette = require("love.render.status_palette")

local cached_world
local cached_props
local cached_art
local cached_scene
local sprite_gpu

local function scene_for(world, props, art)
    if cached_world ~= world or cached_props ~= props or cached_art ~= art then
        local replacement = StaticSceneGpu.new(world, props, art)
        if cached_scene then cached_scene:release() end
        cached_world, cached_props, cached_art, cached_scene = world, props, art, replacement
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
            sprite_gpu:draw(actor, actor.pose,
                { x = position.x + 0.5, y = position.y, z = position.z + 0.5 },
                projection, "actor")
        end
    end
end

local function draw_projectiles(world, projectiles, projection)
    for _, projectile in ipairs(projectiles or {}) do
        local position = presentation_position(world, projectile.position)
        sprite_gpu:draw(projectile, projectile.pose,
            { x = position.x + 0.5, y = position.y, z = position.z + 0.5 },
            projection, "projectile")
    end
end

function Diorama.draw(world, player, width, height, props, actors, projectiles, chests, art, visual_effects)
    love.graphics.clear(0.035, 0.047, 0.075, 1)
    local camera = assert(world:project_position(player.position), "player has no authored presentation surface")
    -- bank00 setDarkGraphicEffect writes one palette register per DMG surface from the player's
    -- authoritative status byte, so both surfaces resolve here, once per frame.
    local background_colors = StatusPalette.background_colors(PlayerRender.palette(player.poses),
        PlayerRender.dark_active(player))
    local object_colors = PlayerRender.colors(player.poses, player)
    local scene = scene_for(world, props, art)
    local projection = Projection.new(camera, width, height, scene.depth_extent)
    local shake = visual_effects and visual_effects:shake_offset() or 0
    if shake ~= 0 then
        love.graphics.push()
        love.graphics.translate(shake, 0)
    end
    scene:draw(projection, background_colors)
    if not sprite_gpu then sprite_gpu = SpriteGpu.new() end
    sprite_gpu:begin_frame()
    draw_actors(world, actors, projection)
    draw_actors(world, chests, projection)
    draw_projectiles(world, projectiles, projection)
    local player_anchor = { x = camera.x + 0.5, y = camera.y, z = camera.z + 0.5 }
    local pose = PlayerRender.pose(player.poses, player)
    if pose then
        sprite_gpu:draw(player, pose, player_anchor, projection, "actor", object_colors)
    else
        local px, py = projection:screen(player_anchor)
        PlayerRender.draw_fallback(player, px, py, projection.scale)
    end
    sprite_gpu:end_frame()
    if shake ~= 0 then love.graphics.pop() end
end

function Diorama.release()
    if cached_scene then cached_scene:release() end
    if sprite_gpu then sprite_gpu:release() end
    cached_world, cached_props, cached_art, cached_scene, sprite_gpu = nil, nil, nil, nil, nil
end

return Diorama
