-- The camera's lean: led by a turn, never past its bounds, home again at rest, and the hero stays where they stand.
local CameraLean = require("love.app.camera_lean")
local Projection = require("love.render.projection")

local CameraLeanSelftest = {}

-- A phone turned about the picture's upright leads the camera the same way however it is held, a finger's drag leads nothing, and the
-- gyro is let go with the setting. `love` is a stand-in: no real phone is asked here.
local function assert_phone()
    local real, on, turn, held = love, false, nil, "landscape"
    love = { _os = "Android",
        sensor = { hasSensor = function() return true end, isEnabled = function() return on end,
            setEnabled = function(_, value) on = value end, getData = function() return turn[1], turn[2], 0 end },
        window = { getDisplayOrientation = function() return held end, hasMouseFocus = function() return true end },
        mouse = { getPosition = function() error("a finger leads the camera") end } }
    -- The picture's up is the phone's +y upright, its +x with the right side up, its -x with the left side up.
    for way, raw in pairs({ portrait = { 0, 1 }, landscape = { 1, 0 }, landscapeflipped = { -1, 0 }, portraitflipped = { 0, -1 } }) do
        local lean = CameraLean.new()
        held, turn = way, raw
        for _ = 1, 120 do lean:update(1 / 60, true) end
        assert(on and lean:angles().yaw > CameraLean.YAW * 0.5 and math.abs(lean:angles().pitch) < 1e-6, way .. " leans another way")
        lean:update(1 / 60, false)
        assert(not on, "the gyro runs on with the lean switched off")
    end
    local lean = CameraLean.new()
    love.sensor.hasSensor = function() return false end
    lean:update(1 / 60, true)
    love = real
end

function CameraLeanSelftest.run()
    local lean = CameraLean.new()
    for _ = 1, 120 do lean:follow(1 / 60, { x = -3, y = 3 }) end
    local held = lean:angles()
    assert(held.yaw > CameraLean.YAW * 0.9 and held.yaw <= CameraLean.YAW, "a steady turn leans the camera to its bound")
    assert(held.pitch < -CameraLean.PITCH * 0.9 and held.pitch >= -CameraLean.PITCH, "and up or down to its own")
    local camera, seen = { x = 3, y = 1, z = 5 }, nil
    seen = { Projection.new(camera, 1500, 1000, 20):screen(camera) }
    local leaning = { Projection.new(camera, 1500, 1000, 20, nil, held):screen(camera) }
    assert(math.abs(seen[1] - leaning[1]) < 1e-6 and math.abs(seen[2] - leaning[2]) < 1e-6, "it turns round the hero")
    for _ = 1, 900 do lean:follow(1 / 60, { x = 0.01, y = 0.01 }) end
    local rest = lean:angles()
    assert(math.abs(rest.yaw) < 1e-3 and math.abs(rest.pitch) < 1e-3, "a resting controller's drift lets it come home")
    assert_phone()
    return true
end

return CameraLeanSelftest
