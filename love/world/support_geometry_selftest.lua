local SupportGeometry = require("love.world.support_geometry")

local Selftest = {}

function Selftest.run()
    local concave = {
        { x = 0, z = 0 }, { x = 4, z = 0 }, { x = 4, z = 4 },
        { x = 3, z = 4 }, { x = 3, z = 1 }, { x = 1, z = 1 },
        { x = 1, z = 4 }, { x = 0, z = 4 },
    }
    assert(SupportGeometry.contains(concave, { x = 0.5, z = 2 })
        and SupportGeometry.contains(concave, { x = 2, z = 0 })
        and not SupportGeometry.contains(concave, { x = 2, z = 2 })
        and not SupportGeometry.contains(concave, { x = 4.5, z = 2 })
        and not SupportGeometry.contains({}, { x = 0, z = 0 }))
    local caps, sides = SupportGeometry.surfaces({ {
        name = "concave", level = 3, source_projected = true,
        points = { { x = 0, z = 0 }, { x = 2, z = 0 }, { x = 2, z = 1 },
            { x = 1, z = 1 }, { x = 1, z = 2 }, { x = 0, z = 2 } },
    } })
    local voxel_count = 0
    for _, cap in ipairs(caps) do
        voxel_count = voxel_count + cap.voxel_count
        assert(cap.y == 3 and cap.z0 >= 3 and cap.z1 <= 5)
        assert(not (cap.z0 >= 4 and cap.x0 >= 1), "concave hole gained a visible voxel")
    end
    assert(voxel_count == 3 * 16 * 16 and #caps == 32,
        "support cap runs must preserve the entire 1/16 source raster")
    assert(#sides == 8 * 16 and sides[1].y0 == 0 and sides[1].y1 == 3,
        "concave support sides must close every exposed voxel edge")
    local duplicate = SupportGeometry.surfaces({
        { level = 0, points = { { x = 0, z = 0 }, { x = 1, z = 0 },
            { x = 1, z = 1 }, { x = 0, z = 1 } } },
        { level = 0, points = { { x = 0, z = 0 }, { x = 1, z = 0 },
            { x = 1, z = 1 }, { x = 0, z = 1 } } },
    })
    assert(#duplicate == 16 and duplicate[1].voxel_count == 16,
        "identical world voxels must not render twice")
    return true
end

return Selftest
