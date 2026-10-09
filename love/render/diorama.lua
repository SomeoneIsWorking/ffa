-- Composes one diorama frame: the table backdrop, the static scene, contact shadows and sprites, all
-- resolved through the active colour scheme, optionally through the tilt-shift lens.
local Diorama = {}
local ContactShadow = require("love.render.contact_shadow")
local PlayerRender = require("love.render.player")
local Projection = require("love.render.projection")
local StaticSceneGpu = require("love.render.static_scene_gpu")
local SpriteGpu = require("love.render.sprite_gpu")
local StatusPalette = require("love.render.status_palette")
local TiltShift = require("love.render.tilt_shift")

local cached_key, cached_scene
local sprite_gpu, contact_shadow, tilt_shift

local function scene_for(world, props, art, with_base, kinds)
    if not cached_key or cached_key.world ~= world or cached_key.props ~= props or cached_key.art ~= art
        or cached_key.with_base ~= with_base or cached_key.kinds ~= kinds then
        local replacement = StaticSceneGpu.new(world, props, art, with_base, kinds)
        if cached_scene then cached_scene:release() end
        cached_key = { world = world, props = props, art = art, with_base = with_base, kinds = kinds }
        cached_scene = replacement
    end
    return cached_scene
end

-- Where a sprite stands: its feet, the position itself on its presentation surface. A billboard's
-- anchor is its bottom centre (love/render/sprite_geometry.lua), as FFA's object Y/X is.
function Diorama.sprite_anchor(world, position)
    local projected = world:project_position(position) or position
    return { x = projected.x, y = projected.y, z = projected.z }
end

local function draw_sprites(world, list, projection, kind, colors, anchors)
    for _, item in ipairs(list or {}) do
        if item.active ~= false then
            local anchor = Diorama.sprite_anchor(world, item.position)
            if anchors then anchors[#anchors + 1] = anchor end
            sprite_gpu:draw(item, item.pose, anchor, projection, kind, colors)
        end
    end
end

-- `presentation` holds the active colour scheme, the settings (tilt_shift, contact_shadows,
-- diorama_base) and the world's metatile kinds.
function Diorama.draw(world, player, width, height, props, actors, projectiles, chests, art, visual_effects,
    presentation)
    local scheme, settings = presentation.scheme, presentation.settings
    local camera = assert(world:project_position(player.position), "player has no authored presentation surface")
    local map = art and art.map or 0
    -- bank00 setDarkGraphicEffect writes one palette register per DMG surface from the player's
    -- authoritative status byte, so both surfaces resolve here, once per frame.
    local dark = PlayerRender.dark_active(player)
    local registers = PlayerRender.palette(player.poses)
    local background_shades = dark and StatusPalette.background(registers, true).shades or StatusPalette.BASE.shades
    local player_colors = StatusPalette.object_colors(registers, dark, scheme:sprite_ramp("player"))
    local npc_colors = StatusPalette.base_colors(scheme:sprite_ramp("npc"))
    local projectile_colors = StatusPalette.base_colors(scheme:sprite_ramp("projectile"))
    local base_ramp = scheme:kind_ramp(map, "base")
    local scene = scene_for(world, props, art, settings:get("diorama_base"), presentation.kinds)
    local projection = Projection.new(camera, width, height, scene.depth_extent)
    local function draw_world()
        local table_colour = base_ramp[2]
        love.graphics.clear(table_colour[1], table_colour[2], table_colour[3], 1, true, 1)
        scene:draw(projection, scheme, background_shades)
        if not sprite_gpu then sprite_gpu = SpriteGpu.new() end
        sprite_gpu:begin_frame()
        local anchors = {}
        local player_anchor = Diorama.sprite_anchor(world, player.position)
        anchors[1] = player_anchor
        local standing = {}
        draw_sprites(world, actors, projection, "actor", npc_colors, standing)
        draw_sprites(world, chests, projection, "actor", npc_colors, standing)
        draw_sprites(world, projectiles, projection, "projectile", projectile_colors)
        for _, anchor in ipairs(standing) do anchors[#anchors + 1] = anchor end
        local pose = PlayerRender.pose(player.poses, player)
        if pose then
            sprite_gpu:draw(player, pose, player_anchor, projection, "actor", player_colors)
        else
            local px, py = projection:screen(player_anchor)
            PlayerRender.draw_fallback(player, px, py, projection.scale)
        end
        sprite_gpu:end_frame()
        if settings:get("contact_shadows") then
            if not contact_shadow then contact_shadow = ContactShadow.new() end
            contact_shadow:draw(anchors, projection, base_ramp[4])
        end
    end
    local shake = visual_effects and visual_effects:shake_offset() or 0
    if shake ~= 0 then
        love.graphics.push()
        love.graphics.translate(shake, 0)
    end
    if settings:get("tilt_shift") then
        if not tilt_shift then tilt_shift = TiltShift.new() end
        tilt_shift:draw(width, height, height * Projection.CENTRE_HEIGHT, draw_world)
    else
        draw_world()
    end
    if shake ~= 0 then love.graphics.pop() end
end

function Diorama.release()
    if cached_scene then cached_scene:release() end
    if sprite_gpu then sprite_gpu:release() end
    if contact_shadow then contact_shadow:release() end
    if tilt_shift then tilt_shift:release() end
    cached_key, cached_scene, sprite_gpu, contact_shadow, tilt_shift = nil, nil, nil, nil, nil
end

return Diorama
