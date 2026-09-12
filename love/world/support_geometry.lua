local SupportGeometry = {}

local EPSILON = 0.00001 -- Same inclusive-edge tolerance as the Godot topology reference.

local function on_segment(point, start, finish)
    local cross = (finish.x - start.x) * (point.z - start.z)
        - (finish.z - start.z) * (point.x - start.x)
    return math.abs(cross) <= EPSILON
        and point.x >= math.min(start.x, finish.x) - EPSILON
        and point.x <= math.max(start.x, finish.x) + EPSILON
        and point.z >= math.min(start.z, finish.z) - EPSILON
        and point.z <= math.max(start.z, finish.z) + EPSILON
end

function SupportGeometry.contains(points, point)
    if type(points) ~= "table" or #points < 3 then return false end
    local inside = false
    for index, current in ipairs(points) do
        local previous = points[index == 1 and #points or index - 1]
        if on_segment(point, previous, current) then return true end
        if (previous.z > point.z) ~= (current.z > point.z) then
            local crossing_x = (current.x - previous.x) * (point.z - previous.z)
                / (current.z - previous.z) + previous.x
            if point.x < crossing_x then inside = not inside end
        end
    end
    return inside
end

return SupportGeometry
