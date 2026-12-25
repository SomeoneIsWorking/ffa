-- The attack objects to draw: each live slot of the attack table at its place in the room, in the picture its last
-- record named. A thrown weapon, a spell, an impact and a script's own effect ($BA) all come from here.
local ActiveAttack = require("love.game.active_attack")
local BossFight = require("love.app.boss_fight")

local AttackView = {}

-- moveGridlessObject masks a record's selector to seven bits and the pictures go by the facing code, with bit 7 for
-- the diagonals (playerSpritesLoadAttackSpriteTiles 01:5A0C).
local FACING_BITS, DIAGONAL = 0x10, 0x80

function AttackView.pose(slot)
    local selector, poses = slot.sprite_direction, slot.definition and slot.definition.poses
    if not poses or selector < 0 then return nil end
    return poses[selector % FACING_BITS + (selector >= DIAGONAL and DIAGONAL or 0)]
end

-- Where a live slot is: its place in the authored world, `held` when it is drawn from the player, and whether it left the picture.
function AttackView.place(app, slot)
    local room = app.room_session and app.room_session.active_room
    if not room then return nil end
    local x, y = BossFight.pixels({ x = slot.runtime.source_x, y = slot.runtime.source_y })
    -- A blow may be reckoned from beside the player (love/app/attack_effects.lua); it is seen from where the player stands.
    local player = app.attack_runtime.player
    local stands = player and app.world:source_pixel_position(player.position)
    if stands then x, y = x + stands.x - player.source.x, y + stands.y - player.source.y end
    local position = { x = room.x * 10 + x / 16, z = room.z * 8 + y / 16 }
    -- Over a wall or a step it keeps the level of the player.
    position.y = app.world:floor_at(position) or app.simulation.position.y
    -- What the player still holds is drawn from the player, not from the ground it passes over: a swing over
    -- the head must not end behind the wall there.
    local held = slot.player_source and (slot.function_state == ActiveAttack.FUNCTION_NORMAL
        or slot.function_state == ActiveAttack.FUNCTION_WRAPPING)
    return { position = position, out_of_view = x <= 0 or x >= BossFight.VIEW_X or y <= 0 or y > BossFight.VIEW_Y,
        held = held and { x = position.x - app.simulation.position.x, z = position.z - app.simulation.position.z } or nil }
end

function AttackView.list(app)
    local items = {}
    for _, slot in pairs(app.attack_runtime.slots) do
        local pose = slot.active and AttackView.pose(slot)
        local at = pose and AttackView.place(app, slot)
        if at then
            slot.view = slot.view or {}
            local view = slot.view
            view.position, view.pose, view.held, view.out_of_view = at.position, pose, at.held, at.out_of_view
            view.spell = app.spell_sparks and app.spell_sparks:view(slot) or nil
            items[#items + 1] = view
        end
    end
    return items
end

return AttackView
