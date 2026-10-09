local Input = {}
Input.__index = Input

Input.RIGHT = 1
Input.LEFT = 2
Input.UP = 4
Input.DOWN = 8
Input.A = 16
Input.B = 32
Input.ITEM = 64
Input.MENU = 128
Input.SPELL = 256

local KEY_BITS = {
    right = Input.RIGHT,
    left = Input.LEFT,
    up = Input.UP,
    down = Input.DOWN,
    z = Input.A,
    x = Input.B,
    c = Input.ITEM,
    m = Input.MENU,
    v = Input.SPELL,
}

function Input.new()
    return setmetatable({ held_buttons = 0, newly_pressed_buttons = 0 }, Input)
end

function Input:keypressed(key)
    local bit = KEY_BITS[key]
    if bit and not self:is_held(bit) then
        self.held_buttons = self.held_buttons + bit
        self.newly_pressed_buttons = self.newly_pressed_buttons + bit
    end
end

function Input:keyreleased(key)
    local bit = KEY_BITS[key]
    if bit and self:is_held(bit) then
        self.held_buttons = self.held_buttons - bit
    end
end

-- The one button-mask test, so every owner that reads a frame's button mask asks it the same way.
function Input.pressed(mask, bit)
    return math.floor(mask / bit) % 2 == 1
end

-- The buttons in `held` that were not in `previous`: a window's fresh presses from two held masks.
function Input.edges(held, previous)
    local pressed = 0
    for _, bit in ipairs({ Input.RIGHT, Input.LEFT, Input.UP, Input.DOWN, Input.A, Input.B, Input.ITEM,
        Input.MENU, Input.SPELL }) do
        if Input.pressed(held, bit) and not Input.pressed(previous, bit) then pressed = pressed + bit end
    end
    return pressed
end

function Input:is_held(bit)
    return Input.pressed(self.held_buttons, bit)
end

function Input:actions()
    return {
        right = self:is_held(Input.RIGHT),
        left = self:is_held(Input.LEFT),
        up = self:is_held(Input.UP),
        down = self:is_held(Input.DOWN),
    }
end

function Input:consume_frame()
    local frame = {
        actions = self:actions(),
        newly_pressed_buttons = self.newly_pressed_buttons,
    }
    self.newly_pressed_buttons = 0
    return frame
end

return Input
