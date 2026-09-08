local CollisionDirection = require("love.game.collision_direction")

local ShieldBlock = {}
ShieldBlock.CONTACT_ELEMENT = 0x80

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_position(value)
    return type(value) == "table" and type(value.x) == "number" and type(value.y) == "number"
        and type(value.z) == "number"
end

function ShieldBlock.mask_overlap(first, second)
    if not is_byte(first) or not is_byte(second) then
        return 0
    end
    local overlap = 0
    local bit = 1
    while bit <= 0x80 do
        if math.floor(first / bit) % 2 == 1 and math.floor(second / bit) % 2 == 1 then
            overlap = overlap + bit
        end
        bit = bit * 2
    end
    return overlap
end

local function common(player_position, player_facing, attacker_position, attacker_direction,
    shield_elements, attack_elements, main_game_state)
    if not is_position(player_position) or not is_position(attacker_position) then
        return failure("shield positions must be finite position tables")
    end
    if type(player_facing) ~= "number" or player_facing ~= math.floor(player_facing)
        or player_facing < 0 or player_facing > 3 then
        return failure("player facing must be an FFA cardinal index")
    end
    if attacker_direction ~= 1 and attacker_direction ~= 2
        and attacker_direction ~= 4 and attacker_direction ~= 8 then
        return failure("attacker direction must be an FFA cardinal mask")
    end
    for _, value in ipairs({ shield_elements, attack_elements, main_game_state }) do
        if not is_byte(value) then
            return failure("shield elements, attack elements, and main game state must be unsigned bytes")
        end
    end
    local attacker_to_player = CollisionDirection.between(attacker_position, player_position,
        attacker_direction)
    local player_to_attacker = CollisionDirection.reverse(attacker_to_player)
    local player_direction = 2 ^ player_facing
    local directional = main_game_state < 2
        and ShieldBlock.mask_overlap(player_direction, player_to_attacker) ~= 0
    return {
        ok = true,
        directional = directional,
        collision_direction = player_to_attacker,
        player_direction = player_direction,
        element_overlap = ShieldBlock.mask_overlap(shield_elements, attack_elements),
    }
end

function ShieldBlock.projectile(player_position, player_facing, attacker_position, attacker_direction,
    shield_elements, projectile_elements, main_game_state)
    local result = common(player_position, player_facing, attacker_position, attacker_direction,
        shield_elements, projectile_elements, main_game_state)
    if not result.ok then
        return result
    end
    result.shielded = result.directional and shield_elements ~= 0 and result.element_overlap ~= 0
    result.kind = "projectile"
    return result
end

return ShieldBlock
