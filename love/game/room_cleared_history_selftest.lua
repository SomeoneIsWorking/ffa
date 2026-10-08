local History = require("love.game.room_cleared_history")

local Selftest = {}

local function enter(history, room)
    local entered = history:enter(0x00, room)
    assert(entered.ok, entered.error)
    return entered.recently_cleared
end

function Selftest.run()
    assert(History.room_byte(7, 3) == 0x73 and History.room_byte(13, 10) == 0xDA)
    local history = History.new()
    for index = 1, History.ENTRIES * 2 do assert(history.bytes[index] == 0xFF) end
    assert(not history:enter(0x80, 0x73).ok and not history:enter(0, 0x100).ok)

    -- An area that was never cleared respawns every time.
    assert(not enter(history, 0x73) and history.bytes[1] == 0x00 and history.bytes[2] == 0x73)
    assert(not enter(history, 0x74) and not enter(history, 0x73))
    assert(history.bytes[1] == 0x00 and history.bytes[2] == 0x73
        and history.bytes[3] == 0x00 and history.bytes[4] == 0x74 and history.bytes[5] == 0xFF,
        "re-entering an area moves it to the head without duplicating it")

    -- Cleared, then left through three other areas: still within the four most recent entries.
    history:mark_cleared()
    assert(history.bytes[1] == 0x80 and history.bytes[2] == 0x73)
    for _, room in ipairs({ 0x74, 0x75, 0x76 }) do assert(not enter(history, room)) end
    assert(enter(history, 0x73), "a cleared area found at entry 3 (counter $3D) stays cleared")
    assert(history.bytes[1] == 0x80 and history.bytes[2] == 0x73
        and history.bytes[3] == 0x00 and history.bytes[4] == 0x76
        and history.bytes[7] == 0x00 and history.bytes[8] == 0x74 and history.bytes[9] == 0xFF)
    assert(enter(history, 0x73), "re-entering the head keeps it cleared")

    -- One more area in between pushes it to entry 4 (counter $3C): its cleared bit is dropped.
    for _, room in ipairs({ 0x74, 0x75, 0x76, 0x77 }) do assert(not enter(history, room)) end
    assert(not enter(history, 0x73) and history.bytes[1] == 0x00 and history.bytes[2] == 0x73,
        "an older cleared area respawns and loses its cleared bit")
    assert(not enter(history, 0x74) and not enter(history, 0x73))

    -- A full list drops its oldest entry.
    local full = History.new()
    for room = 0, History.ENTRIES do assert(not enter(full, room)) end
    assert(full.bytes[1] == 0x00 and full.bytes[2] == History.ENTRIES
        and full.bytes[History.ENTRIES * 2] == 1, "the 65th area pushes the first off the list")

    local saved = history:snapshot()
    history:mark_cleared()
    assert(history:restore(saved).ok and history.bytes[1] == 0x00)
    assert(not history:restore({}).ok)
    return true
end

return Selftest
