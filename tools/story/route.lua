-- How the scripted player finds its way between maps: rooms joined by doors, by stairs and cave mouths, and by open land.
-- What lies past the map it is on it only supposes; a way that turns out shut is struck out and another planned.
local Reach = require("love.game.navigation_reach")

local Route = {}

local KEY_DOOR = 5
-- A wall or a shut door whose other side is a way: the Mattock breaks it (love/app/npc_death_script.lua), or beating the
-- room's enemies opens it.
local WON, OTHER_SIDE = { [2] = true, [9] = true }, { 2, 1, 4, 3 }
local STEPS = { { 1, 0 }, { -1, 0 }, { 0, -1 }, { 0, 1 } }

local function name(map, x, z) return string.format("%02X(%d,%d)", map, x, z) end

-- Where a touch script takes the player: the last room it loads.
local function destination(touch)
    if touch.destination == nil then
        touch.destination = false
        for _, program in pairs(touch.story and touch.story.programs or {}) do
            for _, instruction in ipairs(program.instructions) do
                if instruction.op == "load_room" or instruction.room_x and instruction.map then
                    touch.destination = { map = instruction.map, x = instruction.room_x, z = instruction.room_y }
                end
            end
        end
    end
    return touch.destination or nil
end

function Route:record_of(map, x, z)
    local session = self.app.room_session
    if x < 0 or z < 0 or not session:authors({ map = map, room = { x = x, z = z } }) then return nil end
    local scripts = session.scripts_by_map[map]
    local ok, record = pcall(session.scripts_by_map and require("love.assets.room_scripts").record, scripts, { x = x, z = z })
    return ok and record or nil
end

-- What the player's feet come to on this map without a door: its rooms, and the tiles that lead off it.
function Route:flood()
    local start = self.app.simulation.position
    local function key(position) return Reach.key(position) end
    local seen, queue, head, rooms, touches = { [key(start)] = true }, { start }, 1, {}, {}
    local arrived = self:on_door(start)
    while head <= #queue do
        local position = queue[head]
        head = head + 1
        local room = self.app.world:room_position(position)
        rooms[room.x .. "," .. room.z] = true
        for _, direction in ipairs(Reach.DIRECTIONS) do
            local reached = self:step_from(position, direction)
            if reached and not seen[key(reached)] then
                seen[key(reached)] = true
                local door = self:on_door(reached)
                if door and door ~= arrived then
                    local at = self.app.world:room_position(reached)
                    touches[at.x .. "," .. at.z .. ":" .. door.position] = true
                else queue[#queue + 1] = reached end
            end
        end
    end
    return rooms, touches
end

-- The ways out of a room, as far as is known: { to = {map, x, z}, cost, side or touch }.
function Route:ways(map, x, z, here)
    local ways, record = {}, self:record_of(map, x, z)
    if not record then return ways end
    local bytes = record.doors and record.doors.bytes
    for index, step in ipairs(STEPS) do
        local nx, nz = x + step[1], z + step[2]
        local byte = bytes and bytes[index]
        local open = not bytes and not here or bytes and self:passable_on(map, x, z, index, byte)
        local beyond = (open or bytes and WON[byte]) and self:record_of(map, nx, nz)
        local back = beyond and beyond.doors and beyond.doors.bytes[OTHER_SIDE[index]]
        if open and beyond then
            local cost = byte == KEY_DOOR and (self:has("Key") and 8 or 1000) or 1
            ways[#ways + 1] = { to = { map, nx, nz }, cost = cost, side = bytes and index }
        elseif beyond and (back == 0 or back == 1) then
            ways[#ways + 1] = { to = { map, nx, nz }, cost = (byte == 9 or self:has("Mattok")) and 8 or 60, side = index, won = true }
        end
    end
    for _, touch in ipairs(record.touch_scripts or {}) do
        local to = destination(touch)
        if to and self:record_of(to.map, to.x, to.z) then
            ways[#ways + 1] = { to = { to.map, to.x, to.z }, cost = 8, touch = touch, from = { map, x, z } }
        end
    end
    return ways
end

function Route:passable_on(map, x, z, index, byte)
    if self:here().map == map then return self:passable(x, z, index, byte) end
    return byte ~= 2 and byte ~= 12 and byte ~= 9
end

-- The first way to take from here to the room, or nil.
function Route:plan(map, x, z, struck)
    local here = self:here()
    local start = name(here.map, here.room.x, here.room.z)
    local cost, from, open = { [start] = 0 }, {}, { { here.map, here.room.x, here.room.z } }
    local target = name(map, x, z)
    local rooms, touches
    if not self.app.room_session.doors then rooms, touches = self:flood() end
    while #open > 0 do
        local best = 1
        for index, node in ipairs(open) do if cost[name(unpack(node))] < cost[name(unpack(open[best]))] then best = index end end
        local node = table.remove(open, best)
        local at = name(unpack(node))
        if at == target then break end
        local function consider(way)
            local to = name(unpack(way.to))
            local total = cost[at] + way.cost
            if not struck[at .. (way.side or way.touch and "t" .. way.touch.position or to)] and (not cost[to] or total < cost[to]) then
                cost[to], from[to] = total, { at = at, way = way }
                open[#open + 1] = way.to
            end
        end
        if at == start and rooms then
            -- Open land is walked as a whole: every room it comes to, and every way off it.
            for reached in pairs(rooms) do
                local rx, rz = reached:match("^(%d+),(%d+)$")
                rx, rz = tonumber(rx), tonumber(rz)
                if reached ~= here.room.x .. "," .. here.room.z then
                    consider({ to = { node[1], rx, rz }, cost = math.abs(rx - here.room.x) + math.abs(rz - here.room.z), walk = true })
                end
            end
        end
        if rooms and node[1] == here.map then
            if rooms[node[2] .. "," .. node[3]] then
                for _, way in ipairs(self:ways(node[1], node[2], node[3], true)) do
                    if way.touch and touches[node[2] .. "," .. node[3] .. ":" .. way.touch.position] then consider(way) end
                end
            end
        else for _, way in ipairs(self:ways(node[1], node[2], node[3])) do consider(way) end end
    end
    if not cost[target] or cost[target] >= 1000 then return nil end
    local at, first = target, nil
    while at ~= start do first, at = from[at].way, from[at].at end
    -- A walk over open land leads on to its way off.
    if first and first.walk then
        local step = name(unpack(first.to))
        at = target
        while at ~= start and from[at].at ~= step do at = from[at].at end
        if at ~= start and from[at].way.touch then return from[at].way, step end
    end
    return first, start
end

-- Opens a side that looks shut: beats the room's enemies, then takes the Mattock to the wall.
function Route:win_door(index)
    local here, side = self:here().room, self:side(index)
    local function open() return math.floor(self.app.room_session.doors.states / 2 ^ (index - 1)) % 2 == 1 end
    self:clear()
    for try = 1, 4 do
        if open() then self:say("a hidden way opens") return true end
        self:walk({ x = here.x * 10 + side.x, z = here.z * 8 + side.z + (side.dx ~= 0 and (try % 2) * 0.5 - 0.5 or 0) }, 0.3)
        for _ = 1, 20 do self:tick(side.key) end
        self:tick(side.key, "s")
        for _ = 1, 90 do self:tick() end
        if self:busy() then self:settle() end
        if #self:enemies() > 0 then self:clear() end
    end
    return open()
end

-- To a room of any map.
function Route:go(map, x, z)
    local struck, cleared = {}, {}
    for _ = 1, 120 do
        if self:busy() then self:settle() end
        if self:at(map, x, z) then return true end
        local here = self:here()
        local at = name(here.map, here.room.x, here.room.z)
        local way, from = self:plan(map, x, z, struck)
        if not way then
            -- A room may open its doors to whoever beats its enemies.
            if #self:enemies() == 0 or cleared[at] then self:fail("no way is known to %s", name(map, x, z)) end
            cleared[at] = true
            self:clear()
            struck = {}
        elseif way.touch then
            local room = way.from
            local before = self:where()
            if not self:take(room[2], room[3], way.touch.x, way.touch.y) then
                struck[name(unpack(room)) .. "t" .. way.touch.position] = true
                self:say("(%d,%d) of %s leads nowhere", way.touch.x, way.touch.y, name(unpack(room)))
            else self:say("by the stairs of %s at (%d,%d)", name(unpack(room)), way.touch.x, way.touch.y) end
        elseif way.walk then self:enter(way.to[2], way.to[3])
        elseif way.won and not self:win_door(way.side) or not self:cross(self:side(way.side)) then
            struck[at .. way.side] = true
            self:say("door %d of %s stays shut", way.side, at)
        end
    end
    self:fail("lost on the way to %s", name(map, x, z))
end

return function(Player) for method, body in pairs(Route) do Player[method] = body end end
