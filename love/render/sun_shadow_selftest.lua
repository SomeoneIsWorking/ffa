-- Where shadows fall: the sun's map, what can shade a frame, a figure's own shadow and the walls only the sun sees.
local Projection = require("love.render.projection")
local StageCurtains = require("love.render.stage_curtains")
local SunShadow = require("love.render.sun_shadow")

local Selftest = {}

local function seen(matrix, x, y, z)
    local out = {}
    for index = 1, 3 do
        local row = matrix[index]
        out[index] = row[1] * x + row[2] * y + row[3] * z + row[4]
    end
    return out
end

local function near(a, b) return math.abs(a - b) < 1e-6 end

function Selftest.run()
    local light = SunShadow.OUTDOORS
    local projection = Projection.new({ x = 50, y = 0, z = 50 }, 1280, 720, 100)
    local land = { x0 = 0, x1 = 100, z0 = 0, z1 = 100, low = 0, high = 4 }
    local foot = SunShadow.footprint(light, projection, land)
    local view = SunShadow.view(light, { foot }, -4, 20)
    -- What lies on one ray of the sun lies on one spot of its map, the higher one nearer the sun.
    local ground, above = seen(view.matrix, 50, 0, 50), seen(view.matrix, 50 + 3 * light.x, 3, 50 + 3 * light.z)
    assert(near(ground[1], above[1]) and near(ground[2], above[2]) and above[3] < ground[3], "a ray meets one spot of the map")
    for _, corner in ipairs({ { 0, 0 }, { 1280, 0 }, { 0, 720 }, { 1280, 720 } }) do
        local across, up = projection.matrix[1], projection.matrix[2]
        local x = (corner[1] / 640 - 1 - across[4]) / across[1]
        local z = (1 - corner[2] / 360 - up[4]) / up[3]
        local at = seen(view.matrix, x, 0, z)
        assert(math.abs(at[1]) <= 1 and math.abs(at[2]) <= 1 and math.abs(at[3]) <= 1, "the map covers the frame")
    end
    assert(view.width <= 4096 and view.width / 48 % 2 == 0, "the map moves in whole steps")
    -- The sun is in the west: a hill there shades the frame, the same hill in the east does not, nor does one too low to reach it.
    local left = foot[1]
    local function hill(x, high) return { x0 = x, x1 = x + 2, z0 = 48, z1 = 52, low = 0, high = high } end
    local function reaches(box) return SunShadow.reaches({ light = light, footprints = { foot } }, box, { x = 0, y = 0, z = 0 }, 0) end
    assert(reaches(hill(left - 6, 10)), "a high hill in the west shades the frame")
    assert(not reaches(hill(left - 6, 2)), "a low one does not reach it")
    assert(not reaches(hill(foot[2] + 1, 10)), "one in the east shades away from it")
    -- A figure's shadow starts at its feet and falls east; a jumper's starts away from them.
    local anchor = { x = 50, y = 0, z = 50 }
    local turned = SunShadow.figure(light, view.matrix, anchor, anchor, Projection.UPRIGHT)
    local feet, head = seen(turned, 0, 0, 0), seen(turned, 0, Projection.UPRIGHT, 0)
    assert(near(feet[1], ground[1]) and near(feet[2], ground[2]), "a shadow starts at the feet")
    assert(head[1] > feet[1] and head[2] < feet[2], "it falls to the east and a little away from the camera")
    local leap = SunShadow.figure(light, view.matrix, { x = 50, y = Projection.UPRIGHT, z = 50 }, anchor, Projection.UPRIGHT)
    assert(seen(leap, 0, 0, 0)[1] > feet[1], "a jumper's shadow leaves the feet")
    -- One curtain in a cell's length where a ledge two high begins, a little inside it and under its top.
    local ledge = { height = function(_, x) return x >= 5 and 2 or 0 end }
    local cells = { { x = 4, z = 7 }, { x = 5, z = 7 } }
    local vertices = StageCurtains.vertices(ledge, cells, -2)
    assert(#vertices == 6, "one curtain closes one edge")
    for _, vertex in ipairs(vertices) do
        assert(vertex[1] > 5 and vertex[1] < 5.2 and vertex[2] >= 0 and vertex[2] < 2 and vertex[3] >= 7 and vertex[3] <= 8,
            "it hangs inside the edge")
    end
    return true
end

return Selftest
