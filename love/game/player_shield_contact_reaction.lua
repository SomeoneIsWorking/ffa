-- The post-block reaction of FFA's `enemyCollisionHandling` player branch, bank03
-- `$469b..$46d0`. `love.game.player_shield_block` owns the *decision* to block a frontal
-- element-matching contact; this owner owns what the game does to the world once that decision
-- has been taken:
--
--   * the target's NPC runtime behavior delay (entry +1) and damage timer (entry +8) become 1;
--   * the target's object collision byte keeps its low nibble under class `$b0`;
--   * `pushObject` receives the player object direction byte with bit `$80` flipped;
--   * a push that moves the target writes the target's new object direction byte, moves it by its
--     object speed in the push direction, and sets bit `$40` of the *player's* direction byte.
--
-- The push itself is not re-implemented here: the playfield-boundary, source-tile and
-- movement/scale rules belong to `love.game.npc_motion`, which is the LÖVE owner of
-- bank00 `processPhysicsForObject`. bank00 `$0988` shows the third guest gate
-- (`checkNpcsForCollisions`) only reports an overlap into `secondaryCollisionHandling`, so it
-- never cancels a push and is deliberately not a gate here.

local NpcMotion = require("love.game.npc_motion")

local Reaction = {}

Reaction.PUSH_DIRECTION_FLAG = 0x80
Reaction.PLAYER_PUSHED_FLAG = 0x40
Reaction.TARGET_COLLISION_CLASS = 0xB0
Reaction.TARGET_BEHAVIOR_DELAY = 1
Reaction.TARGET_DAMAGE_TIMER = 1
Reaction.PUSH_PHASE = 0
local GRID = 8

local TARGET_BYTE_FIELDS = {
    "object_id", "direction", "collision_flags", "object_speed", "behavior_delay", "damage_timer",
}

local function failure(message)
    return { ok = false, error = message }
end

local function is_u8(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_finite(value)
    return type(value) == "number" and value == value and math.abs(value) < math.huge
end

-- bank03 $46b8: `getObjectDirection` then `xor A,$80`.
function Reaction.push_direction(player_direction)
    if not is_u8(player_direction) then return nil end
    if player_direction < Reaction.PUSH_DIRECTION_FLAG then
        return player_direction + Reaction.PUSH_DIRECTION_FLAG
    end
    return player_direction - Reaction.PUSH_DIRECTION_FLAG
end

-- bank03 $46a9: `getObjectCollisionFlags`, `and $0f`, `or $b0`.
function Reaction.target_collision_class(collision_flags)
    if not is_u8(collision_flags) then return nil end
    return collision_flags % 0x10 + Reaction.TARGET_COLLISION_CLASS
end

-- bank03 $46cb: `or $40` on the player's object direction byte.
function Reaction.player_pushed_direction(player_direction)
    if not is_u8(player_direction) then return nil end
    if math.floor(player_direction / Reaction.PLAYER_PUSHED_FLAG) % 2 == 1 then
        return player_direction
    end
    return player_direction + Reaction.PLAYER_PUSHED_FLAG
end

local function validated(input)
    if type(input) ~= "table" then
        return "shield contact reaction input must be a table"
    end
    local player, target = input.player, input.target
    if type(player) ~= "table" or not is_u8(player.direction) then
        return "shield contact reaction needs the player object direction byte"
    end
    if type(target) ~= "table" then
        return "shield contact reaction needs the contacted target"
    end
    for _, field in ipairs(TARGET_BYTE_FIELDS) do
        if not is_u8(target[field]) then
            return "shield contact reaction target " .. field .. " must be an unsigned byte"
        end
    end
    local position = target.position
    if type(position) ~= "table" or not is_finite(position.x) or not is_finite(position.y)
        or not is_finite(position.z) then
        return "shield contact reaction target position must be finite"
    end
    local source = target.source
    if type(source) ~= "table" or not is_u8(source.x) or not is_u8(source.y) then
        return "shield contact reaction target source coordinates must be unsigned bytes"
    end
    if type(input.floor_query) ~= "function" then
        return "shield contact reaction needs the authored floor query the push asks"
    end
    return nil
end

local function next_target(target)
    local reacted = {}
    for key, value in pairs(target) do
        reacted[key] = value
    end
    reacted.behavior_delay = Reaction.TARGET_BEHAVIOR_DELAY
    reacted.damage_timer = Reaction.TARGET_DAMAGE_TIMER
    reacted.collision_flags = Reaction.target_collision_class(target.collision_flags)
    return reacted
end

-- FFA asks for walls only on the 8px grid (00:0749), so a creature struck in the middle of a stride went across it into the wall,
-- and stood there for good. Here such a push asks at the two places of the grid the creature is between.
local function against_wall(target, direction, speed, floor_query)
    local source, position = target.source, target.position
    local across, along = "x", "y"
    if direction % 4 ~= 0 then across, along = "y", "x" end
    if source[across] % GRID == 0 then return false end
    local forward = (direction % 2 == 1 or direction == 8) and 1 or -1
    local line = (forward > 0 and math.floor(source[along] / GRID) or math.ceil(source[along] / GRID)) * GRID
    for _, beside in ipairs({ math.floor(source[across] / GRID) * GRID, math.ceil(source[across] / GRID) * GRID }) do
        local moves = { [across] = beside - source[across], [along] = line - source[along] }
        local from = { x = position.x + moves.x * NpcMotion.VOXEL_SIZE, y = position.y, z = position.z + moves.y * NpcMotion.VOXEL_SIZE }
        local to = { x = from.x, y = from.y, z = from.z }
        local axis = along == "x" and "x" or "z"
        to[axis] = to[axis] + forward * speed * NpcMotion.VOXEL_SIZE
        if floor_query(from, to) == nil then return true end
    end
    return false
end

-- Applies one contact reaction: the two timers and the collision class, then the push the guest
-- performs with the player's direction. The target's object direction, source pixels and authored
-- position move only when the push was not blocked, and the player's pushed bit is set only then.
function Reaction.apply(input)
    local error_message = validated(input)
    if error_message then return failure(error_message) end
    local target = input.target
    local reacted = next_target(target)
    local function floor_query(from, to) return input.floor_query(from, to, target.collision_flags) end
    local push_direction = Reaction.push_direction(input.player.direction)
    local step = NpcMotion.dispatch({
        direction = push_direction % 0x10,
        phase = Reaction.PUSH_PHASE,
        object_speed = reacted.object_speed,
        collision_flags = reacted.collision_flags,
        source = target.source,
        position = target.position,
        floor_query = floor_query,
    })
    if not step.ok then
        return failure("shield contact push failed: " .. step.error)
    end
    if against_wall(target, push_direction % 0x10, reacted.object_speed, floor_query) then
        step.source_pixels, step.position, step.movement = target.source, target.position, "authored_obstruction"
    end
    local moved = step.source_pixels.x ~= target.source.x or step.source_pixels.y ~= target.source.y
    if moved then
        reacted.direction = step.object_direction_byte
        reacted.source = step.source_pixels
        reacted.position = step.position
    end
    return {
        ok = true,
        target = reacted,
        player = { direction = moved and Reaction.player_pushed_direction(input.player.direction)
            or input.player.direction },
        push = {
            object_id = target.object_id,
            direction = push_direction,
            moved = moved,
            movement = step.movement,
            source_pixels = reacted.source,
            position = reacted.position,
        },
    }
end

return Reaction
