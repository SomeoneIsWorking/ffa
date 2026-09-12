local Npc = require("love.assets.npc")
local Decoder = require("love.assets.npc_chest_scripts")

local Selftest = {}

function Selftest.run(rom)
    local indices = Npc.decode_chest_script_indices(rom)
    assert(indices.ok and #indices.script_indices == 26)
    local decoded = Decoder.decode(rom, indices.script_indices)
    assert(decoded.ok and #decoded.script_indices == 26)
    local messages, conversions = 0, 0
    for _, program in pairs(decoded.programs) do
        for _, instruction in ipairs(program.instructions) do
            messages = messages + (instruction.op == "message" and 1 or 0)
            conversions = conversions + (instruction.op == "change_into_empty_chest" and 1 or 0)
        end
    end
    assert(messages > 0 and conversions > 0 and not Decoder.decode(rom, { 0 }).ok)
    return true
end

return Selftest
