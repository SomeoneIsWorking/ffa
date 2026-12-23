-- Plays every script of every built room to its end in the shipping App: entry, exit, all-killed, touch and talk
-- scripts, once with no story flag set and once with all of them. It takes minutes, so it is a tool and not part of
-- the selftest. Usage: luajit tools/play_room_scripts.lua MAP clear|set ["(x,z) name"], MAP in hex.
package.path = "./?.lua;./?/init.lua;" .. package.path
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local Presentation = require("love.app.presentation_assets")
local RoomArea = require("love.app.room_area")
local RoomFlow = require("love.app.room_flow")
local Runner = require("love.game.room_story_runner")
local Scripts = require("love.assets.room_scripts")
local WorldMapInstall = require("love.app.world_map_install")

local LIMIT = 40000
local wanted_map, set, wanted = tonumber(arg[1] or "", 16), arg[2] == "set", arg[3]
assert(wanted_map and (set or arg[2] == "clear"), "usage: play_room_scripts.lua MAP clear|set [\"(x,z) name\"]")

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
local rom = filesystem:read("third_party/FFA-Disassembly/rom.gb")

-- The decoded ROM is the same for every session this makes.
local decode, decoded = Presentation.decode, nil
Presentation.decode = function(...)
    decoded = decoded or decode(...)
    return decoded
end

local function new_app()
    local app = Activation.new_session(filesystem, rom)
    app.audio_session.tick = function() return { ok = true } end
    return app
end

local app, played, failed = new_app(), 0, 0

local function halted()
    local session = app.room_story_session
    return session and session.runner.state == Runner.HALTED
end

local function busy()
    return RoomFlow.script_running(app) or app.message_controller:is_active() or app.name_entry
        or app.shop_window and app.shop_window:is_open()
end

-- A press every twelfth tick answers messages, and a B now and then leaves a shop.
local function finish()
    for tick = 1, LIMIT do
        if not app.simulation or halted() or not busy() then return true end
        app.player_vitals.current_hp = app.player_vitals.max_hp
        if tick % 12 == 0 then
            app.input:keypressed(tick % 600 >= 540 and "x" or "z")
        elseif tick % 12 == 3 then
            app.input:keyreleased("z")
            app.input:keyreleased("x")
        end
        if app.name_entry and tick % 40 == 0 then app.input:keypressed("m") elseif tick % 40 == 4 then app.input:keyreleased("m") end
        if app.boss_fight then
            app.boss_fight.runtime.hp = 1
            app.boss_fight.runtime:hit(99)
        end
        app:update(App.FIXED_STEP_SECONDS)
    end
    return false
end

local function play(map, room, name, story, trigger)
    local where = string.format("%02X(%d,%d) %s", map, room.x, room.z, name)
    if wanted and not where:find(wanted, 1, true) then return end
    local ok, trace = xpcall(function()
        if not app.simulation then app = new_app() end
        app.reset_requested = false
        if set then for flag = 1, 126 do app.progression:set_script_flag(flag, true) end end
        local entry = app.world_maps:entry(map)
        local at = Activation.floor_in(entry.world, room.x, room.z)
        if not at then return end
        local loaded = app.room_session:load({ map = map, room = room })
        assert(loaded.ok, loaded.error)
        WorldMapInstall.install(app, entry)
        app.simulation:place(at)
        app.simulation.out_of_view, app.simulation.form, app.picture_room = false, "normal", nil
        assert(RoomArea.install(app, loaded.current).ok)
        app.room_story_session, app.room_story_events, app.name_entry, app.curtain = nil, nil, nil, false
        app.message_controller:reset()
        local started = RoomFlow.start_story(app, app.room_session.current, story, trigger)
        assert(started.ok, started.error)
        played = played + 1
        assert(finish(), "the script does not end")
    end, debug.traceback)
    if not ok then
        failed = failed + 1
        print(where, (trace:gsub("\nstack traceback.*", "")))
        app = new_app()
    end
end

local function stories(record, map)
    local list, seen = {}, {}
    local function add(name, story, trigger)
        local key = name:match("^%a+") .. tostring(story and story.source and story.source.rom_offset)
            .. tostring(trigger and trigger.player_facing)
        if story and Scripts.runs_story(story) and not seen[key] then
            seen[key] = true
            list[#list + 1] = { name = name, story = story, trigger = trigger }
        end
    end
    for index, source in ipairs(record.story_entries or {}) do
        add("entry" .. index, { source = source, programs = record.story_programs })
    end
    add("exit", record.exit_story)
    add("killed", record.all_enemies_defeated_story)
    for _, touch in ipairs(record.touch_scripts or {}) do
        for _, facing in ipairs({ 1, 2, 4, 8 }) do
            add(string.format("touch%02x/%d", touch.position, facing), touch.story,
                { player_facing = facing, collision_flags = 0xC9 })
        end
    end
    local loaded = app.room_session:load({ map = map, room = record.room })
    for _, actor in ipairs(loaded.ok and loaded.current.actors or {}) do
        local index = actor.definition and actor.definition.script_index or 0
        if index > 0 then
            add(string.format("npc%04x", index), Scripts.story_for_index(rom, index), { player_facing = 2, collision_flags = 0x81 })
        end
    end
    return list
end

local entry = assert(app.world_maps:entry(wanted_map), "that map is not built")
local records = {}
for _, record in pairs(app.room_session.scripts_by_map[wanted_map].rooms) do
    if entry.world:has_room(wanted_map, record.room) then records[#records + 1] = record end
end
table.sort(records, function(a, b)
    if a.room.z ~= b.room.z then return a.room.z < b.room.z end
    return a.room.x < b.room.x
end)
for _, record in ipairs(records) do
    for _, one in ipairs(stories(record, wanted_map)) do play(wanted_map, record.room, one.name, one.story, one.trigger) end
end
print(string.format("map $%02X, flags %s: %d scripts played, %d failed", wanted_map, arg[2], played, failed))
os.exit(failed == 0 and 0 or 1)
