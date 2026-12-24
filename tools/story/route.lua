-- How the scripted player finds its way between maps: rooms joined by doors, by stairs and cave mouths, and by open land.
-- What lies past the map it is on it only supposes; a way that turns out shut is struck out and another planned.
local Reach = require("love.game.navigation_reach")

local Route = {}

local KEY_DOOR = 5
-- A wall or a shut door whose other side is a way: a Mattock or the Morning Star breaks it (love/app/npc_death_script.lua), or beating the
-- room's enemies opens it.
local WON, OTHER_SIDE = { [2] = true, [9] = true }, { 2, 1, 4, 3 }
local STEPS = { { 1, 0 }, { -1, 0 }, { 0, -1 }, { 0, 1 } }

local function name(map, x, z) return string.format("%02X(%d,%d)", map, x, z) end

-- Where a touch script may take the player: every room it loads, for which of them it is can hang on the story.
local function destinations(touch)
    if touch.destinations == nil then
        touch.destinations = {}
        local known = {}
        for _, program in pairs(touch.story and touch.story.programs or {}) do
            for _, instruction in ipairs(program.instructions) do
                if instruction.op == "load_room" or instruction.room_x and instruction.map then
                    local to = { map = instruction.map, x = instruction.room_x, z = instruction.room_y }
                    to.name = name(to.map, to.x, to.z)
                    if not known[to.name] then known[to.name] = true touch.destinations[#touch.destinations + 1] = to end
                end
            end
        end
    end
    return touch.destinations
end

-- Steps on every floor plate of the room that changes one of its tiles: a stair may lie under one, and one may open the way to
-- another. False with none left.
function Route:step_on_plates(map, x, z)
    local stepped = false
    self.plates = self.plates or {}
    local function reached(touch)
        local plate = self:spot(x, z, touch.x, touch.y)
        local _, short = self:path(function(at) return math.max(math.abs(at.x - plate.x), math.abs(at.z - plate.z)) end, 0.5)
        return not short
    end
    local function step_on(touch)
        local plate = name(map, x, z) .. touch.position
        if self.plates[plate] or #destinations(touch) > 0 then return false end
        for _, program in pairs(touch.story and touch.story.programs or {}) do
            for _, instruction in ipairs(program.instructions) do
                if instruction.op == "set_room_tile" and reached(touch) then
                    self.plates[plate] = true
                    self:say("steps on the plate (%d,%d)", touch.x, touch.y)
                    self:switch(x, z, touch.x, touch.y, instruction.x, instruction.y)
                    return true
                end
            end
        end
        return false
    end
    local again = true
    while again do
        again = false
        for _, touch in ipairs(self:record_of(map, x, z).touch_scripts or {}) do again = step_on(touch) or again end
        stepped = stepped or again
    end
    return stepped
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
    -- The door one stands at leads on too: off it and on again.
    local begun = arrived and self.app.world:room_position(start)
    if begun then touches[begun.x .. "," .. begun.z .. ":" .. arrived.position] = true end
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

-- Whether open land walked before leads from this room: to a neighbour, or to the tile of a touch. Land not walked yet is
-- supposed to be all one.
function Route:land_leads(room, map, x, z, to)
    local known
    for _, land in ipairs(self.lands or {}) do
        if land.map == map and land.rooms[x .. "," .. z] then
            known = true
            if room and land.rooms[to] or not room and land.touches[x .. "," .. z .. ":" .. to] then return true end
        end
    end
    return not known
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
        if open and beyond and (bytes or here or self:land_leads(true, map, x, z, nx .. "," .. nz)) then
            local cost = byte == KEY_DOOR and (self:has("Key") and 8 or 1000) or 1
            ways[#ways + 1] = { to = { map, nx, nz }, cost = cost, side = bytes and index }
        elseif beyond and (back == 0 or back == 1) then
            ways[#ways + 1] = { to = { map, nx, nz }, cost = (byte == 9 or self:breaker()) and 8 or 60, side = index, won = true }
        end
    end
    for _, touch in ipairs(record.touch_scripts or {}) do
        for _, to in ipairs(destinations(touch)) do
            if self:record_of(to.map, to.x, to.z) and (bytes or here or self:land_leads(false, map, x, z, touch.position)) then
                ways[#ways + 1] = { to = { to.map, to.x, to.z }, cost = 8, touch = touch, from = { map, x, z },
                    mark = "t" .. touch.position .. to.name }
            end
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
    if not self.app.room_session.doors then 
        rooms, touches = self:flood()
        table.insert(self.lands, { map = here.map, rooms = rooms, touches = touches })
    end
    while #open > 0 do
        local best = 1
        for index, node in ipairs(open) do if cost[name(unpack(node))] < cost[name(unpack(open[best]))] then best = index end end
        local node = table.remove(open, best)
        local at = name(unpack(node))
        if at == target then break end
        local function consider(way)
            local to = name(unpack(way.to))
            local total = cost[at] + way.cost
            if not struck[at .. (way.side or way.mark or to)] and (not cost[to] or total < cost[to]) then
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
        if rooms and node[1] == here.map and rooms[node[2] .. "," .. node[3]] then
            for _, way in ipairs(self:ways(node[1], node[2], node[3], true)) do
                if way.touch and touches[node[2] .. "," .. node[3] .. ":" .. way.touch.position] then consider(way) end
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

-- Opens a side that looks shut: beats the room's enemies, unless the hero is to go `straight` on, then breaks the wall.
function Route:win_door(index, straight)
    local here, side = self:here().room, self:side(index)
    local function open() return math.floor(self.app.room_session.doors.states / 2 ^ (index - 1)) % 2 == 1 end
    -- One out of reach need not keep a secret wall shut.
    if not straight then self:fight(6000) end
    for try = 1, 8 do
        if open() then self:say("a hidden way opens") return true end
        self:walk({ x = here.x * 10 + side.x, z = here.z * 8 + side.z + (side.dx ~= 0 and (try % 2) * 0.5 - 0.5 or 0) }, 0.3)
        for _ = 1, 20 do self:tick(side.key) end
        local button, weapon = self:breaker()
        if weapon then self:equip(weapon) end
        self:tick(side.key, button)
        for _ = 1, 90 do self:tick() end
        if self:busy() then self:settle() end
        if not straight and self:threat(2) then self:fight(600) end
    end
    return open()
end

-- To a room of any map.
function Route:go(map, x, z)
    local struck, cleared, left = {}, {}, {}
    self.lands, self.plates = {}, {}
    local taken = {}
    for _ = 1, 120 do
        if self:busy() then self:settle() end
        if self:at(map, x, z) then return true end
        local here = self:here()
        local at = name(here.map, here.room.x, here.room.z)
        local way, from = self:plan(map, x, z, struck)
        local bytes = self:door_bytes(here.map, here.room.x, here.room.z)
        if not way and bytes and bytes[4] == 12 and not left[at] then
            -- Thrown back into a house: its front door, whose script leads out, is on no plan.
            left[at] = true
            self:cross(self:side(4))
        elseif not way then
            -- A room may open its doors to whoever beats its enemies.
            if #self:enemies() == 0 or cleared[at] then self:fail("no way is known to %s", name(map, x, z)) end
            cleared[at] = true
            self:clear()
            struck = {}
        elseif way.touch then
            local room = way.from
            local mark = at .. name(unpack(room)) .. way.touch.position
            taken[mark] = (taken[mark] or 0) + 1
            if taken[mark] > 6 then self:fail("walks in circles on the way to %s", name(map, x, z)) end
            local before = self:where()
            if not self:take(room[2], room[3], way.touch.x, way.touch.y)
                and not (self:at(unpack(room)) and self:break_rock(self:spot(room[2], room[3], way.touch.x, way.touch.y))
                    and self:take(room[2], room[3], way.touch.x, way.touch.y))
                and not (self:step_on_plates(unpack(room)) and self:take(room[2], room[3], way.touch.x, way.touch.y)) then
                -- A fight or a talk on the way may have kept the hero from it once.
                if taken[mark] > 1 then struck[name(unpack(room)) .. way.mark] = true end
                self:say("(%d,%d) of %s leads nowhere", way.touch.x, way.touch.y, name(unpack(room)))
            else
                -- A door may lead elsewhere at another time of the story; a blow may have thrown the hero onto other
                -- stairs, or back out where he came in.
                if not self:at(way.to[1], way.to[2], way.to[3]) and (taken[mark] > 4 or #destinations(way.touch) > 1) then
                    struck[name(unpack(room)) .. way.mark] = true
                end
                self:say("by the stairs of %s at (%d,%d)", name(unpack(room)), way.touch.x, way.touch.y)
            end
        elseif way.walk then self:enter(way.to[2], way.to[3])
        elseif way.won and not self:win_door(way.side) or not self:cross(self:side(way.side)) then
            -- Monsters may have kept the hero from an open one.
            local mark = "shut" .. at .. way.side
            taken[mark] = (taken[mark] or 0) + 1
            if way.won or taken[mark] > 1 then struck[at .. way.side] = true end
            self:say("door %d of %s stays shut", way.side, at)
        elseif not self:at(way.to[1], way.to[2], way.to[3]) then
            -- The floor carried the hero elsewhere: a door that does so again leads there.
            local mark = at .. way.side
            taken[mark] = (taken[mark] or 0) + 1
            if taken[mark] > 1 then struck[mark] = true end
        end
    end
    self:fail("lost on the way to %s", name(map, x, z))
end

-- From room to room of a map whose rooms join by doors, to the room (x, z).
function Route:travel(x, z)
    local map, shut, sides = self:here().map, {}, { self:side(1), self:side(2), self:side(3), self:side(4) }
    for _ = 1, 80 do
        local here = self:here()
        if here.map ~= map then self:fail("the way to (%d,%d) left the map", x, z) end
        if here.room.x == x and here.room.z == z then return true end
        local function name(rx, rz) return rx .. "," .. rz end
        local start = name(here.room.x, here.room.z)
        local seen, queue, head, found = { [start] = {} }, { { here.room.x, here.room.z } }, 1, nil
        while head <= #queue and not found do
            local rx, rz = queue[head][1], queue[head][2]
            head = head + 1
            local bytes = self:door_bytes(map, rx, rz)
            for index, side in ipairs(sides) do
                local nx, nz = rx + side.dx, rz + side.dz
                local at = name(nx, nz)
                if bytes and self:passable(rx, rz, index, bytes[index]) and not shut[name(rx, rz) .. side.key] and not seen[at]
                    and self:door_bytes(map, nx, nz) then
                    seen[at] = { from = name(rx, rz), side = side }
                    if nx == x and nz == z then found = at break end
                    queue[#queue + 1] = { nx, nz }
                end
            end
        end
        if not found then self:fail("no doors lead to %02X(%d,%d)", map, x, z) end
        local side
        while seen[found].from do side, found = seen[found].side, seen[found].from end
        if not self:cross(side) then
            shut[start .. side.key] = true
            self:say("the %s door of (%s) stays shut", side.key, start)
        end
    end
    self:fail("lost on the way to (%d,%d)", x, z)
end

return function(Player) for method, body in pairs(Route) do Player[method] = body end end
