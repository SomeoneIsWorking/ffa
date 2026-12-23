-- Plays the shipping App by key presses along FFA's story and says how far it comes. Usage, from the repository:
-- luajit tools/play_story.lua [CHAPTERS]
package.path = "./?.lua;./?/init.lua;" .. package.path
local App = require("love.app")
local Player = require("tools.story.player")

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
assert(app.rom_ready, app.error_message)
app.input:keypressed("z")
app:update(App.FIXED_STEP_SECONDS)
app.input:keyreleased("z")
local player = Player.new(app)
local chapters = require("tools.story.chapters")
local last = math.min(tonumber(arg[1]) or #chapters, #chapters)
for index = 1, last do
    local chapter = chapters[index]
    player:say("-- %s", chapter.name)
    local ok, problem = xpcall(function() chapter.play(player) end, function(e) return type(e) == "string" and e:find("^STUCK") and e or debug.traceback(e) end)
    if not ok then
        print(problem)
        -- What a debugging session wants to see where the player is stuck: a file that returns a function of the player.
        local look = os.getenv("STORY_LOOK") and assert(loadfile(os.getenv("STORY_LOOK")))
        if look then look()(player) end
        print(string.format("reached chapter %d of %d; healed %d times", index, #chapters, player.helped))
        os.exit(1)
    end
end
print(string.format("played %d chapters in %d ticks (%.0f minutes of play); healed %d times", last, player.ticks,
    player.ticks / 59.7 / 60, player.helped))
