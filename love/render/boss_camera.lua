-- Outdoors the camera follows the hero; while a boss is fought it holds still on the whole room, as FFA's screen does, so that the
-- status bar hides neither of them. It glides there and back.
local BossCamera = {}
BossCamera.__index = BossCamera

local ROOM_WIDTH, ROOM_DEPTH = 10, 8
local GLIDE_SECONDS = 0.7
-- The row of the room that stands at the frame's middle, with the bar over the top of the frame.
local MIDDLE_ROW = 4.2

function BossCamera.new()
    return setmetatable({ held = 0, now = nil }, BossCamera)
end

-- `focus` is the hero's place in the stage, `position` the same in the room's own cells.
function BossCamera:focus(focus, position, fighting, now)
    local passed = self.now and math.max(0, now - self.now) / GLIDE_SECONDS or 0
    self.now = now
    self.held = math.max(0, math.min(1, self.held + (fighting and passed or -passed)))
    if self.held == 0 then return focus end
    local along = self.held * self.held * (3 - 2 * self.held)
    local room_x, room_z = math.floor(position.x / ROOM_WIDTH), math.ceil(position.z / ROOM_DEPTH) - 1
    return { x = focus.x + (room_x * ROOM_WIDTH + ROOM_WIDTH / 2 - position.x) * along, y = focus.y,
        z = focus.z + (room_z * ROOM_DEPTH + MIDDLE_ROW - position.z) * along }
end

return BossCamera
