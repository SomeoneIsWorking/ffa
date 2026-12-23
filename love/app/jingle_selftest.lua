-- A level-up and an ailment played by somebody who takes their time over every button, in the shipping App: neither
-- window waits for a press at one certain tick, and the place's song comes back after the jingle.
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local LevelUp = require("love.game.level_up")
local PlayerStatus = require("love.game.player_status")

local Selftest = {}
local SONG, SLOW = 7, 97

local function play(app, ticks, done)
    for tick = 1, ticks do
        if tick % SLOW == 0 then app.input:keypressed("z") elseif tick % SLOW == 4 then app.input:keyreleased("z") end
        app:update(App.FIXED_STEP_SECONDS)
        if done() then return tick end
    end
    return nil
end

function Selftest.run(filesystem, rom)
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    local audio = app.audio_session
    assert(audio:music_request(SONG).ok and app.progression:add_experience(40).ok)
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.level_up:is_active() and audio.jingle == LevelUp.FANFARE_MUSIC_REQUEST and audio.song == SONG)
    local back = play(app, 1000, function() return not audio.jingle end)
    assert(back and app.level_up:is_active(), "the song is back with the page after the fanfare")
    assert(play(app, 4000, function() return not app.level_up:is_active() end) and app.progression.level == 2,
        "a slow player gets through the level-up")
    assert(app.status_infliction:begin(PlayerStatus.POISON, 0).ok)
    assert(play(app, 2000, function() return app.player_status:has(PlayerStatus.POISON) end), "the ailment's window closes")
    assert(audio.jingle and audio.jingle ~= SONG)
    assert(play(app, 2000, function() return not audio.jingle end) and app.player_status.flags == 0 and audio.song == SONG,
        "the ailment's song ends with it")
    local log = audio:dispatch_log()
    local last
    for _, entry in ipairs(log) do if entry.kind == audio.MUSIC then last = entry.id end end
    assert(last == SONG, "the place's own song plays again")
    print("jingles: a slow player's level-up and ailment both end, and the place's song comes back after each")
    return true
end

return Selftest
