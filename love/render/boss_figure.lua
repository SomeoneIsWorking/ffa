-- How a boss of many 16x16 objects stands in the diorama. FFA draws it flat, one object above another;
-- objects that touch are one upright figure here, all on the ground of the lowest one's feet and lifted
-- by as much as FFA drew them above it. A boss whose links trail one behind the other (Megapede) lies
-- along the ground, so each link stands on its own feet.
local Assets = require("love.assets.boss")
local BossFight = require("love.app.boss_fight")
local Projection = require("love.render.projection")

local BossFigure = {}

BossFigure.TOUCH_PIXELS = 16

local function trails(definition)
    for _, pattern in ipairs(definition.attack) do
        for choice = 0, 3 do
            for _, keyframe in ipairs(pattern.choices[choice]) do
                for _, action in ipairs(keyframe.actions) do
                    if action.type == Assets.TRAIL then return true end
                end
            end
        end
    end
    return false
end

-- The groups of parts that touch, each a list of { part, x, y }.
local function figures(parts)
    local groups = {}
    for _, part in ipairs(parts) do
        if part.active and part.pose and not part.out_of_view then
            local x, y = BossFight.pixels(part)
            local joined = { { part = part, x = x, y = y } }
            for index = #groups, 1, -1 do
                for _, member in ipairs(groups[index]) do
                    if math.abs(member.x - x) <= BossFigure.TOUCH_PIXELS
                        and math.abs(member.y - y) <= BossFigure.TOUCH_PIXELS then
                        for _, other in ipairs(table.remove(groups, index)) do joined[#joined + 1] = other end
                        break
                    end
                end
            end
            groups[#groups + 1] = joined
        end
    end
    return groups
end

-- What to draw: { item, pose, anchor, foot } from the back object to the front one (a lower object number is in
-- front on the Game Boy), and the feet that stand on the ground; `foot` is the middle of a sprite's figure there. `anchor_at(position)` is the world's own rule.
function BossFigure.layout(runtime, anchor_at)
    if runtime.trailing == nil then runtime.trailing = trails(runtime.definition) end
    local sprites, feet = {}, {}
    for _, group in ipairs(figures(runtime.parts)) do
        local lowest = group[1]
        for _, member in ipairs(group) do
            if member.y > lowest.y then lowest = member end
        end
        for _, member in ipairs(group) do
            local position = member.part.position
            local ground = anchor_at(runtime.trailing and position
                or { x = position.x, y = lowest.part.position.y, z = lowest.part.position.z })
                or anchor_at(lowest.part.position)
            if ground then
                local lift = runtime.trailing and 0 or (lowest.y - member.y) / 16 * Projection.UPRIGHT
                sprites[#sprites + 1] = { item = member.part, pose = member.part.pose,
                    anchor = { x = position.x, y = ground.y + lift, z = ground.z },
                    foot = { x = (runtime.trailing and position or lowest.part.position).x, y = ground.y, z = ground.z } }
                if runtime.trailing or member == lowest then feet[#feet + 1] = ground end
            end
        end
    end
    table.sort(sprites, function(a, b) return a.item.index > b.item.index end)
    return sprites, feet
end

return BossFigure
