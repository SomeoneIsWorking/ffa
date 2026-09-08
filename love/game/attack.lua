local Attack = {}
Attack.__index = Attack

Attack.NORMAL = 0
Attack.NORMAL_ALTERNATE = 1
Attack.ATTACK = 2
Attack.A_BUTTON = 16
Attack.B_BUTTON = 32
Attack.MOOGLE_FLAG = 8

function Attack.new()
    return setmetatable({ state = Attack.NORMAL, dispatch_requested = false }, Attack)
end

local function is_normal(state)
    return state == Attack.NORMAL or state == Attack.NORMAL_ALTERNATE
end

function Attack:route_input(newly_pressed_buttons, attack_objects_active, special_flags)
    self.dispatch_requested = false
    if not is_normal(self.state) then
        return false
    end
    if attack_objects_active or (special_flags % (Attack.MOOGLE_FLAG * 2) >= Attack.MOOGLE_FLAG) then
        return false
    end
    if newly_pressed_buttons % (Attack.B_BUTTON * 2) < Attack.A_BUTTON then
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
