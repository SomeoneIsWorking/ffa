-- How often and how finely the game is drawn on a phone or tablet: no oftener than it moves, though the screen may ask for twice as
-- much, and in no more rows than one sees, fewer still where the device cannot keep up. A PC draws what its window asks for.
local Pace = {}

local STEP, SLACK = 1 / 60, 0.002
-- The rows of the drawn world, the first that keeps up; what is written over it keeps the screen's own.
local ROWS = { 1080, 864, 720, 540 }
-- A frame this long was late, and with LATE of COUNTED frames late the world is drawn in fewer rows.
local LONG, COUNTED, LATE = 1.3 / 60, 120, 40

local due, level, frames, late = 0, 1, 0, 0
-- Whether the screen itself runs at the game's rate, as it is asked to: nil until enough frames without a wait of ours have told.
local kept, seen = nil, {}
local SEEN, AT_FIRST, WHOLE = 100, 60, 0.9 / 60

function Pace.on_hand()
    return love.system ~= nil and (love.system.getOS() == "Android" or love.system.getOS() == "iOS")
end

-- Asks the screen to run at the game's rate.
function Pace.open()
    if Pace.on_hand() and love.window.setContentFrameRate then love.window.setContentFrameRate(60) end
end

local function watch(seconds)
    if kept == false then return end -- waited for: the frames say nothing about the screen
    seen[#seen + 1] = seconds
    if #seen < SEEN then return end
    -- The first frames are from before the screen had changed.
    local last = { unpack(seen, AT_FIRST + 1) }
    table.sort(last)
    kept, seen = last[math.ceil(#last / 2)] >= WHOLE, {}
end

-- Called once a frame with how long the last one took; `still` while nothing is played, when a late frame says nothing.
function Pace.count(seconds, still)
    if Pace.on_hand() then watch(seconds) end
    if still or not Pace.on_hand() then
        frames, late = 0, 0
        return
    end
    frames = frames + 1
    if seconds > LONG then late = late + 1 end
    if frames < COUNTED then return end
    if late >= LATE and ROWS[level + 1] then level = level + 1 end
    frames, late = 0, 0
end

-- What part of the screen's rows the world is drawn in.
function Pace.scale(height)
    return Pace.on_hand() and math.min(1, ROWS[level] / height) or 1
end

-- Waits before the frame is shown until the game's next step is near, on a screen that would show it too soon.
function Pace.hold()
    if not Pace.on_hand() or kept ~= false then return end
    local now = love.timer.getTime()
    if due - now > SLACK then love.timer.sleep(math.min(STEP, due - now - SLACK)) end
    due = math.max(due, now) + STEP
    if due - now > 2 * STEP then due = now + STEP end
end

return Pace
