local CollisionDirection = require("love.game.collision_direction")

local Combat = {}

Combat.COLLISION_CLASS_MASK = 0xF0
Combat.FIRST_NPC_OBJECT = 7
Combat.OBJECT_LIMIT = 20
Combat.NPC_OVERLAP_PIXELS = 16
Combat.VOXEL_SIZE = 1 / 16
Combat.PLAYER_ATTACK_CLASSES = { 0x30, 0x40, 0x50 }
Combat.ATTACKABLE_TARGET_CLASSES = { 0x20, 0x80, 0x90, 0xA0, 0xB0 }

local function contains_class(classes, collision_flags)
    local collision_class = collision_flags - collision_flags % 16
    for _, allowed_class in ipairs(classes) do
        if collision_class == allowed_class then
            return true
        end
    end
    return false
end

local function shield_blocks(target, collision_direction)
    if not target.has_shield then
        return false
    end
    local direction = target.direction or 0
    local target_direction = direction % 16
    local bit = 1
    while bit <= 8 do
        local target_has_bit = math.floor(target_direction / bit) % 2 == 1
        local collision_has_bit = math.floor(collision_direction / bit) % 2 == 1
        if target_has_bit and collision_has_bit then
            return true
        end
        bit = bit * 2
    end
    return false
end

-- Identifies the first eligible object in FFA's object-ID order. It never applies damage.
function Combat.first_player_attack_hit(attack, targets)
    local attack_flags = attack.collision_flags or 0
    if not contains_class(Combat.PLAYER_ATTACK_CLASSES, attack_flags) then
        return { hit = false }
    end
    local attack_id = attack.object_id or 0
    local attack_position = attack.position
    local range_pixels = attack.range_pixels or 0
    if not attack_position or range_pixels < 0 then
        return { hit = false }
    end
    local broad_phase = Combat.NPC_OVERLAP_PIXELS * Combat.VOXEL_SIZE
    local range = range_pixels * Combat.VOXEL_SIZE
    for object_id = Combat.FIRST_NPC_OBJECT, Combat.OBJECT_LIMIT - 1 do
        if object_id ~= attack_id then
            for _, target in ipairs(targets) do
                if target.object_id == object_id and target.active ~= false
                    and (target.current_hp or 1) > 0
                    and contains_class(Combat.ATTACKABLE_TARGET_CLASSES, target.collision_flags or 0)
                    and target.position then
                    local x_distance = math.abs(target.position.x - attack_position.x)
                    local z_distance = math.abs(target.position.z - attack_position.z)
                    if x_distance < broad_phase and z_distance < broad_phase
                        and x_distance <= range and z_distance <= range then
                        local collision_direction = CollisionDirection.between(
                            target.position, attack_position, target.direction or 0)
                        return {
                            hit = true,
                            target_id = object_id,
                            shielded = shield_blocks(target, collision_direction),
                            collision_direction = collision_direction,
                        }
                    end
                end
            end
        end
    end
    return { hit = false }
end

return Combat
