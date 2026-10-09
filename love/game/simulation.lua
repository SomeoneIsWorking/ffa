local Simulation = {}
Simulation.__index = Simulation
local PlayerForm = require("love.game.player_form")
local RoomObjectCollision = require("love.game.room_object_collision")
local Walkability = require("love.world.walkability")

Simulation.STEP = 1 / 16
Simulation.FACING = {
    east = "east",
    west = "west",
    north = "north",
    south = "south",
}

function Simulation.new(start_position, navigation, obstruction)
    assert(start_position and navigation, "simulation requires authored start and navigation")
    -- `poses` and `status` are the presentation handles App hands this container: `poses` is the
    -- decoded sprite set and `status` the authoritative wPlayerSpecialFlags owner. The render owners
    -- read both (love/render/player.lua) and nothing here reads them, so the simulation never derives
    -- presentation state of its own. A container with no status owner has no status bits.
    return setmetatable({
        position = { x = start_position.x, y = start_position.y, z = start_position.z },
        facing = Simulation.FACING.south,
        walking = false,
        form = PlayerForm.NORMAL,
        tick_count = 0,
        navigation = navigation,
        obstruction = obstruction,
    }, Simulation)
end

-- The authored map the player walks; a room load to another map rebinds it.
function Simulation:bind_world(navigation, obstruction)
    self.navigation, self.obstruction = navigation, obstruction
end

function Simulation:set_form(form)
    if not PlayerForm.is_valid(form) then
        return { ok = false, error = "unknown player form " .. tostring(form) }
    end
    if self.form == form then
        return { ok = true, changed = false, form = form,
            collision_flags = PlayerForm.source_collision_flags(form) }
    end
    if type(self.navigation.source_pixel_position) ~= "function"
        or type(self.navigation.room_position) ~= "function"
        or type(self.navigation.position_from_source) ~= "function" then
        return { ok = false, error = "player form transition has no source position owner" }
    end
    local source = self.navigation:source_pixel_position(self.position)
    local room = self.navigation:room_position(self.position)
    if not source or not room then
        return { ok = false, error = "player form transition has no source room projection" }
    end
    local snapped = RoomObjectCollision.snap_position_to_nearest_tile_8px(source)
    if not snapped.ok then return snapped end
    local projected = self.navigation:position_from_source(room, snapped.position)
    if not projected then
        return { ok = false, error = "player form transition snapped outside authored terrain" }
    end
    self.position = projected
    self.form, self.walking = form, false
    return { ok = true, changed = true, form = form,
        collision_flags = PlayerForm.source_collision_flags(form), position = self.position }
end

function Simulation:can_combat()
    return PlayerForm.can_combat(self.form)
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
    local floor = Walkability.floor_for_step(self.navigation, self.obstruction, self.position, destination)
    if floor == nil then
        return false
    end
    destination.y = floor
    self.position = destination
    self.walking = true
    return true
end

-- Puts the player at a position standing, keeping the facing (showPlayerAtTile 01:44A5 reuses it).
function Simulation:place(position)
    if type(position) ~= "table" then return false end
    for _, axis in ipairs({ "x", "y", "z" }) do
        local value = position[axis]
        if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
            return false
        end
    end
    self.position = copy_position(position)
    self.walking = false
    return true
end

function Simulation:apply_script_touch(position, direction)
    local facing = ({ [1] = Simulation.FACING.east, [2] = Simulation.FACING.west,
        [4] = Simulation.FACING.north, [8] = Simulation.FACING.south })[direction]
    if not facing or not self:place(position) then return false end
    self.facing = facing
    return true
end

return Simulation
