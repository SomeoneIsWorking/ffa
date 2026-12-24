-- What an axe leaves behind: a tree falls and is gone in time, three felled at one stroke sound as one, and the sounds are sounds.
local TreeFelling = require("love.game.tree_felling")
local WoodSounds = require("love.game.wood_sounds")

local Selftest = {}

function Selftest.run()
    assert(TreeFelling.felled(0x0404) == "tree" and TreeFelling.felled(0x0405) == "tree" and TreeFelling.felled(0x0406) == "leaves" and not TreeFelling.felled(0x0030))
    local heard = {}
    local felling = TreeFelling.new(function(name) heard[#heard + 1] = name end)
    for row = 1, 3 do felling:strike(0, 5, row, "west", true, "tree") end
    felling:strike(8, 5, 5, "west", false, "tree")
    assert(#felling.falling == 3 and felling.falling[1].way_x == -1, "a tree falls away from the hero; what is no tree does not fall")
    for _ = 1, TreeFelling.GONE - 1 do felling:tick() end
    assert(#felling.falling == 3 and table.concat(heard, " ") == "chop crash", "one stroke sounds once: " .. table.concat(heard, " "))
    felling:tick()
    assert(#felling.falling == 0, "a felled tree never goes")
    felling:strike(0, 5, 6, "east", true, "leaves")
    for _ = 1, TreeFelling.CLEARED do felling:tick() end
    assert(#felling.falling == 0 and table.concat(heard, " ") == "chop crash swish", "cut leaves only swish: " .. table.concat(heard, " "))
    for _, name in ipairs({ "chop", "crash", "swish" }) do
        local loudest, samples = 0, WoodSounds[name]()
        for _, sample in ipairs(samples) do loudest = math.max(loudest, math.abs(sample)) end
        assert(loudest > 0.3 and loudest <= 1 and math.abs(samples[#samples]) < 0.1, name .. " is silent, or ends in a click")
    end
    return true
end

return Selftest
