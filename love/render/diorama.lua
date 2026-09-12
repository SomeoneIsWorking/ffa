local Diorama = {}
local PlayerRender = require("love.render.player")
local NpcRender = require("love.render.npc")
local ProjectileRender = require("love.render.projectile")

local LEVEL_COLORS = {
    { 0.16, 0.24, 0.29 },
    { 0.18, 0.35, 0.34 },
    { 0.22, 0.43, 0.36 },
    { 0.38, 0.49, 0.32 },
    { 0.60, 0.54, 0.30 },
    { 0.71, 0.45, 0.28 },
    { 0.62, 0.33, 0.32 },
}

local function screen_position(x, z, level, center_x, center_y, scale, camera)
    local sx = center_x + (x - z - camera.x + camera.z) * scale
    local sy = center_y + (x + z - camera.x - camera.z) * scale * 0.42 - level * scale * 0.85
    return sx, sy
end

local function draw_prop_voxel(voxel, model, anchor, center_x, center_y, scale, camera)
    local half_x = model.size.x * 0.5 / 16
    local half_z = model.size.y * 0.5 / 16
    local x = anchor.x - half_x + voxel.x / 16
    local z = anchor.z - half_z + (model.size.y - 1 - voxel.y) / 16
    local y = anchor.y + voxel.z / 16
    local sx, sy = screen_position(x, z, y, center_x, center_y, scale, camera)
    local radius = math.max(1.5, scale / 16 * 0.55)
    local color = model.palette[voxel.color] or { 0.8, 0.8, 0.8, 1 }
    love.graphics.setColor(color[1], color[2], color[3], color[4])
    love.graphics.polygon("fill", sx, sy - radius * 0.42, sx + radius, sy,
        sx, sy + radius * 0.42, sx - radius, sy)
end

local function draw_props(props, center_x, center_y, scale, camera)
    for _, entry in ipairs(props or {}) do
        for _, voxel in ipairs(entry.model.voxels) do
            draw_prop_voxel(voxel, entry.model, entry.position, center_x, center_y, scale, camera)
        end
    end
end

local function presentation_position(world, position)
    return world:project_position(position) or position
end

local function draw_actors(world, actors, center_x, center_y, scale, camera)
    for _, actor in ipairs(actors or {}) do
        if actor.active ~= false then
            local position = presentation_position(world, actor.position)
            local sx, sy = screen_position(position.x + 0.5, position.z + 0.5,
                position.y, center_x, center_y, scale, camera)
            NpcRender.draw(actor, sx, sy, scale)
        end
    end
end

local function draw_projectiles(world, projectiles, center_x, center_y, scale, camera)
    for _, projectile in ipairs(projectiles or {}) do
        local position = presentation_position(world, projectile.position)
        local sx, sy = screen_position(position.x + 0.5, position.z + 0.5,
            position.y, center_x, center_y, scale, camera)
        ProjectileRender.draw(projectile, sx, sy, scale)
    end
end

local function draw_support_caps(caps, center_x, center_y, scale, camera)
    for _, cap in ipairs(caps) do
        local top_x, top_y = screen_position(cap.x0, cap.z0, cap.y, center_x, center_y, scale, camera)
        local right_x, right_y = screen_position(cap.x1, cap.z0, cap.y, center_x, center_y, scale, camera)
        local bottom_x, bottom_y = screen_position(cap.x1, cap.z1, cap.y, center_x, center_y, scale, camera)
        local left_x, left_y = screen_position(cap.x0, cap.z1, cap.y, center_x, center_y, scale, camera)
        local color = LEVEL_COLORS[(cap.y % #LEVEL_COLORS) + 1]
        love.graphics.setColor(color[1], color[2], color[3], 1)
        love.graphics.polygon("fill", top_x, top_y, right_x, right_y, bottom_x, bottom_y, left_x, left_y)
    end
end

function Diorama.draw(world, player, width, height, props, actors, projectiles, chests)
    love.graphics.clear(0.035, 0.047, 0.075, 1)
    local scale = math.min(width / 24, height / 16)
    local center_x = width * 0.5
    local center_y = height * 0.52
    local camera = assert(world:project_position(player.position), "player has no authored presentation surface")

    for _, cell in ipairs(world.cells) do
        local x, z, level = cell.x, cell.z, cell.level
        local top_x, top_y = screen_position(x, z, level, center_x, center_y, scale, camera)
        local right_x, right_y = screen_position(x + 1, z, level, center_x, center_y, scale, camera)
        local bottom_x, bottom_y = screen_position(x + 1, z + 1, level, center_x, center_y, scale, camera)
        local left_x, left_y = screen_position(x, z + 1, level, center_x, center_y, scale, camera)
        local color = LEVEL_COLORS[(level % #LEVEL_COLORS) + 1]
        love.graphics.setColor(color[1], color[2], color[3], 1)
        love.graphics.polygon("fill", top_x, top_y, right_x, right_y, bottom_x, bottom_y, left_x, left_y)
        love.graphics.setColor(0.08, 0.12, 0.15, 0.75)
        love.graphics.line(top_x, top_y, right_x, right_y, bottom_x, bottom_y, left_x, left_y, top_x, top_y)
    end

    draw_support_caps(world.support_caps, center_x, center_y, scale, camera)
    draw_props(props, center_x, center_y, scale, camera)
    draw_actors(world, actors, center_x, center_y, scale, camera)
    draw_actors(world, chests, center_x, center_y, scale, camera)
    draw_projectiles(world, projectiles, center_x, center_y, scale, camera)

    local px, py = screen_position(camera.x + 0.5, camera.z + 0.5, camera.y,
        center_x, center_y, scale, camera)
    PlayerRender.draw(player.poses, player, px, py, scale)
end

return Diorama
