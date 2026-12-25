-- scriptGivesCantCarry, which every giving operation of bank 00 falls into when the pack has no room: flag 5 is set
-- (love/game/script_events.lua) and a window says so before the script goes on.
local Codes = require("love.assets.ffa_text_codes")

local FullPack = {}

-- textCtrlCodes: open the window, wait for a press, close it.
local OPEN, WAIT, CLOSE = "\x10", "\x12", "\x11"
FullPack.NOTICE = OPEN .. Codes.encode_lines("Can't carry!\nYour pack is\nfull.") .. WAIT .. CLOSE

-- The message a runner waits for after a gift, or nil when there was room.
function FullPack.message(result)
    if result.added ~= false or result.reason ~= "capacity" then return nil end
    return { kind = "message", bytes = FullPack.NOTICE }
end

return FullPack
