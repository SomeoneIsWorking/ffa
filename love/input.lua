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
-- The port's own buttons: the Mattock, and the weapon and magic wheels while they are held.
Input.MATTOCK = 512
Input.WHEEL = 1024
Input.MAGIC_WHEEL = 2048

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
    s = Input.MATTOCK,
    a = Input.WHEEL,
    d = Input.MAGIC_WHEEL,
}
-- A controller's buttons, by the key each stands for.
Input.PAD_KEYS = { dpright = "right", dpleft = "left", dpup = "up", dpdown = "down", a = "z", b = "x", x = "c", y = "v",
    start = "m", back = "escape", rightshoulder = "s", leftshoulder = "a" }
-- How far the left stick is pushed before it counts as a direction, and how far it comes back before it does not.
local STICK_ON, STICK_OFF = 0.5, 0.35

function Input.new()
    return setmetatable({ held_buttons = 0, newly_pressed_buttons = 0, leaving = {} }, Input)
end

function Input:keypressed(key)
    local bit = KEY_BITS[key]
    if bit and self.leaving[bit] then self:_let_go(bit) end
    if bit and not self:is_held(bit) then
        self.held_buttons = self.held_buttons + bit
        if math.floor(self.newly_pressed_buttons / bit) % 2 == 0 then
            self.newly_pressed_buttons = self.newly_pressed_buttons + bit
        end
    end
end

function Input:_let_go(bit)
    self.held_buttons, self.leaving[bit] = self.held_buttons - bit, nil
end

-- A tap shorter than a frame stays held for the one frame that takes it, or what reads the held buttons would never see it.
function Input:keyreleased(key)
    local bit = KEY_BITS[key]
    if not bit or not self:is_held(bit) then return end
    if Input.pressed(self.newly_pressed_buttons, bit) then self.leaving[bit] = true else self:_let_go(bit) end
end

-- Lets go of the taps whose frame has been; returns what is held.
function Input:settle()
    for bit in pairs(self.leaving) do
        if not Input.pressed(self.newly_pressed_buttons, bit) then self:_let_go(bit) end
    end
    return self.held_buttons
end

-- The left stick as the four directions, and the left trigger as the magic wheel's button.
function Input:stick(axis, value)
    local ways = axis == "leftx" and { "left", "right" } or axis == "lefty" and { "up", "down" } or axis == "triggerleft" and { false, "d" }
    for index, key in ipairs(ways or {}) do
        local push = index == 1 and -value or value
        self.pushed = self.pushed or {}
        if not key then -- a trigger is pushed one way only
        elseif push > STICK_ON and not self.pushed[key] then
            self.pushed[key] = true
            self:keypressed(key)
        elseif push < STICK_OFF and self.pushed[key] then
            self.pushed[key] = nil
            self:keyreleased(key)
        end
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
        Input.MENU, Input.SPELL, Input.MATTOCK, Input.WHEEL,
        Input.MAGIC_WHEEL }) do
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
    self:settle()
    local frame = {
        actions = self:actions(),
        newly_pressed_buttons = self.newly_pressed_buttons,
    }
    self.newly_pressed_buttons = 0
    return frame
end

-- Leaves the presses of a frame nobody could use to the next one.
function Input:give_back(frame)
    self.newly_pressed_buttons = frame.newly_pressed_buttons
end

return Input
