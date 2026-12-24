-- The saves the scripted player and the live one leave: the player's own counts in a line, then the game's save.
local SaveCodec = require("love.game.save_codec")
local SaveResume = require("love.app.save_resume")
local SessionLifecycle = require("love.app.session_lifecycle")
local SessionSnapshot = require("love.game.session_snapshot")

local Saves = {}

function Saves.write(app, path, counts)
    local captured = SessionSnapshot.capture(app, SaveResume.capture(app))
    assert(captured.ok, captured.error)
    local encoded = SaveCodec.encode(captured.snapshot, 1)
    assert(encoded.ok, encoded.error)
    local file = assert(io.open(path, "wb"))
    file:write(table.concat(counts, " "), "\n", encoded.bytes)
    file:close()
end

-- Starts a game and puts the save in its place; answers the counts.
function Saves.load(app, path)
    local file = assert(io.open(path, "rb"))
    local line, bytes = file:read("*a"):match("^(.-)\n(.*)$")
    file:close()
    local decoded = SaveCodec.decode(bytes)
    assert(decoded.ok, decoded.error)
    SessionLifecycle.clear(app) -- the opening that New Game began
    local started = SessionLifecycle.start_new_game(app)
    assert(started.ok, started.error)
    local restored = SessionLifecycle.restore_save(app, decoded.snapshot)
    assert(restored.ok, restored.error)
    local counts = {}
    for count in line:gmatch("%d+") do counts[#counts + 1] = tonumber(count) end
    return counts
end

return Saves
