local CollisionDirection = {}

CollisionDirection.EAST = 0x01
CollisionDirection.WEST = 0x02
CollisionDirection.NORTH = 0x04
CollisionDirection.SOUTH = 0x08

function CollisionDirection.between(source_position, target_position, same_position_direction)
    if not source_position or not target_position or same_position_direction < 0
        or same_position_direction > 0xFF then
        return 0
    end
    local delta_x = target_position.x - source_position.x
    local delta_z = target_position.z - source_position.z
    if delta_x == 0 and delta_z == 0 then
        return same_position_direction % 16
    end
    local horizontal = delta_x >= 0 and CollisionDirection.EAST or CollisionDirection.WEST
    local vertical = delta_z >= 0 and CollisionDirection.SOUTH or CollisionDirection.NORTH
    local x_distance = math.abs(delta_x)
    local z_distance = math.abs(delta_z)
    if x_distance == z_distance then
        return horizontal + vertical
    end
    return x_distance > z_distance and horizontal or vertical
end

-- The one way a direction byte is read as, by the order FFA tests its bits in (getBitNumber 00:2982, rotateVector 09:41AD):
-- a creature struck at a slant faces two ways while it reels.
function CollisionDirection.leading(direction)
    for _, way in ipairs({ CollisionDirection.EAST, CollisionDirection.WEST, CollisionDirection.NORTH }) do
        if math.floor(direction / way) % 2 == 1 then return way end
    end
    return CollisionDirection.SOUTH
end

function CollisionDirection.reverse(direction)
    local reversed = direction % 16
    local function xor_mask(value, mask)
        local bit = 1
        while bit <= 8 do
            local value_has_bit = math.floor(value / bit) % 2 == 1
            local mask_has_bit = math.floor(mask / bit) % 2 == 1
            if mask_has_bit then
                if value_has_bit then
                    value = value - bit
                else
                    value = value + bit
                end
            end
            bit = bit * 2
        end
        return value
    end
    if reversed % 4 ~= 0 then
        reversed = xor_mask(reversed, 0x03)
    end
    if reversed >= 4 then
        reversed = xor_mask(reversed, 0x0C)
    end
    return reversed
end

return CollisionDirection
