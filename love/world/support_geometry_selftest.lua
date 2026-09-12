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
    local caps = SupportGeometry.caps({ {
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
    local duplicate = SupportGeometry.caps({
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
