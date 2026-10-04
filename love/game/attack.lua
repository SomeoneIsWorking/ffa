local PlayerStatus = require("love.game.player_status")

local Attack = {}
Attack.__index = Attack

Attack.NORMAL = 0
Attack.NORMAL_ALTERNATE = 1
Attack.ATTACK = 2
Attack.A_BUTTON = 16
Attack.B_BUTTON = 32
-- wPlayerSpecialFlags bit 1 is the Dark graphic effect, which setDarkGraphicEffect/removeDarkGraphicEffect
-- set and clear alongside OBP1; it is named here so the palette and the input gate read one owner.
Attack.DARK_FLAG = 2
Attack.STONE_FLAG = PlayerStatus.STONE
Attack.MOOGLE_FLAG = PlayerStatus.MOOGLE

function Attack.new()
    return setmetatable({ state = Attack.NORMAL, dispatch_requested = false }, Attack)
end

local function is_normal(state)
    return state == Attack.NORMAL or state == Attack.NORMAL_ALTERNATE
end

local function has_flag(special_flags, flag)
    return math.floor(special_flags / flag) % 2 == 1
end

-- The complete bank01 gameStateNormal $4a29-$4a38 gate as one answer. The routine reads
-- wPlayerSpecialFlags bit 3 and branches straight to the d-pad test when it is set, so the A/B
-- action is skipped and the frame continues into d-pad movement. No other status bit is tested
-- there, so Stone reaches the A/B action exactly as a clear player does, and a buttonless frame
-- always takes the d-pad branch whatever the status. $4982's Stone `res 4, C` is not part of this
-- decision: it is masked away by $48d0 before the animation is formed.
function Attack:route_status(newly_pressed_buttons, special_flags)
    local action_pressed = newly_pressed_buttons % (Attack.B_BUTTON * 2) >= Attack.A_BUTTON
    local moogle = has_flag(special_flags, Attack.MOOGLE_FLAG)
    return {
        action_pressed = action_pressed,
        moogle = moogle,
        action_route = not moogle and action_pressed,
        dpad_route = moogle or not action_pressed,
    }
end

function Attack:route_input(newly_pressed_buttons, attack_objects_active, special_flags)
    self.dispatch_requested = false
    if not is_normal(self.state) then
        return false
    end
    if attack_objects_active then
        return false
    end
    local route = Attack:route_status(newly_pressed_buttons, special_flags or 0)
    if not route.action_route then
        return false
    end
    self.state = Attack.ATTACK
    self.dispatch_requested = true
    return true
end

function Attack:finish_dispatch(dispatcher_returned_nonzero)
    self.dispatch_requested = false
    if self.state ~= Attack.ATTACK then
        return self.state
    end
    self.state = dispatcher_returned_nonzero and Attack.ATTACK or Attack.NORMAL
    return self.state
end

return Attack
