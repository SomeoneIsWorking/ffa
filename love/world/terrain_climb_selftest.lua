-- Climb records connect two levels along their guest (source) path, the frame navigation queries in.
local Terrain = require("love.world.terrain")

local Selftest = {}

local function fixture(climb)
    local rows = {}
    for z = 0, 7 do
        rows[#rows + 1] = string.format("level-row %d  %s", z, z < 4 and "3 3 3 3 3 3 3 3 3 3"
            or "0 0 0 0 0 0 0 0 0 0")
    end
    local files = {
        ["root/00-00-00.terrain"] = table.concat(rows, "\n") .. "\n" .. climb .. "\n",
        ["root/00-map.terrain"] = "support ground level=0 wall=$00 projection=world 0 0 1 0 1 1 0 1\n",
        ["data/diorama/native-start.txt"] = "spawn 1 6 0\n",
    }
    return Terrain.from_filesystem({
        read = function(_, path) return assert(files[path], "missing fixture " .. path) end,
        exists = function(_, path) return files[path] ~= nil end,
        list = function() return { "00-00-00.terrain", "00-map.terrain" } end,
    }, "root")
end

local function crosses(world, x)
    return world:floor_for_step({ x = x, z = 4.03125 }, { x = x, z = 3.96875 })
end

function Selftest.run()
    -- The vine's guest path spans the level-3/level-0 boundary at z=4; its world path sits half a
    -- cell south, the way 00-07-05.terrain draws its vines.
    local world = fixture("climb 2.5 6  2.5 3   2.5 6.5  2.5 6.5   0 3  0.34")
    assert(crosses(world, 2.5) == 3, "a climb must connect its levels along the guest path")
    assert(world:floor_for_step({ x = 2.5, z = 3.96875 }, { x = 2.5, z = 4.03125 }) == 0,
        "a climb must be descendable along the guest path")
    assert(crosses(world, 5.5) == nil, "a climb must not connect levels away from its path")
    print("terrain climbs: the guest path connects levels 0 and 3 both ways; off the path stays a cliff")
    return true
end

return Selftest
