-- The ending through the shipping App: script $019F after Julius, the scenes and credits it calls and the last
-- picture, to the halt FFA stays in until it is switched off (scriptOpCodeHalt 00:3A9B).
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local RoomFlow = require("love.app.room_flow")
local RoomLoad = require("love.app.room_load")
local Runner = require("love.game.room_story_runner")
local Scripts = require("love.assets.room_scripts")

local Selftest = {}
Selftest.SCRIPT = 0x019F
Selftest.LIMIT = 40000

-- The last room, with the ending's script just started.
function Selftest.begin(app, rom)
    -- Six minutes of synthesis are the audio tests' own matter.
    app.audio_session.tick = function() return { ok = true } end
    assert(RoomLoad.place(app, { map = 0x0F, room_x = 5, room_y = 0, tile_x = 8, tile_y = 9 }).ok)
    app.room_story_session = nil
    local started = RoomFlow.start_story(app, app.room_session.current, assert(Scripts.story_for_index(rom, Selftest.SCRIPT)))
    assert(started.ok, started.error)
end

function Selftest.step(app, tick)
    if tick % 12 == 0 then app.input:keypressed("z") elseif tick % 12 == 3 then app.input:keyreleased("z") end
    app:update(App.FIXED_STEP_SECONDS)
end

function Selftest.run(filesystem, rom)
    local app = Activation.new_session(filesystem, rom)
    Activation.finish_story(app)
    Selftest.begin(app, rom)
    local places, count, blank, sparkled, first, runner = {}, 0, false, false, nil, nil
    for frame = 1, Selftest.LIMIT do
        Selftest.step(app, frame)
        local location = app.room_session.location
        local place = string.format("%02X(%d,%d)", location.map, location.room.x, location.room.z)
        if not places[place] then places[place], count = true, count + 1 end
        if app.picture_room then
            blank = blank or not app.picture_room.picture
            local shown = app.picture_room.picture and table.concat(app.picture_room.picture.pixels)
            first, sparkled = first or shown, sparkled or shown ~= first
        end
        runner = app.room_story_session and app.room_story_session.runner
        if runner and runner.state == Runner.HALTED then
            assert(places["0F(5,5)"] and blank, "the words over black")
            assert(place == "07(0,1)" and app.picture_room.picture.version == 5, "the seedling sparkles in five steps")
            assert(sparkled and not first:sub(1, 160 * 16):find("[012]"),
                "the frames of the sparkle stay behind the letterbox")
            print(string.format("the ending: script $%04X plays %d scenes and the credits in %d ticks and stays at The End",
                Selftest.SCRIPT, count - 1, frame))
            return true
        end
    end
    error("the ending did not come to its halt")
end

return Selftest
