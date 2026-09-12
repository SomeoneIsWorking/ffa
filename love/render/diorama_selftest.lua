local Diorama = require("love.render.diorama")

local Selftest = {}

function Selftest.run()
    local previous_love = love
    local polygons = {}
    local circles = {}
    love = { graphics = {
        clear = function() end,
        setColor = function() end,
        polygon = function(_, ...)
            polygons[#polygons + 1] = { ... }
        end,
        line = function() end,
        circle = function(_, x, y)
            circles[#circles + 1] = { x = x, y = y }
        end,
    } }
    local world = {
        cells = { { x = 0, z = 0, level = 0 } },
        support_caps = { { x0 = 0, x1 = 1, z0 = 2, z1 = 3, y = 2 } },
        project_position = function(_, source)
            assert(source.z == 0)
            return { x = source.x, y = 2, z = 2 }
        end,
    }
    Diorama.draw(world, { position = { x = 0, y = 2, z = 0 }, facing = "east" }, 800, 600)
    love = previous_love
    assert(#polygons == 2 and #circles == 2,
        "the production draw path must render both room cells and support caps")
    assert(math.abs(polygons[2][1] - 400) < 0.001
        and polygons[2][2] < polygons[1][2],
        "source-projected cap must be drawn at its raised presentation position")
    assert(circles[1].x == 400, "player must use the same projected camera coordinate")
    return true
end

return Selftest
