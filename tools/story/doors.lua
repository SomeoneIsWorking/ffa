-- How the scripted player goes through the sides of a castle's or a cave's room.
local LiveTiles = require("love.app.live_tiles")
local Slide = require("love.game.object_slide")

local Doors = {}

-- The four ways out of a castle's or a cave's room, in the order of its door bytes: where the player stands before the doorway.
local SIDES = {
    { key = "right", dx = 1, dz = 0, x = 8.5, z = 4 }, { key = "left", dx = -1, dz = 0, x = 1.5, z = 4 },
    { key = "up", dx = 0, dz = -1, x = 5, z = 1.5 }, { key = "down", dx = 0, dz = 1, x = 5, z = 7 },
}
for index, side in ipairs(SIDES) do side.index = index end

function Doors:side(index) return SIDES[index] end

function Doors:door_bytes(_, x, z)
    if x < 0 or z < 0 or not self:authored(x, z) then return nil end
    local record = self.app.room_session:record({ x = x, z = z })
    return record and record.doors and record.doors.bytes
end

function Doors:authored(x, z)
    return self.app.room_session:authors({ map = self:here().map, room = { x = x, z = z } })
end

-- FFA's door bytes: 2 and 12 lead to no room, 9 waits for the story to open it.
local SHUT, WALL = 9, { [2] = true, [12] = true }

function Doors:passable(x, z, index, byte)
    local here = self:here().room
    if here.x == x and here.z == z and math.floor(self.app.room_session.doors.states / 2 ^ (index - 1)) % 2 == 1 then
        return not WALL[byte]
    end
    return not WALL[byte] and byte ~= SHUT
end

-- Where before a side's doorway to stand: of its two rows or columns one may be a floor that runs back into the room.
function Doors:lane(side)
    local here, words = self:here().room, LiveTiles.words(self.app)
    local against = { right = "west", left = "east", up = "south", down = "north" }
    local x, z = side.dx > 0 and 9 or 0, side.dz > 0 and 7 or 0
    for _, more in ipairs({ 0, 1 }) do
        local at = side.dx ~= 0 and { x = x * 16 + 8, y = (3 + more) * 16 + 16 } or { x = (4 + more) * 16 + 8, y = z * 16 + 16 }
        if Slide.way(at, nil, side.key, words) == against[side.key] then
            -- The other one, by the hero's own middle or feet.
            local other = side.dx ~= 0 and { x = side.x, z = more == 0 and 4.5 or 3.5 } or { x = more == 0 and 5.5 or 4.5, z = side.z }
            return { x = here.x * 10 + other.x, z = here.z * 8 + other.z }
        end
    end
    return { x = here.x * 10 + side.x, z = here.z * 8 + side.z }
end

-- Straight at a side of the room, pressing its door open.
function Doors:press_through(side)
    local from = self:here()
    local x, z = from.room.x, from.room.z
    local function through() return not self:at(from.map, x, z) end
    local before = self:lane(side)
    for _ = 1, 8 do
        local off = self:walk(before, 0.3)
        if through() or not off or off <= 0.3 or not self:break_rock(before) then break end
    end
    local pressed, aside = 0, 0
    for tick = 1, 240 do
        if through() then break end
        if self:busy() then self:settle() end
        if through() then break end
        local at = self.app.simulation.position
        local dx, dz = before.x - at.x, before.z - at.z
        local off = side.dx ~= 0 and dz or dx
        if math.abs(off) > 0.1 and pressed <= tick then
            self:tick(side.dx ~= 0 and (off > 0 and "down" or "up") or (off > 0 and "right" or "left"))
            -- Half a doorway may be blocked: then straight on from here.
            local now = self.app.simulation.position
            if now.x == at.x and now.z == at.z then pressed = tick + 40 end
        else
            self:tick(side.key)
            local now = self.app.simulation.position
            if now.x == at.x and now.z == at.z and not through() and not self:busy() then
                aside = aside + 1
                local key = side.dx ~= 0 and (aside % 2 == 1 and "up" or "down") or side.dx == 0 and (aside % 2 == 1 and "left" or "right")
                for _ = 1, aside == 1 and 8 or 16 do self:tick(key) end
                pressed = tick + 40
            end
        end
    end
    if self:busy() then self:settle() end
    return through()
end

-- Stands by until the floor has carried the hero as far as it goes.
function Doors:drift()
    for _ = 1, 1200 do
        if not self.app.simulation.slide then return end
        if self:busy() then self:settle() end
        self:tick()
    end
end

-- Through a side of the room; false when it does not give way. A floor that carries what stands on it may lead out where the
-- straight way is barred.
function Doors:cross(side)
    if self:press_through(side) then self:drift() return true end
    local from = self:here()
    -- How far a place is from lying past that side: the floor may carry the hero on through the next room.
    local edge = side.dx ~= 0 and from.room.x * 10 + 5 + side.dx * 5.1 or from.room.z * 8 + 4 + side.dz * 4.1
    for _ = 1, 40 do
        local directions, short = self:path(function(at)
            return math.max(0, side.dx ~= 0 and (edge - at.x) * side.dx or (edge - at.z) * side.dz)
        end, 0, 24)
        if short or #directions == 0 then return false end
        self:follow(directions)
        if self:busy() then self:settle() end
        if not self:at(from.map, from.room.x, from.room.z) then self:drift() return true end
    end
    return false
end

-- Out of a house by the way out in its near wall.
function Doors:go_out(map, x, z)
    local from = self:where()
    if not self:cross(SIDES[4]) then self:fail("the way out is shut") end
    if not self:at(map, x, z) then self:fail("%s's way out does not lead to %02X(%d,%d)", from, map, x, z) end
    self:say("out of %s", from)
end

return function(Player) for name, body in pairs(Doors) do Player[name] = body end end
