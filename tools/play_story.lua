-- Plays the shipping App by key presses along FFA's story and says how far it comes. Usage, from the repository:
-- luajit tools/play_story.lua [LAST [SAVES [FIRST]]]
-- With a folder SAVES the game is saved there after every chapter, and FIRST loads the save before that chapter and plays on:
-- "last" takes the newest. A chapter that goes wrong is begun again from its save (tools/story/run.lua).
package.path = "./?.lua;./?/init.lua;" .. package.path
local App = require("love.app")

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
local Run = require("tools.story.run")
local last, saves, first = math.min(tonumber(arg[1]) or #Run.chapters, #Run.chapters), arg[2], arg[3]
io.stdout:setvbuf("no")
if first == "last" then
    first = 1
    for index = 1, last do if filesystem:exists(string.format("%s/%02d", saves, index)) then first = index + 1 end end
end

local ok, player, index = Run.play(app, {
    first = tonumber(first) or 1, last = last,
    path = saves and function(at) return string.format("%s/%02d", saves, at) end,
    begin = function(player, at) player:say("-- %d %s", at, Run.chapters[at].name) end,
    stuck = function(player, _, problem)
        print(problem)
        -- What a debugging session wants to see where the player is stuck: a file that returns a function of the player.
        local look = os.getenv("STORY_LOOK") and assert(loadfile(os.getenv("STORY_LOOK")))
        if look then look()(player) end
    end,
})
local help = string.format("healed %d times, given %d gold, magic filled %d times, a save loaded %d times", player.helped,
    player.given_gold, player.magic_given, player.loaded)
if not ok then
    print(string.format("reached chapter %d of %d; %s", index, #Run.chapters, help))
    os.exit(1)
end
print(string.format("played %d chapters in %d ticks (%.0f minutes of play); %s", last, player.ticks, player.ticks / 59.7 / 60, help))
