local Projection = {}
Projection.__index = Projection

local GROUND_SLOPE = 0.42
local HEIGHT_SLOPE = 0.85
local CENTRE_HEIGHT = 0.52

function Projection.new(camera, width, height, depth_extent)
    assert(width > 0 and height > 0 and depth_extent > 0)
    local scale = math.min(width / 24, height / 16)
    local horizontal = 2 * scale / width
    local ground_vertical = 2 * scale * GROUND_SLOPE / height
    local height_vertical = 2 * scale * HEIGHT_SLOPE / height
    local depth = 1 / depth_extent
    local matrix = {
        { horizontal, 0, -horizontal, horizontal * (camera.z - camera.x) },
        { -ground_vertical, height_vertical, -ground_vertical,
            1 - 2 * CENTRE_HEIGHT + ground_vertical * (camera.x + camera.z)
                - height_vertical * camera.y },
        { -HEIGHT_SLOPE * depth, -2 * GROUND_SLOPE * depth, -HEIGHT_SLOPE * depth,
            depth * (HEIGHT_SLOPE * (camera.x + camera.z) + 2 * GROUND_SLOPE * camera.y) },
        { 0, 0, 0, 1 },
    }
    return setmetatable({ width = width, height = height, scale = scale, matrix = matrix }, Projection)
end

function Projection:screen(position)
    local x, y, z = position.x, position.y, position.z
    local row_x, row_y = self.matrix[1], self.matrix[2]
    local clip_x = row_x[1] * x + row_x[2] * y + row_x[3] * z + row_x[4]
    local clip_y = row_y[1] * x + row_y[2] * y + row_y[3] * z + row_y[4]
    return (clip_x + 1) * self.width * 0.5, (1 - clip_y) * self.height * 0.5
end

return Projection
