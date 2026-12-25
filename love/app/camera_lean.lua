-- How far the camera leans off its place, a few degrees round the hero, so the diorama shows its depth as a model does when
-- the head moves. A controller's gyro leads it, or without one the phone's own, or on a computer the mouse, and it settles back once
-- they rest. The game never reads it.
local CameraLean = {}
CameraLean.__index = CameraLean

-- The farthest lean to a side and up or down, in radians.
CameraLean.YAW, CameraLean.PITCH = math.rad(6), math.rad(4)
-- How much of a controller's own turn the camera takes, how fast it comes back to its place while the controller rests, how
-- fast it follows, and the turning speed below which a gyro only drifts: radians and seconds.
local GAIN, HOME, FOLLOW, DRIFT = 0.45, 0.6, 9, 0.02
local SWEEP = 0.9

function CameraLean.new()
    return setmetatable({ yaw = 0, pitch = 0, to_yaw = 0, to_pitch = 0 }, CameraLean)
end

-- A lean that stays: a scene capture's.
function CameraLean.fixed(yaw, pitch)
    return setmetatable({ yaw = yaw, pitch = pitch, still = true }, CameraLean)
end

local function clamp(value, most) return math.max(-most, math.min(most, value)) end

-- Radians a second round a controller's own axes, as SDL gives them: x toward the player, y up. Nil without a gyro.
local function gyro()
    if not (love and love.joystick and love.joystick.getJoysticks) then return nil end
    for _, pad in ipairs(love.joystick.getJoysticks()) do
        if pad:isConnected() and pad.hasSensor and pad:hasSensor("gyroscope") then
            if not pad:isSensorEnabled("gyroscope") then pad:setSensorEnabled("gyroscope", true) end
            local x, y = pad:getSensorData("gyroscope")
            return { x = x or 0, y = y or 0 }
        end
    end
end

-- A phone's gyro turns round the phone's own axes, x to the right and y up as it is held upright. These are the picture's axes in
-- them, by the way the screen lies: SDL's "landscape" has the phone's right side up.
local AXES = {
    portrait = { 1, 0, 0, 1 }, portraitflipped = { -1, 0, 0, -1 },
    landscape = { 0, -1, 1, 0 }, landscapeflipped = { 0, 1, -1, 0 },
}

function CameraLean.on_screen(x, y, orientation)
    local axes = AXES[orientation] or AXES.portrait
    return { x = axes[1] * x + axes[2] * y, y = axes[3] * x + axes[4] * y }
end

local function on_phone() return love ~= nil and (love._os == "Android" or love._os == "iOS") end

-- The phone's own turning speed; nil without a gyro. The gyro runs only while the lean is on.
function CameraLean:phone(wanted)
    local sensor = love.sensor
    if self.has_gyro == nil then self.has_gyro = sensor ~= nil and sensor.hasSensor("gyroscope") end
    if not self.has_gyro then return nil end
    if sensor.isEnabled("gyroscope") ~= wanted then sensor.setEnabled("gyroscope", wanted) end
    if not wanted then return nil end
    local x, y = sensor.getData("gyroscope")
    return CameraLean.on_screen(x or 0, y or 0, love.window.getDisplayOrientation())
end

-- The mouse's own turn: a sweep across the window counts as SWEEP radians. Nil while it is outside the window.
function CameraLean:mouse(seconds)
    if not (love and love.mouse and love.window and love.window.hasMouseFocus and love.window.hasMouseFocus()) then
        self.last = nil
        return nil
    end
    local x, y = love.mouse.getPosition()
    local last, width, height = self.last or { x, y }, love.graphics.getDimensions()
    self.last = { x, y }
    if seconds <= 0 then return nil end
    return { x = -SWEEP * (y - last[2]) / height / seconds, y = -SWEEP * (x - last[1]) / width / seconds }
end

-- `turn` is a controller's or the mouse's turning speed in radians a second, or nil.
function CameraLean:follow(seconds, turn)
    if self.still then return end
    local function lead(at, speed, most)
        if math.abs(speed) < DRIFT then speed = 0 end
        return clamp((at + speed * seconds * GAIN) * math.exp(-HOME * seconds), most)
    end
    self.to_yaw = lead(self.to_yaw, turn and turn.y or 0, CameraLean.YAW)
    self.to_pitch = lead(self.to_pitch, turn and turn.x or 0, CameraLean.PITCH)
    local share = 1 - math.exp(-FOLLOW * seconds)
    self.yaw, self.pitch = self.yaw + (self.to_yaw - self.yaw) * share, self.pitch + (self.to_pitch - self.pitch) * share
end

-- `wanted` is the player's setting. A finger on the glass is no mouse, so a phone without a gyro keeps still.
function CameraLean:update(seconds, wanted)
    if self.still then return end
    local phone = on_phone() and self:phone(wanted)
    if wanted then self:follow(seconds, gyro() or phone or not on_phone() and self:mouse(seconds) or nil) end
end

function CameraLean:angles()
    return { yaw = self.yaw, pitch = self.pitch }
end

return CameraLean
