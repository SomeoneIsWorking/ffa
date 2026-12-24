-- Plays the shipping App by key presses along FFA's story and says how far it comes. Usage, from the repository:
-- luajit tools/play_story.lua [LAST [SAVES [FIRST]]]
-- With a folder SAVES the game is saved there after every chapter, and FIRST loads the save before that chapter and plays on:
-- "last" takes the newest.
package.path = "./?.lua;./?/init.lua;" .. package.path
local App = require("love.app")
local Player = require("tools.story.player")
local SaveCodec = require("love.game.save_codec")
local SaveResume = require("love.app.save_resume")
local SessionLifecycle = require("love.app.session_lifecycle")
local SessionSnapshot = require("love.game.session_snapshot")

local filesystem = {
    read = function(_, path)
        local file = assert(io.open(path, "rb"))
        local bytes = file:read("*a")
        file:close()
        return bytes
    end,
    exists = function(_, path)
        local file = io.open(path, "rb")
        if file then file:close() end
        return file ~= nil
    end,
    list = function(_, path)
        local names, listing = {}, assert(io.popen("ls '" .. path .. "'"))
        for line in listing:lines() do names[#names + 1] = line end
        listing:close()
        return names
    end,
}

local app = App.new(filesystem)
app:load(filesystem:read("third_party/FFA-Disassembly/rom.gb"))
assert(app.rom_ready and not app.error_message, app.error_message)
app.input:keypressed("z")
app:update(App.FIXED_STEP_SECONDS)
app.input:keyreleased("z")
local player = Player.new(app)
local chapters = require("tools.story.chapters")
local last, saves, first = math.min(tonumber(arg[1]) or #chapters, #chapters), arg[2], arg[3]
io.stdout:setvbuf("no")

-- What the player itself counts and remembers from chapter to chapter.
local KEPT = { "ticks", "helped", "given_gold", "magic_given" }

local function save(index)
    local captured = SessionSnapshot.capture(app, SaveResume.capture(app))
    assert(captured.ok, captured.error)
    local encoded = SaveCodec.encode(captured.snapshot, 1)
    assert(encoded.ok, encoded.error)
    local counts = {}
    for at, name in ipairs(KEPT) do counts[at] = player[name] or 0 end
    local file = assert(io.open(string.format("%s/%02d", saves, index), "wb"))
    file:write(table.concat(counts, " "), "\n", encoded.bytes)
    file:close()
end

local function load(index)
    local counts, bytes = filesystem:read(string.format("%s/%02d", saves, index)):match("^(.-)\n(.*)$")
    local decoded = SaveCodec.decode(bytes)
    assert(decoded.ok, decoded.error)
    local started = SessionLifecycle.start_new_game(app)
    assert(started.ok, started.error)
    local restored = SessionLifecycle.restore_save(app, decoded.snapshot)
    assert(restored.ok, restored.error)
    local at = 0
    for count in counts:gmatch("%d+") do at = at + 1 player[KEPT[at]] = tonumber(count) end
    player:settle()
end

if first == "last" then
    first = 1
    for index = 1, last do if filesystem:exists(string.format("%s/%02d", saves, index)) then first = index + 1 end end
end
first = tonumber(first) or 1
if first > 1 then load(first - 1) end
for index = first, last do
    local chapter = chapters[index]
    player:say("-- %d %s", index, chapter.name)
    local ok, problem = xpcall(function() chapter.play(player) end, function(e) return type(e) == "string" and e:find("^STUCK") and e or debug.traceback(e) end)
    if not ok then
        print(problem)
        -- What a debugging session wants to see where the player is stuck: a file that returns a function of the player.
        local look = os.getenv("STORY_LOOK") and assert(loadfile(os.getenv("STORY_LOOK")))
        if look then look()(player) end
        print(string.format("reached chapter %d of %d; healed %d times", index, #chapters, player.helped))
        os.exit(1)
    end
    if saves and not player:ended() then save(index) end
end
print(string.format("played %d chapters in %d ticks (%.0f minutes of play); healed %d times, given %d gold, magic filled %d times",
    last, player.ticks, player.ticks / 59.7 / 60, player.helped, player.given_gold or 0, player.magic_given or 0))
