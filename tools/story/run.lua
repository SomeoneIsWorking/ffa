-- One run through the story, chapter by chapter, with a save after each. Where the player gets stuck it does what a person does: it
-- loads the save from the chapter's start and tries again, and the run counts how often.
local Player = require("tools.story.player")
local Saves = require("tools.story.saves")
local chapters = require("tools.story.chapters")
local Diorama = require("love.render.diorama")

local Run = { TRIES = 4, chapters = chapters }

-- What the player itself counts and remembers from chapter to chapter.
local KEPT = { "ticks", "helped", "given_gold", "magic_given", "loaded" }

local function counts_of(player)
    local counts = {}
    for at, name in ipairs(KEPT) do counts[at] = player[name] or 0 end
    return counts
end

-- A place the picture has no room for the hero in ends the drawn game (issues 0239, 0241); a run draws nothing, so it asks each tick
-- and names every such place once.
local function ask_the_picture(player, app)
    local tick, named = player.tick, {}
    function player.tick(self, ...)
        tick(self, ...)
        local hero, session = app.simulation, app.room_session
        if not hero or not session or session:offstage() or not app.room_art_runtime then return end
        if Diorama.jump_anchors(app.world, hero, app.world:stage_at(hero.position), app.room_art_runtime:current()) then return end
        local at = string.format("%.4f %.4f %.4f up %s form %s", hero.position.x, hero.position.y, hero.position.z,
            tostring(hero.jump_height), tostring(hero.form))
        if not named[at] then
            named[at] = true
            self:say("NOT IN THE PICTURE on map %02X at %s", app.world_map, at)
        end
    end
    return player
end

-- `run`: path(index) of a chapter's save, or no path; first and last chapter; and what the caller wants to know of:
-- meet(player) for each new player, begin(player, index), done(player, index), stuck(player, index, problem).
function Run.play(app, run)
    local function meet(counts)
        local player = ask_the_picture(Player.new(app), app)
        for at, name in ipairs(KEPT) do player[name] = counts and counts[at] or player[name] or 0 end
        if run.meet then run.meet(player) end
        return player
    end
    local player = meet(run.first > 1 and Saves.load(app, run.path(run.first - 1)))
    if run.first > 1 then player:settle() end
    for index = run.first, run.last do
        for try = 1, Run.TRIES do
            if run.begin then run.begin(player, index) end
            local ok, problem = xpcall(function() chapters[index].play(player) end, function(fault)
                return type(fault) == "string" and fault:find("^STUCK") and fault or debug.traceback(fault)
            end)
            if ok then break end
            if run.stuck then run.stuck(player, index, problem) end
            if try == Run.TRIES or index == 1 or not run.path or not problem:find("^STUCK") then return false, player, index end
            -- The clock and the help go on; another moment to set out in is another turn of the game's dice.
            local counts = counts_of(player)
            counts[5] = counts[5] + 1
            for button in pairs(player.held) do app.input:keyreleased(button) end
            Saves.load(app, run.path(index - 1))
            player = meet(counts)
            player:settle()
            player:say("loads the save and tries again")
            for _ = 1, 41 * try do player:tick() end
        end
        if run.path and not player:ended() then Saves.write(app, run.path(index), counts_of(player)) end
        if run.done then run.done(player, index) end
    end
    return true, player, run.last
end

return Run
