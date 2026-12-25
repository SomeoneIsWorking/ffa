-- The programs of the graphics chip, each made once however many places draw with it: making one takes as long as many frames, so
-- those a file is sure to need it names beforehand, and the title screen makes them one by one.
local Shaders = {}

local made, named = {}, {}

function Shaders.of(source)
    made[source] = made[source] or love.graphics.newShader(source)
    return made[source]
end

function Shaders.later(source)
    named[#named + 1] = source
    return source
end

-- Makes one of the programs named that is not made yet.
function Shaders.warm()
    for _, source in ipairs(named) do
        if not made[source] then return Shaders.of(source) end
    end
end

function Shaders.release()
    for _, shader in pairs(made) do shader:release() end
    made = {}
end

return Shaders
