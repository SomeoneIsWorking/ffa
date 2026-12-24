-- Films the story player inside the shipping App: it plays chapter after chapter as in tools/play_story.lua while every fourth tick is
-- drawn and handed to ffmpeg, and it writes down each moment the original game knows too. tools/film_story.py drives it (plan 0196).
local Live = require("tools.story.live")
local Run = require("tools.story.run")

local Film = {}
Film.__index = Film

Film.TICKS_PER_PICTURE, Film.WIDTH, Film.HEIGHT = 4, 800, 450
local TICKS_PER_SECOND = 59.7275
local ENCODE = "ffmpeg -v error -y -f rawvideo -pix_fmt rgba -s %dx%d -r %f -i - -c:v libx264 -preset veryfast -crf 25 -g 30 "
    .. "-pix_fmt yuv420p -threads 4 '%s'"

function Film.from_arguments(arguments)
    local folder = Live.value(arguments, "--film")
    if not folder then return nil end
    return setmetatable({ folder = folder, rom_path = assert(Live.value(arguments, "--live-rom")),
        colour_mode = Live.value(arguments, "--live-colour") or "colour",
        first = tonumber(Live.value(arguments, "--film-first")) or 1, last = tonumber(Live.value(arguments, "--film-last")) }, Film)
end

function Film:path(form, index) return self.folder .. "/" .. string.format(form, index) end

-- Time stands still between two ticks, whatever drawing takes; each question for it moves it by a hair, so nothing waits for ever.
local function keep_game_time(film)
    local asked = 0
    love.timer.getTime = function()
        asked = asked + 1
        return film.player.ticks / TICKS_PER_SECOND + asked * 1e-7
    end
end

function Film:stage()
    local app = Live.stage(self)
    assert(love.window.setMode(Film.WIDTH, Film.HEIGHT, { depth = true, vsync = 0 }))
    self.player = { ticks = 0 }
    keep_game_time(self)
    self.story = coroutine.create(function() self:play() end)
    return app
end

-- Each tick of the player is noted, each fourth drawn.
function Film:meet(player)
    self.player, self.helped = player, player.helped
    local tick = player.tick
    function player.tick(own, ...)
        tick(own, ...)
        if not self.pipe then return end
        self:note()
        if own.ticks % Film.TICKS_PER_PICTURE == 0 then coroutine.yield() end
    end
end

function Film:write(kind, value) self.log:write(self.player.ticks, "\t", kind, "\t", value, "\n") end

-- Every room and story flag, and every help the player was given.
function Film:note()
    local app, player = self.app, self.player
    if not app.simulation or not app.room_session then return end
    local at = app.room_session.location
    local room = string.format("%02X(%d,%d)", at.map, at.room.x, at.room.z)
    if room ~= self.room then self.room = room self:write("room", room) end
    if app.progression then
        -- What a save brings with it happened long ago.
        local brought = not self.flags and self.first > 1
        self.flags = self.flags or {}
        for index = 0, 127 do
            local set = app.progression:get_script_flag(index).set
            if self.flags[index] ~= set then
                if set and not brought then self:write("flag", string.format("%02X.%d", math.floor(index / 8), index % 8)) end
                self.flags[index] = set
            end
        end
    end
    if player.helped ~= self.helped then self.helped = player.helped self:write("help", self.helped) end
end

-- A chapter begun again is filmed again, over the film of the try that went wrong.
function Film:begin(player, index)
    if self.pipe then self.pipe:close() self.log:close() end
    self.log = assert(io.open(self:path("%02d.log", index), "w"))
    self.pipe = assert(io.popen(ENCODE:format(Film.WIDTH, Film.HEIGHT, TICKS_PER_SECOND / Film.TICKS_PER_PICTURE,
        self:path("%02d.part.mp4", index)), "w"))
    self:write("chapter", index .. " " .. Run.chapters[index].name)
    self.room = nil
    -- A look at the title screen, then New Game.
    if index == 1 then
        for _ = 1, 180 do player:tick() end
        player:tick("z")
        player:tick()
    end
end

function Film:done(player, index)
    self:write("end", index)
    self.log:close()
    self.pipe:close()
    self.log, self.pipe = nil, nil
    assert(os.rename(self:path("%02d.part.mp4", index), self:path("%02d.mp4", index)))
    print(string.format("chapter %d of %d: %s, %d ticks", index, #Run.chapters, Run.chapters[index].name, player.ticks))
end

function Film:play()
    local ok, player, index = Run.play(self.app, { first = self.first, last = math.min(self.last or #Run.chapters, #Run.chapters),
        path = function(at) return self:path("%02d.save", at) end, meet = function(player) self:meet(player) end,
        begin = function(player, at) self:begin(player, at) end, done = function(player, at) self:done(player, at) end,
        stuck = function(_, at, problem) print(string.format("chapter %d: %s", at, problem)) end })
    print(string.format("%s chapter %d; healed %d times, given %d gold, magic filled %d times, a save loaded %d times",
        ok and "played to" or "stopped in", index, player.helped, player.given_gold, player.magic_given, player.loaded))
    self.failed = not ok
end

function Film:update()
    if self.waiting then return end
    local ok, problem = coroutine.resume(self.story)
    if not ok then print(debug.traceback(self.story, tostring(problem))) love.event.quit(1) return end
    if coroutine.status(self.story) == "dead" then love.event.quit(self.failed and 1 or 0) return end
    self.waiting = true
end

function Film:after_draw()
    if self.taking or not self.waiting then return end
    self.taking = true
    love.graphics.captureScreenshot(function(image)
        self.pipe:write(image:getString())
        image:release()
        self.waiting, self.taking = nil, nil
    end)
end

return Film
