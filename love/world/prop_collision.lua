local PropCollision = {}
PropCollision.__index = PropCollision
PropCollision.VOXEL_SIZE = 1 / 16

local function is_finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

local function rounded_grid(value)
    return math.floor(value / PropCollision.VOXEL_SIZE + 0.5)
end

local function footprint_key(x, z)
    return string.format("%d,%d", x, z)
end

function PropCollision.new(props)
    local collision = setmetatable({ footprints = {} }, PropCollision)
    for _, entry in ipairs(props and props.entries or {}) do
        collision:_index_model(entry.model, entry.position)
    end
    return collision
end

function PropCollision:_index_model(model, anchor)
    if type(model) ~= "table" or type(anchor) ~= "table" then
        return
    end
    local half_x = model.size.x * PropCollision.VOXEL_SIZE * 0.5
    local half_z = model.size.y * PropCollision.VOXEL_SIZE * 0.5
    local anchor_x = rounded_grid(anchor.x - half_x)
    local anchor_y = rounded_grid(anchor.y)
    local anchor_z = rounded_grid(anchor.z - half_z)
    for _, voxel in ipairs(model.voxels or {}) do
        local grid_x = anchor_x + voxel.x
        local grid_y = anchor_y + voxel.z
        local grid_z = anchor_z + model.size.y - 1 - voxel.y
        local key = footprint_key(grid_x, grid_z)
        local vertical = self.footprints[key]
        if vertical then
            vertical.min_y = math.min(vertical.min_y, grid_y)
            vertical.max_y = math.max(vertical.max_y, grid_y)
        else
            self.footprints[key] = { min_y = grid_y, max_y = grid_y }
        end
    end
end

function PropCollision:blocks_step(destination, floor_level)
    if type(destination) ~= "table" or not is_finite(destination.x)
        or not is_finite(destination.y) or not is_finite(destination.z)
        or not is_finite(floor_level) then
        return false
    end
    local vertical = self.footprints[footprint_key(rounded_grid(destination.x),
        rounded_grid(destination.z))]
    if not vertical then
        return false
    end
    local floor_grid_y = rounded_grid(floor_level)
    return floor_grid_y >= vertical.min_y and floor_grid_y <= vertical.max_y
end

function PropCollision:occupied_footprint_count()
    local count = 0
    for _ in pairs(self.footprints) do
        count = count + 1
    end
    return count
end

return PropCollision
