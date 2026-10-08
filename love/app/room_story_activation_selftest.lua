-- Every map-$00 area with an entry story activates through the shipping App and starts that story.
-- The room_story_* owner tests use fakes; this is the one place the real owners are composed (0157).
local App = require("love.app")
local Scripts = require("love.assets.map00_room_scripts")

local Selftest = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8

function Selftest.new_session(filesystem, rom)
    local app = App.new(filesystem)
    app:load(rom)
    assert(app.rom_ready, app.error_message)
    app.input:keypressed("z")
    app:advance_title_screen()
    app.input:keyreleased("z")
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.simulation, app.error_message)
    return app
end

function Selftest.floor_in(world, room_x, room_z)
    for z = room_z * ROOM_DEPTH + 1, room_z * ROOM_DEPTH + ROOM_DEPTH - 1, 0.5 do
        for x = room_x * ROOM_WIDTH + 1, room_x * ROOM_WIDTH + ROOM_WIDTH - 1, 0.5 do
            local y = world:floor_at({ x = x, z = z })
            if y then return { x = x, y = y, z = z } end
        end
    end
    return nil
end

function Selftest.run(filesystem, rom)
    local scripts = assert(Scripts.decode(rom))
    local started, unauthored = 0, {}
    for index, record in ipairs(scripts.rooms) do
        if record.story_source and record.story_programs then
            local room_x, room_z = (index - 1) % 16, math.floor((index - 1) / 16)
            local app = Selftest.new_session(filesystem, rom)
            local position = Selftest.floor_in(app.world, room_x, room_z)
            if position then
                app.simulation.position = position
                local activated = app:activate_room(true)
                assert(activated.ok, string.format("story area (%d,%d) failed activation: %s",
                    room_x, room_z, tostring(activated.error)))
                assert(app.room_story_session ~= nil,
                    string.format("story area (%d,%d) activated without starting its story", room_x, room_z))
                started = started + 1
            else
                unauthored[#unauthored + 1] = string.format("(%d,%d)", room_x, room_z)
            end
        end
    end
    assert(started > 0, "no story area has authored floor, so nothing was composed")
    print(string.format("room story activation: %d story areas start through the App; no authored floor: %s",
        started, #unauthored > 0 and table.concat(unauthored, " ") or "none"))
    return true
end

return Selftest
