-- How to push one thing onto a tile: which way, how far, and from where, by a search over the room's half tiles. The pushed thing goes
-- where the hero could walk, and the hero must come to its other side without passing through it or its like.
local PushObject = require("love.app.push_object")
local Reach = require("love.game.navigation_reach")

local Boxes = {}

Boxes.STEPS = { right = { 1, 0 }, left = { -1, 0 }, up = { 0, -1 }, down = { 0, 1 } }

local WAYS = { { 1, 0, "right" }, { -1, 0, "left" }, { 0, -1, "up" }, { 0, 1, "down" } }

function Boxes.key(position) return math.floor(position.x * 2 + 0.5) .. " " .. math.floor(position.z * 2 + 0.5) end

local key = Boxes.key

local function on_grid(position)
    return { x = math.floor(position.x * 2 + 0.5) / 2, y = position.y, z = math.floor(position.z * 2 + 0.5) / 2 }
end

local function touches(things, position)
    for _, at in ipairs(things) do
        if math.abs(at.x - position.x) < 0.95 and math.abs(at.z - position.z) < 0.95 then return true end
    end
    return false
end

-- Every half tile of the room the hero comes to from `start` with `things` in the way.
local function reached(player, start, things, room)
    local seen, queue, head = { [key(start)] = start }, { start }, 1
    while head <= #queue do
        for _, direction in ipairs(Reach.DIRECTIONS) do
            local at = player:step_from(queue[head], direction)
            if at and not seen[key(at)] and math.floor(at.x / 10) == room.x and math.floor(at.z / 8) == room.z
                and not touches(things, at) then
                seen[key(at)] = at
                queue[#queue + 1] = at
            end
        end
        head = head + 1
    end
    return seen
end

-- The first straight push of the shortest way to bring `thing` to `goal`: { step x, step z, button, where it ends }; nil without a way.
function Boxes.next_push(player, thing, goal, room)
    local others = {}
    for _, other in ipairs(player.app.targets) do
        if other ~= thing and other.position and PushObject.is_pushable(other) then others[#others + 1] = other.position end
    end
    local first = { at = on_grid(thing.position), hero = on_grid(player.app.simulation.position) }
    local seen, queue, head, wanted = {}, { first }, 1, key(goal)
    while head <= #queue do
        local state = queue[head]
        head = head + 1
        if key(state.at) == wanted then
            local legs = {}
            while state.from do table.insert(legs, 1, state) state = state.from end
            local ends = legs[1]
            for _, leg in ipairs(legs) do
                if leg.way ~= legs[1].way then break end
                ends = leg
            end
            return ends and { ends.way[1], ends.way[2], ends.way[3], ends.at }
        end
        local things = { state.at }
        for _, other in ipairs(others) do things[#things + 1] = other end
        local stands = reached(player, state.hero, things, room)
        for _, way in ipairs(WAYS) do
            -- A push is a step of the hero's own that meets the thing, so the ground must bear that step too.
            local behind = stands[key({ x = state.at.x - way[1], z = state.at.z - way[2] })]
            local to = behind and player:step_from(behind, way[3]) and player:step_from(state.at, way[3])
            local name = to and key(to) .. way[3]
            if to and not seen[name] and not touches(others, to) then
                seen[name] = true
                queue[#queue + 1] = { at = to, hero = { x = to.x - way[1], y = to.y, z = to.z - way[2] }, from = state, way = way }
            end
        end
    end
    return nil
end

-- Whether a step toward `button` meets a thing that was put in its place.
function Boxes.before(player, button)
    local way, at = Boxes.STEPS[button], player.app.simulation.position
    for thing in pairs(player.placed or {}) do
        if thing.position then
            local x, z = thing.position.x - at.x, thing.position.z - at.z
            local ahead, aside = x * way[1] + z * way[2], math.abs(x * way[2]) + math.abs(z * way[1])
            if ahead > 0 and ahead < 1.2 and aside < 1.05 then return true end
        end
    end
    return false
end

-- The push straight at `goal`: along x first, along z first when `turned`.
function Boxes.straight(thing, goal, turned)
    local dx, dz = goal.x - thing.position.x, goal.z - thing.position.z
    local across = math.abs(dx) >= 0.1 and (not turned or math.abs(dz) < 0.1)
    if across then return { dx > 0 and 1 or -1, 0, dx > 0 and "right" or "left", goal } end
    return { 0, dz > 0 and 1 or -1, dz > 0 and "down" or "up", goal }
end

return Boxes
