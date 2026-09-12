local Program = require("love.assets.room_story_program")
local Runner = require("love.game.room_story_runner")

local Selftest = {}

local function effects(flags, player_step_complete)
    return { execute = function(_, command)
        if command.op == "if_flags" then return { ok = true, matched = flags[command.conditions[1]] == true } end
        if command.op == "set_flag" then flags[command.index] = true end
        if command.op == "clear_flag" then flags[command.index] = false end
        if command.op == "clear_status" then return { ok = true, cleared = command.mask } end
        if command.op == "set_music" then return { ok = true, music_request = command.request } end
        if command.op == "set_npc_types" then return { ok = true, table_index = command.table_index } end
        if command.op == "spawn_npc" then return { ok = true, column = command.column } end
        if command.op == "set_room_tile" then
            return { ok = true, tile = command.tile, x = command.x, y = command.y }
        end
        if command.op == "player_step" then
            return { ok = true, complete = player_step_complete ~= false, movement = "started" }
        end
        if command.op == "player_on_chocobo" then return { ok = true, form = "chocobo" } end
        if command.op == "player_on_chocobot" then return { ok = true, form = "chocobot" } end
        if command.op == "fade_to_black" or command.op == "flash_screen" or command.op == "shake_screen" then
            return { ok = true, complete = player_step_complete ~= false, kind = command.op }
        end
        return { ok = true }
    end, tick_player_step = function() return { ok = true, complete = true } end,
        tick_visual_effect = function() return { ok = true, complete = true } end }
end

local function decode(bytes)
    local root = { bank = 13, cpu_address = 0x4000, rom_offset = 0 }
    return root, assert(Program.decode_set(bytes, { root })).programs
end

function Selftest.run()
    local root, programs = decode(string.char(0x0B, 0xC9, 0x00, 0x00, 0xDA, 0x07, 0x00))
    local flags = {}
    local runner = Runner.new(programs, effects(flags))
    assert(runner.error == "")
    assert(runner:start(root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(runner:tick().last_event.op == "if_triggered_on")
    assert(runner:tick().last_event.op == "set_flag" and flags[7] == true)
    assert(runner:tick().state == Runner.COMPLETED)

    local skipped_root, skipped_programs = decode(string.char(0x0B, 0xC9, 0x00, 0x02, 0xDA, 0x07, 0x00))
    local skipped = Runner.new(skipped_programs, effects({}))
    assert(skipped:start(skipped_root, { collision_flags = 0x81, player_facing = 0 }).active)
    assert(skipped:tick().last_event.matched == false and skipped:tick().state == Runner.COMPLETED)

    local message_root, message_programs = decode(string.char(0x04, 0x10, 0x00, 0x00))
    local message = Runner.new(message_programs, effects({}))
    assert(message:start(message_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    local pending = message:tick()
    assert(pending.state == Runner.WAITING_MESSAGE and pending.pending.bytes == string.char(0x10))
    assert(message:acknowledge_message().state == Runner.RUNNING and message:tick().state == Runner.COMPLETED)

    local delay_root, delay_programs = decode(string.char(0xF0, 0x02, 0x00))
    local delay = Runner.new(delay_programs, effects({}))
    assert(delay:start(delay_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(delay:tick().state == Runner.WAITING_DELAY and delay:tick().delay_remaining == 1)
    assert(delay:tick().state == Runner.RUNNING and delay:tick().state == Runner.COMPLETED)
    local spawn_root, spawn_programs = decode(string.char(0xFC, 0x07, 0xFD, 0x02, 0x00))
    local spawn = Runner.new(spawn_programs, effects({}))
    assert(spawn:start(spawn_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(spawn:tick().last_event.effect.table_index == 7)
    assert(spawn:tick().last_event.effect.column == 2)
    assert(spawn:tick().state == Runner.COMPLETED)
    local tile_root, tile_programs = decode(string.char(0xB0, 0x2A, 0x04, 0x05, 0x00))
    local tile = Runner.new(tile_programs, effects({}))
    assert(tile:start(tile_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    local tile_event = tile:tick()
    assert(tile_event.last_event.effect.tile == 0x2A and tile_event.last_event.effect.x == 4
        and tile_event.last_event.effect.y == 5 and tile:tick().state == Runner.COMPLETED)
    local step_root, step_programs = decode(string.char(0x80, 0x00))
    local step = Runner.new(step_programs, effects({}))
    assert(step:start(step_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(step:tick().last_event.op == "player_step" and step:tick().state == Runner.COMPLETED)
    local pending_step = Runner.new(step_programs, effects({}, false))
    assert(pending_step:start(step_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(pending_step:tick().state == Runner.WAITING_PLAYER_STEP)
    assert(pending_step:tick().state == Runner.RUNNING and pending_step:tick().state == Runner.COMPLETED)
    local form_root, form_programs = decode(string.char(0xA0, 0x00))
    local form = Runner.new(form_programs, effects({}))
    assert(form:start(form_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(form:tick().last_event.effect.form == "chocobo"
        and form:tick().state == Runner.COMPLETED)
    local robot_root, robot_programs = decode(string.char(0xA1, 0x00))
    local robot = Runner.new(robot_programs, effects({}))
    assert(robot:start(robot_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(robot:tick().last_event.effect.form == "chocobot"
        and robot:tick().state == Runner.COMPLETED)
    local visual_root, visual_programs = decode(string.char(0xBD, 0x00))
    local visual = Runner.new(visual_programs, effects({}, false))
    assert(visual:start(visual_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(visual:tick().state == Runner.WAITING_VISUAL_EFFECT)
    assert(visual:tick().state == Runner.RUNNING and visual:tick().state == Runner.COMPLETED)
    local flash_root, flash_programs = decode(string.char(0xBF, 0x00))
    local flash = Runner.new(flash_programs, effects({}, false))
    assert(flash:start(flash_root, { collision_flags = 0xC9, player_facing = 0 }).active)
    assert(flash:tick().state == Runner.WAITING_VISUAL_EFFECT)
    assert(flash:tick().state == Runner.RUNNING and flash:tick().state == Runner.COMPLETED)
    return true
end

return Selftest
