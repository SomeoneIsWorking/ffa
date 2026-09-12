local Simulation = {}
Simulation.__index = Simulation

Simulation.STEP = 1 / 16
Simulation.FACING = {
    east = "east",
    west = "west",
    north = "north",
    south = "south",
}

function Simulation.new(start_position, navigation, obstruction)
    assert(start_position and navigation, "simulation requires authored start and navigation")
    return setmetatable({
        position = { x = start_position.x, y = start_position.y, z = start_position.z },
        facing = Simulation.FACING.south,
        walking = false,
        tick_count = 0,
        navigation = navigation,
        obstruction = obstruction,
    }, Simulation)
end

local function copy_position(position)
    return { x = position.x, y = position.y, z = position.z }
end

function Simulation:tick(actions)
    self.tick_count = self.tick_count + 1
    self.walking = false

    local destination = copy_position(self.position)
    local direction
    if actions.right then
        direction = Simulation.FACING.east
        destination.x = destination.x + Simulation.STEP
    elseif actions.left then
        direction = Simulation.FACING.west
        destination.x = destination.x - Simulation.STEP
    elseif actions.up then
        direction = Simulation.FACING.north
        destination.z = destination.z - Simulation.STEP
    elseif actions.down then
        direction = Simulation.FACING.south
        destination.z = destination.z + Simulation.STEP
    end

    if not direction then
        return false
    end
    self.facing = direction
    local floor = self.navigation:floor_for_step(self.position, destination)
    if floor == nil then
        return false
    end
    if self.obstruction and self.obstruction:blocks_step(destination, floor) then
        return false
    end
    destination.y = floor
    self.position = destination
    self.walking = true
    return true
end

function Simulation:apply_script_touch(position, direction)
    local facing = ({ [1] = Simulation.FACING.east, [2] = Simulation.FACING.west,
        [4] = Simulation.FACING.north, [8] = Simulation.FACING.south })[direction]
    if not facing or type(position) ~= "table" then return false end
    for _, axis in ipairs({ "x", "y", "z" }) do
        local value = position[axis]
        if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
            return false
        end
    end
    self.position = copy_position(position)
    self.facing, self.walking = facing, false
    return true
end

return Simulation
