-- The western walls of whatever stands higher than the ground beside it. The camera never sees them, so a stage builds none, but the
-- sun would shine in under the tops without them. They hang a little inside the edge they close, and only cast shadows.
local StageCurtains = {}

local SAMPLES, INSET, UNDER, LEAST = 8, 1 / 8, 0.04, 0.3

-- `builder:height(x, z)` is the ground's height, `bottom` what lies off the plan.
function StageCurtains.vertices(builder, cells, bottom, pause)
    local vertices = {}
    local function curtain(x, z0, z1, low, high)
        x, high = x + INSET, high - UNDER
        local function add(y, z) vertices[#vertices + 1] = { x, y, z, 1, 1, 1, 1 } end
        add(low, z0); add(low, z1); add(high, z1); add(low, z0); add(high, z1); add(high, z0)
    end
    local function height(x, z)
        return math.max(bottom, builder:height(x, z))
    end
    for _, cell in ipairs(cells) do
        local before = {}
        for row = 0, SAMPLES - 1 do before[row] = height(cell.x - 0.5 / SAMPLES, cell.z + (row + 0.5) / SAMPLES) end
        for column = 0, SAMPLES - 1 do
            local first, low, high
            local x = cell.x + column / SAMPLES
            for row = 0, SAMPLES do
                local under, over
                if row < SAMPLES then
                    under, over = before[row], height(x + 0.5 / SAMPLES, cell.z + (row + 0.5) / SAMPLES)
                    before[row] = over
                    if over - under < LEAST then under, over = nil, nil end
                end
                if first and (under ~= low or over ~= high) then
                    curtain(x, cell.z + first / SAMPLES, cell.z + row / SAMPLES, low, high)
                    first = nil
                end
                if under and not first then first, low, high = row, under, over end
            end
        end
        if pause then pause() end
    end
    return vertices
end

return StageCurtains
