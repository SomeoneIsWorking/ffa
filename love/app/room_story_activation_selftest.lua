-- Every map-$00 area with an entry story activates through the shipping App and starts the story at
-- the pc its setup prefix hands over, for each pc the prefix can reach (issue 0167).
-- The room_story_* owner tests use fakes; this is the one place the real owners are composed (0157).
local App = require("love.app")
local Scripts = require("love.assets.room_scripts")
local Handoff = require("love.game.room_setup_handoff_selftest")
local RoomFlow = require("love.app.room_flow")

local Selftest = {}

local ROOM_WIDTH, ROOM_DEPTH = 10, 8

function Selftest.new_session(filesystem, rom)
    local app = App.new(filesystem)
    app.skips_opening = true
    app:load(rom)
    assert(app.rom_ready, app.error_message)
    app.input:keypressed("z")
    app:advance_title_screen()
    app.input:keyreleased("z")
    app:update(App.FIXED_STEP_SECONDS)
    assert(app.simulation, app.error_message)
    return app
end

-- A session nothing can hurt, for the walks that are about the way and not the monsters on it
-- (love/app/player_contact_selftest.lua is where the player is hurt).
function Selftest.unharmed(app)
    app.player_hurt = setmetatable({ is_active = function() return true end,
        tick = function() return { phase = "none", hidden = false } end }, { __index = app.player_hurt })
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

-- Acknowledges the active story's messages until it finishes.
function Selftest.finish_story(app)
    for frame = 1, 4000 do
        if not app.room_story_session or not app.room_story_session:is_active() then
            app.input:keyreleased("z")
            return
        end
        if frame % 30 == 0 then app.input:keypressed("z") elseif frame % 30 == 5 then app.input:keyreleased("z") end
        app:update(App.FIXED_STEP_SECONDS)
    end
    error("room story did not finish")
end

-- Activates the area with the flags set and answers which story pc started, or nil.
local function activate_with(filesystem, rom, position, flags)
    local app = Selftest.new_session(filesystem, rom)
    for index, value in pairs(flags) do assert(app.progression:set_script_flag(index, value).ok) end
    app.simulation.position = position
    local activated = RoomFlow.activate(app, true)
    assert(activated.ok, activated.error)
    local session = app.room_story_session
    return app, session and session.runner.frames[1].source_key
end

-- Room (7,3), script_03e8: at New Game wScriptFlags04.2 is clear and the guest jumps to 0e:50ad, so
-- the tower sinking at 0e:4fb6 and its sSET_ROOM_TILE writes do not run; with the flag set they do.
local function assert_tower(filesystem, rom, position)
    local app, entry = activate_with(filesystem, rom, position, {})
    local version = app.room_art_runtime.version
    assert(entry == 0x390AD, string.format("(7,3) at New Game must start at 0e:50ad, started %s", tostring(entry)))
    Selftest.finish_story(app)
    assert(app.room_art_runtime.version == version, "(7,3) at New Game must write no room tiles")
    app, entry = activate_with(filesystem, rom, position, { [34] = true })
    version = app.room_art_runtime.version
    assert(entry == 0x38FB6, "(7,3) with flag 04.2 set must start the tower sinking at 0e:4fb6")
    Selftest.finish_story(app)
    return app.room_art_runtime.version - version
end

function Selftest.run(filesystem, rom)
    local scripts = assert(Scripts.decode(rom, 0x00))
    local world = Selftest.new_session(filesystem, rom).world
    local areas, started, idle, unauthored, tiles = 0, 0, 0, {}, nil
    for index, record in ipairs(scripts.rooms) do
        if record.story_entries then
            local room_x, room_z = (index - 1) % 16, math.floor((index - 1) / 16)
            local position = Selftest.floor_in(world, room_x, room_z)
            if position then
                areas = areas + 1
                local tried = {}
                for _, handoff in ipairs(Handoff.handoffs(record)) do
                    if not tried[handoff.entry] then
                        tried[handoff.entry] = true
                        local _, entry = activate_with(filesystem, rom, position, handoff.flags)
                        local chosen = Scripts.entry_story(record, handoff.entry)
                        assert(chosen.ok, chosen.error)
                        local story = chosen.story
                        assert(entry == (story and handoff.entry or nil), string.format(
                            "area (%d,%d) handed $%x must start %s, started %s", room_x, room_z, handoff.entry,
                            story and string.format("$%x", handoff.entry) or "nothing", tostring(entry)))
                        if story then started = started + 1 else idle = idle + 1 end
                    end
                end
                if room_x == 7 and room_z == 3 then tiles = assert_tower(filesystem, rom, position) end
            else
                unauthored[#unauthored + 1] = string.format("(%d,%d)", room_x, room_z)
            end
        end
    end
    assert(areas > 0 and tiles and tiles > 0, "no story area has authored floor, so nothing was composed")
    print(string.format("room story activation: %d story areas start %d entries from the setup's hand-off pc and "
        .. "run nothing for %d; (7,3) skips the tower sinking at New Game and writes %d tiles with flag 04.2; "
        .. "no authored floor: %s", areas, started, idle, tiles,
        #unauthored > 0 and table.concat(unauthored, " ") or "none"))
    return true
end

return Selftest
