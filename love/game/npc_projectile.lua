local CollisionDirection = require("love.game.collision_direction")
local NpcProjectile = {}
NpcProjectile.__index = NpcProjectile

NpcProjectile.VOXEL_SIZE = 1 / 16
NpcProjectile.CARDINAL = 0x62
NpcProjectile.MELEE = 0x60
NpcProjectile.FREE_DIRECTION = 0x72
-- A companion's attacks (09:4041-4050): the same melee and straight paths, against the enemies.
NpcProjectile.FOLLOWER_MELEE = 0x38
NpcProjectile.FOLLOWER_CARDINAL = 0x3A
NpcProjectile.FOLLOWER_CLASS = 0x30

local PATHS = {
    [NpcProjectile.MELEE] = "melee", [NpcProjectile.FOLLOWER_MELEE] = "melee",
    [NpcProjectile.CARDINAL] = "cardinal", [NpcProjectile.FOLLOWER_CARDINAL] = "cardinal",
    [NpcProjectile.FREE_DIRECTION] = "free",
}

function NpcProjectile.path(definition)
    return PATHS[definition.collision_flags]
end

function NpcProjectile.is_follower_attack(definition)
    return definition.collision_flags - definition.collision_flags % 16 == NpcProjectile.FOLLOWER_CLASS
end

local function failure(message)
    return nil, message
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

-- On the ground plan a place lies on a picture pixel; its height is whatever the water or the ledge there has.
local function is_position(position)
    return type(position) == "table" and type(position.x) == "number"
        and type(position.y) == "number" and type(position.z) == "number"
        and position.x == position.x and position.y == position.y and position.z == position.z
        and math.abs(position.x) < math.huge and math.abs(position.y) < math.huge
        and math.abs(position.z) < math.huge and position.x * 16 == math.floor(position.x * 16)
        and position.z * 16 == math.floor(position.z * 16)
end

local function signed_byte(value)
    return value >= 0x80 and value - 0x100 or value
end

local function arithmetic_shift_right(value, count)
    return math.floor(signed_byte(value % 256) / (2 ^ count))
end

local function rotated_vector(vector, facing)
    if facing == 1 then
        return { x = vector.x, y = vector.y }
    elseif facing == 2 then
        return { x = -vector.x, y = -vector.y }
    elseif facing == 4 then
        return { x = -vector.y, y = vector.x }
    end
    return { x = vector.y, y = -vector.x }
end

local function byte_rotate_left(value)
    return (value * 2 + math.floor(value / 0x80)) % 256
end

local function quadrant_component(value)
    local quadrant = math.floor(value / 0x40) % 4
    return quadrant == 1 or quadrant == 2
end

-- Both arguments are source Y/X bytes; the decode compares them halved.
local function decode_free_direction(start_source, target_source)
    local start_y = math.floor(start_source.y / 2)
    local start_x = math.floor(start_source.x / 2)
    local target_y = math.floor(target_source.y / 2)
    local target_x = math.floor(target_source.x / 2)
    local y_delta = (target_y - start_y) % 256
    local x_delta = (target_x - start_x) % 256
    for _ = 1, 6 do
        if quadrant_component(y_delta) or quadrant_component(x_delta) then
            break
        end
        y_delta = byte_rotate_left(y_delta)
        x_delta = byte_rotate_left(x_delta)
    end
    return { x = arithmetic_shift_right(x_delta, 1), y = arithmetic_shift_right(y_delta, 1) }
end

local function free_movement_speed(vector)
    local doubled_y = math.abs(vector.y) * 2
    local doubled_x = math.abs(vector.x) * 2
    local magnitude_high = math.floor((doubled_y * doubled_y + doubled_x * doubled_x) / 256)
    local bucket = 4
    for _, threshold in ipairs({ 0x40, 0x31, 0x24, 0x19 }) do
        if magnitude_high >= threshold then
            break
        end
        bucket = bucket - 1
    end
    return 4 + bucket
end

-- `source_projector` is Terrain:source_pixel_position; only the free-direction decode reads the
-- source Y/X of the projectile and the player.
function NpcProjectile.create(definition, start_position, start_direction, owner_object_id,
    target_position, source_projector)
    if type(definition) ~= "table" or not definition.ok then
        return failure("projectile requires a valid decoded definition")
    end
    local collision_flags = definition.collision_flags
    local path = PATHS[collision_flags]
    if not path then
        return failure(string.format("projectile collision flags $%02x are outside the native paths",
            collision_flags or -1))
    end
    if not is_byte(definition.speed) or definition.speed == 0 then
        return failure("projectile speed is outside the FFA byte range")
    end
    if start_direction ~= 1 and start_direction ~= 2 and start_direction ~= 4 and start_direction ~= 8 then
        return failure("projectile direction is not an FFA cardinal direction")
    end
    if not is_position(start_position) then
        return failure("projectile position must be finite and 1/16 aligned")
    end
    local records = definition.pattern and definition.pattern.records or {}
    if type(records) ~= "table" or #records == 0 or type(records[1]) ~= "table"
        or type(records[1].vector) ~= "table" or records[1].vector.x == 0 then
        return failure("projectile pattern has no evidenced movement vector")
    end
    if path == "melee" and #records == 0 then
        return failure("melee projectile pattern has no decoded attack records")
    end
    local free_vector = { x = 0, y = 0 }
    local movement_speed = definition.speed
    if path == "free" then
        if not is_position(target_position) then
            return failure("free-direction projectile requires an aligned player position")
        end
        local start_source = type(source_projector) == "function" and source_projector(start_position)
        local target_source = type(source_projector) == "function" and source_projector(target_position)
        if not start_source or not target_source then
            return failure("free-direction projectile requires the projectile and player source pixels")
        end
        free_vector = decode_free_direction(start_source, target_source)
        movement_speed = free_movement_speed(free_vector)
    end
    return setmetatable({
        definition = definition,
        position = { x = start_position.x, y = start_position.y, z = start_position.z },
        direction = start_direction,
        movement_delay = 1,
        movement_speed = movement_speed,
        pattern_step = 0,
        active = true,
        owner_object_id = owner_object_id or -1,
        free_vector = free_vector,
        melee_records = records,
        melee_step = 1,
    }, NpcProjectile)
end

function NpcProjectile:_overlaps_player(player_position)
    if not is_position(player_position) then
        return false
    end
    local reach = (self.definition.size_pixels or 0) * NpcProjectile.VOXEL_SIZE
    return math.abs(self.position.x - player_position.x) <= reach
        and math.abs(self.position.z - player_position.z) <= reach
end

function NpcProjectile:_free_direction_step()
    local step = self.pattern_step % 8
    local y = (self.free_vector.y + step) % 256
    local x = (self.free_vector.x + step) % 256
    return { x = arithmetic_shift_right(x, 3), y = arithmetic_shift_right(y, 3) }
end

function NpcProjectile:_pattern_vector()
    return self.definition.pattern.records[1].vector
end

function NpcProjectile:_tick_melee(floor_query, player_position, owner_state)
    if type(owner_state) ~= "table" or not owner_state.ok then
        return failure("melee projectile requires its live NPC owner")
    end
    if not owner_state.active then
        self.active = false
        return { ok = true, phase = "owner_inactive" }
    end
    if self.melee_step > #self.melee_records then
        self.active = false
        return { ok = true, phase = "expired" }
    end
    local owner_position = owner_state.position
    if not is_position(owner_position) or not is_byte(owner_state.direction) then
        return failure("melee projectile owner state is malformed")
    end
    local owner_direction = CollisionDirection.leading(owner_state.direction)
    local vector = rotated_vector(self.melee_records[self.melee_step].vector, owner_direction)
    local destination = {
        x = owner_position.x + vector.x * NpcProjectile.VOXEL_SIZE,
        y = owner_position.y,
        z = owner_position.z + vector.y * NpcProjectile.VOXEL_SIZE,
    }
    local floor = floor_query(owner_position, destination)
    if floor == nil then
        self.active = false
        return { ok = true, phase = "blocked", position = self.position }
    end
    self.position = { x = destination.x, y = floor, z = destination.z }
    self.melee_step = self.melee_step + 1
    self.pattern_step = self.melee_step
    if self:_overlaps_player(player_position) then
        self.active = false
        return self:_hit_result(owner_direction)
    end
    if self.melee_step > #self.melee_records then
        self.active = false
    end
    return { ok = true, phase = "melee_moved", position = self.position,
        movement_delay = self.movement_delay, direction = owner_direction,
        owner_object_id = self.owner_object_id }
end

function NpcProjectile:_hit_result(direction)
    return { ok = true, phase = "hit_player", position = self.position,
        projectile_type = self.definition.projectile_type, power = self.definition.power,
        element = self.definition.element, status_effect = self.definition.status_effect,
        direction = direction, owner_object_id = self.owner_object_id }
end

function NpcProjectile:tick(floor_query, player_position, owner_state)
    if not self.active then
        return { ok = true, phase = "inactive" }
    end
    if type(floor_query) ~= "function" then
        return failure("projectile requires the authored floor query")
    end
    if self.movement_delay ~= 1 then
        self.movement_delay = (self.movement_delay - 1) % 256
        return { ok = true, phase = "waiting", movement_delay = self.movement_delay }
    end
    self.movement_delay = self.movement_speed
    local path = NpcProjectile.path(self.definition)
    if path == "melee" then
        return self:_tick_melee(floor_query, player_position, owner_state)
    end
    local vector
    if path == "free" then
        vector = self:_free_direction_step()
    else
        vector = rotated_vector(self:_pattern_vector(), self.direction)
    end
    self.pattern_step = (self.pattern_step + 1) % 256
    local destination = {
        x = self.position.x + vector.x * NpcProjectile.VOXEL_SIZE,
        y = self.position.y,
        z = self.position.z + vector.y * NpcProjectile.VOXEL_SIZE,
    }
    local floor = floor_query(self.position, destination)
    if floor == nil then
        self.active = false
        return { ok = true, phase = "blocked", position = self.position }
    end
    self.position = { x = destination.x, y = floor, z = destination.z }
    if self:_overlaps_player(player_position) then
        self.active = false
        return self:_hit_result(self.direction)
    end
    return { ok = true, phase = "moved", position = self.position,
        movement_delay = self.movement_delay }
end

return NpcProjectile
