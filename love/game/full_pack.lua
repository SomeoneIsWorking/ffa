-- scriptGivesCantCarry, which every giving operation of bank 00 falls into when the pack has no room: flag 5 is set
-- (love/game/script_events.lua) and a window says so before the script goes on. FFA's says "Can't carry!"; this one names the
-- thing, and whether it is the kind or the pack that is full (plan 0195).
local Codes = require("love.assets.ffa_text_codes")

local FullPack = {}

-- textCtrlCodes: open the window, wait for a press, close it.
local OPEN, WAIT, CLOSE = "\x10", "\x12", "\x11"
-- Potions and spells go by the name of what they do and have no plural.
local PLURALS = { Candy = "Candies", Key = "Keys", Mattok = "Mattoks" }

-- `definition` is the thing's row of the ROM's table; `kind_full` when there are as many of it as fit.
function FullPack.notice(definition, kind_full)
    local name = definition.name:match("^%s*(.-)%s*$")
    local icon = definition.icon and Codes.icon_text(definition.icon) or ""
    if kind_full then
        return Codes.encode_lines("Can't carry\nmore ") .. icon .. Codes.encode_lines((PLURALS[name] or name) .. "!")
    end
    return Codes.encode_lines("Can't carry\n") .. icon .. Codes.encode_lines(name .. ". Your\npack is full.")
end

-- The shop's, in one line of its window.
function FullPack.line(definition, kind_full)
    if not kind_full then return "Pack is full!" end
    local name = definition.name:match("^%s*(.-)%s*$")
    return "No more " .. (PLURALS[name] or name) .. "!"
end

-- A second one of what the story asks for once.
FullPack.HAVE_ONE = "You have one already."

-- The message a runner waits for after a gift, or nil when there was room.
function FullPack.message(result)
    if result.added ~= false or result.reason ~= "capacity" then return nil end
    return { kind = "message", bytes = OPEN .. FullPack.notice(result.definition, result.kind_full) .. WAIT .. CLOSE }
end

return FullPack
