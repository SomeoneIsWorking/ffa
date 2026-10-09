local Progression = require("love.game.progression")
local Message = require("love.game.message_controller")
local Events = require("love.game.room_story_events")
local Program = require("love.assets.room_story_program")
local Runner = require("love.game.room_story_runner")
local Session = require("love.game.room_story_session")

local Selftest = {}

function Selftest.run()
    local bytes = string.char(0xF8, 0x07, 0x04, 0x10, 0xBA, 0x12, 0x1A, 0x14, 0x11, 0x00, 0x00)
    local source = { bank = 13, cpu_address = 0x4000, rom_offset = 0 }
    local programs = assert(Program.decode_set(bytes, { source })).programs
    local progression = assert(Progression.new())
    local inventory = {}
    local status = { clear = function(_, mask) return { ok = true, cleared = mask } end }
    local events = Events.new(progression, inventory, status)
    local runner = Runner.new(programs, events)
    local player = { position = { x = 1, y = 0, z = 1 } }
    local message = Message.new()
    local world = { source_pixel_position = function() return { x = 16, y = 24, z = 16 } end }
    local shop = { open = function() error("this story opens no shop") end, is_open = function() return false end }
    local session = assert(Session.new(world, player, message, runner, shop))
    assert(session:start(source, { player_facing = 0, collision_flags = Session.TRIGGER_COLLISION_FLAGS }).started)
    assert(session:tick(0).state == Runner.RUNNING and events.music_requests[1] == 7)
    assert(session:tick(0).state == Runner.WAITING_MESSAGE and message:is_active())
    for frame = 1, 100 do assert(session:tick(frame % 2).ok) end
    assert(not session:is_active() or runner.state == Runner.COMPLETED)
    return true
end

return Selftest
