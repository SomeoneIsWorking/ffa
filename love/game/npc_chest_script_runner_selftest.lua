local Runner = require("love.game.npc_chest_script_runner")

local Selftest = {}

function Selftest.run()
    local calls, flags = {}, {}
    local effects = { progression = { get_script_flag = function(_, index) return { ok = true, set = flags[index] == true } end },
        execute = function(_, command)
            calls[#calls + 1] = command
            if command.op == "if_flags" then return { ok = true, matched = true } end
            if command.op == "set_rng_bits" then flags[126], flags[127] = command.value % 2 == 1, command.value >= 2 end
            if command.op == "set_flag" then flags[command.index] = true end
            return { ok = true }
        end }
    local random = { next_byte = function() return 3 end }
    local decoded = { programs = {
        [0x438] = { instructions = { { op = "random" }, { op = "if_flags", conditions = { 0x85 }, target = 4 },
            { op = "call", target_script_index = 0x440 }, { op = "end" } } },
        [0x440] = { instructions = { { op = "give_item", operand = 0 }, { op = "change_into_empty_chest" },
            { op = "message", bytes = "\16\17", text_source = {} }, { op = "set_flag", operand = 0x49 }, { op = "end" } } }, } }
    local runner = Runner.new(decoded, effects, random)
    assert(runner.error == "" and runner:start(0x438).ok and runner:tick().last_event.op == "random")
    assert(runner:tick().state == Runner.RUNNING and runner:tick().state == Runner.RUNNING
        and runner:tick().state == Runner.RUNNING and runner:tick().state == Runner.WAITING_CONVERSION)
    assert(runner:confirm_chest_conversion().ok and runner:tick().state == Runner.WAITING_MESSAGE)
    assert(runner:acknowledge_message().ok)
    assert(runner:tick().state == Runner.RUNNING)
    assert(runner:tick().state == Runner.RUNNING and flags[0x49] and #calls > 0)
    assert(runner:tick().state == Runner.COMPLETED)
    return true
end

return Selftest
