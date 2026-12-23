-- The homing fire of functions 04-06 (01:57EC, 01:581E, 01:5903): whom it flies at, which of the sixteen
-- curves of fireHomingPatternPointers 01:5EDD it takes there, and how a curve's step lies on its direction.
local bit = require("bit")

local Homing = {}

local EAST, WEST, NORTH, SOUTH = 0x01, 0x02, 0x04, 0x08
-- notEnemyPushableOrBoss 01:57DE.
local TARGET_CLASSES = { [0x90] = true, [0xA0] = true, [0x20] = true }
Homing.STEP_TICKS = 2

local function has(value, mask) return bit.band(value, mask) ~= 0 end
local function signed(value)
    value = value % 0x100
    return value >= 0x80 and value - 0x100 or value
end

function Homing.is_target(object)
    local flags = object.collision_flags or 0
    return object.active ~= false and TARGET_CLASSES[flags - flags % 0x10] == true
end

-- call_01_5661 and its three siblings: the nearest object on one side of the player, the distance along the
-- side halved, so what lies straight ahead comes first. Of two as near, the later object is taken.
local function nearest(objects, player, axis, ahead)
    local across = axis == "x" and "y" or "x"
    local best, chosen = 0xFFFF, nil
    for _, object in ipairs(objects) do
        local along = object.source[axis] - player[axis]
        if (along >= 0) == ahead then
            along = math.floor(math.abs(along) / 2)
            local aside = object.source[across] - player[across]
            local distance = along * along + aside * aside
            if distance <= best then best, chosen = distance, object.target end
        end
    end
    return chosen
end

-- call_01_579c: before the player first, then behind. `objects` are { target, source } in object-ID order.
function Homing.pick(objects, player, facing)
    local axis = (has(facing, EAST) or has(facing, WEST)) and "x" or "y"
    local ahead = has(facing, EAST) or not has(facing, WEST) and not has(facing, NORTH)
    return nearest(objects, player, axis, ahead) or nearest(objects, player, axis, not ahead)
end

-- attackObjectFunction04 01:5806: it sets out the way the player faced.
function Homing.start_heading(direction)
    return direction % 0x10 * 0x11
end

-- attackObjectFunction05: the heading for the next curve (low nibble the way ahead, high nibble the side it
-- bends to) and the curve's index.
function Homing.aim(heading, source, target)
    local way = math.floor(heading / 0x10)
    local down = math.floor(target.y / 2) - math.floor(source.y / 2)
    local right = math.floor(target.x / 2) - math.floor(source.x / 2)
    local aside, ahead, near, far
    if has(way, EAST) then
        aside, ahead, near, far = -down, right, NORTH, SOUTH
    elseif has(way, WEST) then
        aside, ahead, near, far = down, -right, SOUTH, NORTH
    elseif has(way, NORTH) then
        aside, ahead, near, far = -right, -down, WEST, EAST
    else
        aside, ahead, near, far = right, down, EAST, WEST
    end
    aside, ahead = signed(aside), signed(ahead)
    local side = aside < 0 and far or near
    local width = math.abs(aside)
    local pattern
    if width >= ahead % 0x100 then
        pattern = math.floor(ahead / 4)
    elseif ahead < 0 then
        pattern = math.floor(-ahead / 8)
    else
        pattern = math.floor(width / 8)
    end
    if pattern == 0 then side = way end
    return way + side * 0x10, pattern
end

-- attackObjectFunction06: a curve's step is { e = ahead, d = aside }; returns dy, dx.
function Homing.step(heading, step)
    local side = math.floor(heading / 0x10)
    if has(heading, EAST) then return has(side, NORTH) and -step.d or step.d, step.e end
    if has(heading, WEST) then return has(side, SOUTH) and step.d or -step.d, -step.e end
    if has(heading, NORTH) then return -step.e, has(side, WEST) and -step.d or step.d end
    return step.e, has(side, EAST) and step.d or -step.d
end

return Homing
