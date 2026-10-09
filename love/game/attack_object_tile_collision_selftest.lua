local AttackCollision = require("love.game.attack_object_tile_collision")
local Terrain = require("love.world.terrain")

local Selftest = {}

-- Room (7,5) at level 0; local cell (3,3) is the token under test.
local function world(blocked_token)
    local rows = {}
    for z = 0, 7 do
        local cells = {}
        for x = 0, 9 do cells[#cells + 1] = (x == 3 and z == 3) and blocked_token or "0" end
        rows[#rows + 1] = "level-row " .. z .. " " .. table.concat(cells, " ")
    end
    local files = {
        ["fixture/00-07-05.terrain"] = table.concat(rows, "\n") .. "\n",
        ["data/diorama/native-start.txt"] = "spawn 72.5 41.5 0\n",
    }
    return Terrain.from_filesystem({
        read = function(_, path) return assert(files[path], path) end,
        exists = function(_, path) return files[path] ~= nil end,
        list = function() return { "00-07-05.terrain" } end,
    }, "fixture")
end

function Selftest.run()
    local anchor = { x = 72, y = 0, z = 43 }
    -- Runtime (48,64) probes source tile (6,7), the authored cell (73.5, 43.5).
    local open = AttackCollision.new(world("0"), nil)
    local placed = open:preflight(0x4A, { x = 48, y = 64 }, anchor)
    assert(placed.ok and placed.allowed and placed.reason == "authored_ground"
        and placed.source_tile.x == 6 and placed.source_tile.y == 7
        and placed.authored_probe.x == 73.5 and placed.authored_probe.z == 43.5)

    local walled = AttackCollision.new(world("x0"), nil)
    local refused = walled:preflight(0x4A, { x = 48, y = 64 }, anchor)
    assert(refused.ok and not refused.allowed and refused.reason == "authored_ground",
        "an attack object must stop at authored blocked ground even on the level it shares")
    local free = walled:preflight(0x48, { x = 48, y = 64 }, anchor)
    assert(free.ok and free.allowed and free.reason == "no_collision_mode")
    local never = AttackCollision.new(world("0"), nil):preflight(0x4E, { x = 48, y = 64 }, anchor)
    assert(never.ok and not never.allowed and never.reason == "blocked_collision_mode")

    local propped = AttackCollision.new(world("0"), {
        blocks_step = function(_, position, floor) return position.x == 73.5 and floor == 0 end,
    })
    local behind_prop = propped:preflight(0x4A, { x = 48, y = 64 }, anchor)
    assert(behind_prop.ok and not behind_prop.allowed, "authored props stop an attack object")
    return true
end

return Selftest
