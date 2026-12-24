local Simulation = {}
Simulation.__index = Simulation
local PlayerForm = require("love.game.player_form")
local RoomObjectCollision = require("love.game.room_object_collision")
local Slide = require("love.game.object_slide")
local Walkability = require("love.world.walkability")

Simulation.STEP = 1 / 16
Simulation.FACING = {
    east = "east",
    west = "west",
    north = "north",
    south = "south",
}
-- The guest's facing index (attack streams, projectile facing, a story's trigger A).
Simulation.FACING_INDEX = { east = 0, west = 1, north = 2, south = 3 }

local STEPS = {
    east = { x = Simulation.STEP, z = 0 },
    west = { x = -Simulation.STEP, z = 0 },
    north = { x = 0, z = -Simulation.STEP },
    south = { x = 0, z = Simulation.STEP },
}

-- The one direction a tick's actions move the player, east before west before north before south.
function Simulation.requested_facing(actions)
    if actions.right then return Simulation.FACING.east end
    if actions.left then return Simulation.FACING.west end
    if actions.up then return Simulation.FACING.north end
    if actions.down then return Simulation.FACING.south end
    return nil
end

-- A refused move request: the player turns and stands (00:07E0 moves the object by zero).
function Simulation:face(facing)
    self.facing, self.walking = facing, false
end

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
        -- setObjectSpeed for the player: source pixels a tick. 2 on a mount and under $88 SetFastMovement.
        speed = 1,
        navigation = navigation,
        obstruction = obstruction,
    }, Simulation)
end

-- The authored map the player walks and the water of it (love/world/water.lua) a chocoboat swims; a room load to
-- another map rebinds them.
function Simulation:bind_world(navigation, obstruction, water)
    self.navigation, self.obstruction, self.water = navigation, obstruction, water
end

-- What the player's form moves over, and what stands in its way there.
function Simulation:surface()
    if self.form == PlayerForm.CHOCOBOAT and self.water then return self.water, nil end
    return self.navigation, self.obstruction
end

function Simulation:_floor_for_step(destination)
    local surface, obstruction = self:surface()
    return Walkability.floor_for_step(surface, obstruction, self.position, destination)
end

-- snapObjectToNearestTile8: the player onto the 8px grid of its room.
function Simulation:snap_to_grid()
    local surface = self:surface()
    local source, room = surface:source_pixel_position(self.position), surface:room_position(self.position)
    if not source or not room then
        return { ok = false, error = "player snap has no source room projection" }
    end
    local snapped = RoomObjectCollision.snap_position_to_nearest_tile_8px(source)
    if not snapped.ok then return snapped end
    -- The guest lets an object stand half over an edge; here it stands on the ground beside, as at a shore the
    -- boat lands on.
    -- What only has a height, as a tree's foot does, is no ground: whoever were put there could not step off it.
    local projected, unwalked
    for _, aside in ipairs({ { 0, 0 }, { -8, 0 }, { 8, 0 }, { 0, -8 }, { 0, 8 } }) do
        local place = not projected and surface:position_from_source(room,
            { x = snapped.position.x + aside[1], y = snapped.position.y + aside[2] })
        if place and surface:ground_at(place) then projected = place else unwalked = unwalked or place or nil end
    end
    projected = projected or unwalked
    if not projected then
        return { ok = false, error = "player snapped outside authored terrain" }
    end
    self.position, self.stride = projected, nil
    return { ok = true }
end

-- A forced move of up to `pixels` source pixels toward `facing`, stopped by the first refused pixel and
-- by the edge of the room (a thrown player cannot leave it, 01:4A7C). Returns the pixels moved.
function Simulation:push(facing, pixels)
    local step, moved = STEPS[facing], 0
    self.tick_count = self.tick_count + 1
    self.facing, self.walking, self.stride, self.slide = facing, false, nil, nil
    local room = self.navigation.room_position and self.navigation:room_position(self.position)
    for _ = 1, pixels do
        local destination = { x = self.position.x + step.x, y = self.position.y, z = self.position.z + step.z }
        local floor = self:_floor_for_step(destination)
        if floor == nil then break end
        destination.y = floor
        local entered = room and self.navigation:room_position(destination)
        if room and (not entered or entered.x ~= room.x or entered.z ~= room.z) then break end
        self.position, moved = destination, moved + 1
    end
    return moved
end

-- Whether one step toward `facing` crosses into another room.
function Simulation:leaves_room(facing)
    local step, position = STEPS[facing], self.position
    local room = self.navigation:room_position(position)
    local entered = self.navigation:room_position({ x = position.x + step.x, y = position.y, z = position.z + step.z })
    return not room or not entered or entered.x ~= room.x or entered.z ~= room.z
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
    local before = self.form
    self.form = form
    local snapped = self:snap_to_grid()
    if not snapped.ok then
        self.form = before
        return snapped
    end
    self.walking, self.speed = false, form == PlayerForm.NORMAL and 1 or 2
    return { ok = true, changed = true, form = form,
        collision_flags = PlayerForm.source_collision_flags(form), position = self.position }
end

function Simulation:can_combat()
    return PlayerForm.can_combat(self.form)
end

local function copy_position(position)
    return { x = position.x, y = position.y, z = position.z }
end

local ACTIONS = { east = { right = true }, west = { left = true }, north = { up = true }, south = { down = true } }

-- What moves the player this tick. A tile that carries it wins; a step once begun is walked to the next line of the 8px
-- grid whatever the pad says (processPhysicsForObject 00:06AD), so the player always comes to stand on that
-- grid, where FFA's tiles are asked.
function Simulation:course(actions)
    return ACTIONS[self.slide or self.stride] or actions
end

-- The move `course` answered: whether the player moved.
function Simulation:walk(actions, pad)
    if self.slide then
        self.tick_count = self.tick_count + 1
        local facing, moved = Simulation.requested_facing(pad) or self.facing, false
        for _ = 1, Slide.SPEED do moved = self:_step(self.slide) or moved end
        self.facing, self.walking, self.stride = facing, false, nil
        return moved
    end
    local moved, way = self:tick(actions), Simulation.requested_facing(actions)
    local along = way and (way == "east" or way == "west") and self.position.x or self.position.z
    self.stride = moved and along * 16 % 8 ~= 0 and way or nil
    return moved
end

-- Asks the tiles at each line of the grid the player comes to, and wherever it stands. `word_at` as in Slide.way.
function Simulation:settle_slide(moved, word_at)
    if self.stride then return end
    local source = self.navigation:source_pixel_position(self.position)
    if not source then return end
    if self.slide and moved then
        local along = (self.slide == "east" or self.slide == "west") and source.x or source.y
        if along % 8 ~= 0 then return end
    end
    -- Two pixels a tick from between two lines would never meet the next one, and the ride would not end (00:09C5).
    local way = Slide.way(source, moved and self.slide or nil, self.facing, word_at)
    self.slide = way and ((way == "east" or way == "west") and source.x or source.y) % 8 == 0 and way or nil
end

-- One tick of the pad: `speed` pixels, stopped by the first refused one. Answers whether it moved.
function Simulation:tick(actions)
    self.tick_count = self.tick_count + 1
    self.walking = false

    local direction = Simulation.requested_facing(actions)
    if not direction then
        return false
    end
    local moved = self:_step(direction)
    for _ = 2, moved and self.speed or 1 do
        if not self:_step(direction) then break end
    end
    return moved
end

function Simulation:_step(direction)
    local step = STEPS[direction]
    local destination = { x = self.position.x + step.x, y = self.position.y, z = self.position.z + step.z }
    self.facing = direction
    local floor = self:_floor_for_step(destination)
    if floor == nil then
        return false
    end
    destination.y = floor
    self.position = self.navigation.inside and self.navigation:inside(destination) or destination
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
    self.walking, self.stride, self.slide = false, nil, nil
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
