local Npc = require("love.assets.npc")
local Decoder = require("love.assets.npc_chest_scripts")
local MessageController = require("love.game.message_controller")

local Selftest = {}

function Selftest.run(rom)
    local indices = Npc.decode_chest_script_indices(rom)
    assert(indices.ok and #indices.script_indices == 26)
    local decoded = Decoder.decode(rom, indices.script_indices)
    assert(decoded.ok and #decoded.script_indices == 26)
    local messages, conversions = 0, 0
    for script_index, program in pairs(decoded.programs) do
        for _, instruction in ipairs(program.instructions) do
            messages = messages + (instruction.op == "message" and 1 or 0)
            conversions = conversions + (instruction.op == "change_into_empty_chest" and 1 or 0)
            if instruction.op == "message" then
                local began = MessageController.new():begin(instruction.bytes, 80)
                assert(began.ok, string.format("chest script %04x message: %s",
                    script_index, began.error or "unknown"))
            end
        end
    end
    assert(messages == 30 and conversions > 0 and not Decoder.decode(rom, { 0 }).ok)
    return true
end

return Selftest
