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
    return true
end

return Selftest
