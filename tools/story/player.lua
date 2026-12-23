-- A scripted player for the shipping App: it only presses keys. It finds its way over the ground the movement owner walks,
-- fights what stands in its way, reads messages, and counts whatever help it is given. tools/play_story.lua gives it its route.
local App = require("love.app")
local BossFight = require("love.app.boss_fight")
local Reach = require("love.game.navigation_reach")
local RoomFlow = require("love.app.room_flow")
local Simulation = require("love.game.simulation")

local Player = {}
Player.__index = Player

local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }
Player.BUTTONS = { "up", "down", "left", "right", "z", "x", "c", "m", "v" }

function Player.new(app)
    -- Sound takes most of a tick and nothing here listens.
    app.audio_session.tick = function() return { ok = true } end
    return setmetatable({ app = app, ticks = 0, held = {}, helped = 0, deaths = 0, log = {}, read = {} }, Player)
end

function Player:where()
    local location = self.app.room_session and self.app.room_session.location
    if not location then return "nowhere" end
    local at = self.app.simulation and self.app.simulation.position
    local source = at and not location.offstage and self.app.world:source_pixel_position(at)
    return string.format("%02X(%d,%d)%s", location.map, location.room.x, location.room.z,
        source and string.format(" (%d,%d)", source.x, source.y) or "")
end

function Player:say(...)
    print(string.format("%7d  %-20s %s", self.ticks, self:where(), string.format(...)))
end

function Player:fail(...)
    error(string.format("STUCK at %s after %d ticks: %s", self:where(), self.ticks, string.format(...)), 0)
end

-- Holds exactly these buttons for one tick.
function Player:tick(...)
    local wanted = {}
    for _, button in ipairs({ ... }) do wanted[button] = true end
    for _, button in ipairs(Player.BUTTONS) do
        if wanted[button] and not self.held[button] then self.app.input:keypressed(button)
        elseif self.held[button] and not wanted[button] then self.app.input:keyreleased(button) end
    end
    self.held = wanted
    self.app:update(App.FIXED_STEP_SECONDS)
    self.ticks = self.ticks + 1
    self:watch()
end

-- Help is counted: a hero about to die is healed and the story goes on.
function Player:watch()
    local vitals = self.app.player_vitals
    if not self.app.simulation or not vitals then return end
    if vitals.current_hp <= 0 then
        self:fail("the hero died, with %d HP a moment before", self.last_hp or 0)
    end
    self.last_hp = vitals.current_hp
    if vitals.current_hp <= math.max(12, vitals.max_hp * 0.25) then
        vitals.current_hp = vitals.max_hp
        self.helped = self.helped + 1
    end
end

-- What owns the game instead of the player's feet.
function Player:busy()
    local app = self.app
    if not app.simulation then return "title" end
    if app.name_entry then return "names" end
    if app.shop_window and app.shop_window:is_open() then return "shop" end
    if app.message_controller:is_active() then return "message" end
    if RoomFlow.script_running(app) then return "story" end
    if app.level_up and app.level_up.is_active and app.level_up:is_active() then return "level up" end
    return nil
end

-- Reads and waits until the player can walk again.
function Player:settle(limit)
    local free = 0
    for tick = 1, limit or 12000 do
        local busy = self:busy()
        free = busy and 0 or free + 1
        if free > 4 then return true end
        if busy == "names" then
            if tick % 40 == 20 then self:tick("z") elseif tick % 40 == 0 then self:tick("m") else self:tick() end
        elseif busy == "shop" then
            self:tick(tick % 12 == 0 and "x" or nil)
        elseif busy then
            self:tick(tick % 12 == 0 and "z" or nil)
        else
            self:tick()
        end
    end
    self:fail("the game does not come back from its %s", tostring(self:busy()))
end

local function key(position) return Reach.key(position) end

-- The tile whose script leads elsewhere that a place is on: a door, stairs, a cave mouth.
function Player:on_door(position)
    local app = self.app
    local room, at = app.world:room_position(position), app.world:source_pixel_position(position)
    local record = room and at and app.room_session:record(room)
    for _, touch in ipairs(record and record.touch_scripts or {}) do
        if at.x >= touch.x * 16 and at.x <= touch.x * 16 + 16 and at.y >= touch.y * 16 + 8 and at.y <= touch.y * 16 + 24
            and self:leads_away(touch) then return touch end
    end
    return nil
end

function Player:leads_away(touch)
    if touch.leads == nil then
        touch.leads = false
        for _, program in pairs(touch.story and touch.story.programs or {}) do
            for _, instruction in ipairs(program.instructions) do
                if instruction.room_x then touch.leads = true end
            end
        end
    end
    return touch.leads
end

-- The nearest place `goal(position)` accepts, over the half-cell steps the movement owner walks, as directions.
function Player:path(goal)
    local app = self.app
    local start = app.simulation.position
    if goal(start) then return {} end
    local seen, queue, head = { [key(start)] = {} }, { start }, 1
    local arrived = self:on_door(start) -- stepping off the door one came by is no way through it
    local function shut(position)
        local door = self:on_door(position)
        return door and door ~= arrived
    end
    while head <= #queue do
        local position = queue[head]
        head = head + 1
        for _, direction in ipairs(Reach.DIRECTIONS) do
            local probe = Simulation.new(position, app.world, app.prop_collision)
            probe.form = app.simulation.form
            local moved = true
            for _ = 1, Reach.LATTICE_TICKS do
                if not probe:tick({ [direction] = true }) then moved = false break end
            end
            local reached = probe.position
            local name = key(reached)
            if moved and not seen[name] and (goal(reached) or not shut(reached)) then
                seen[name] = { from = key(position), direction = direction }
                if goal(reached) then
                    local directions = {}
                    while seen[name].from do
                        table.insert(directions, 1, seen[name].direction)
                        name = seen[name].from
                    end
                    return directions
                end
                queue[#queue + 1] = reached
            end
        end
    end
    return nil, #queue
end

-- The live enemies of the room and the parts of its boss.
function Player:enemies()
    local app, found = self.app, {}
    for _, object in ipairs(BossFight.objects(app, true)) do
        local boss = object.boss
        local class = object.collision_flags and math.floor(object.collision_flags / 16)
        if object.position and (boss or class == 0x9 or object.hostile) and (object.current_hp or 1) > 0 and not object.dead
            and not object.out_of_view then
            found[#found + 1] = object
        end
    end
    return found
end

local function offset(from, to) return to.x - from.x, to.z - from.z end

-- One tick of fighting `enemy`: line up with it, come near, face it and strike.
function Player:strike(enemy, tick)
    local dx, dz = offset(self.app.simulation.position, enemy.position)
    local across = math.abs(dx) > math.abs(dz)
    local toward = across and (dx > 0 and "right" or "left") or (dz > 0 and "down" or "up")
    local off = across and dz or dx
    local aside = across and (dz > 0 and "down" or "up") or (dx > 0 and "right" or "left")
    local distance = math.max(math.abs(dx), math.abs(dz))
    if math.abs(off) > 0.45 then self:tick(aside)
    elseif distance > 1.7 then self:tick(toward)
    elseif distance < 0.9 and tick % 24 < 6 then self:tick(OPPOSITE[toward])
    elseif tick % 14 == 0 then self:tick(toward, "z")
    else self:tick(tick % 14 > 11 and toward or nil) end
end

-- Fights until the room holds no enemy, or `done()`.
function Player:fight(limit, done)
    for tick = 1, limit or 6000 do
        if done and done() then return true end
        if self:busy() then self:settle() end
        local nearest, least
        for _, enemy in ipairs(self:enemies()) do
            local dx, dz = offset(self.app.simulation.position, enemy.position)
            local far = math.abs(dx) + math.abs(dz)
            if not least or far < least then nearest, least = enemy, far end
        end
        if not nearest then
            if not done then return true end
            self:tick()
        else
            self:strike(nearest, tick)
        end
    end
    return false
end

function Player:here() return self.app.room_session.location end

function Player:at(map, x, z)
    local location = self:here()
    return location.map == map and (not x or location.room.x == x and location.room.z == z)
end

-- The middle of a room's tile, where the player stands on it.
function Player:spot(x, z, tile_x, tile_y)
    return { x = x * 10 + tile_x + 0.5, z = z * 8 + tile_y + 0.5 }
end

-- One half-cell step; false when the player did not come to where it leads.
function Player:step(direction)
    local start = self.app.simulation.position
    for _ = 1, Reach.LATTICE_TICKS do
        self:tick(direction)
        if self:busy() then return false end
    end
    local at = self.app.simulation.position
    return math.abs(at.x - start.x) + math.abs(at.z - start.z) >= 0.49
end

function Player:threat(reach)
    for _, enemy in ipairs(self:enemies()) do
        local dx, dz = offset(self.app.simulation.position, enemy.position)
        if math.abs(dx) + math.abs(dz) < reach then return enemy end
    end
end

-- Sees the story out, and says whether it put the player somewhere else.
function Player:carried()
    local at = self.app.simulation.position
    local map = self:here().map
    self:settle()
    local now = self.app.simulation.position
    return self:here().map ~= map or math.abs(now.x - at.x) + math.abs(now.z - at.z) > 2.5
end

-- Walks as near to `target` as its feet come, fighting what comes close, and says how far off it still is. It stops when the
-- game takes the player elsewhere: another map, or another place than a step leads to.
function Player:walk(target, reach)
    reach = reach or 0.3
    local map = self:here().map
    local function far(position) return math.max(math.abs(position.x - target.x), math.abs(position.z - target.z)) end
    for _ = 1, 400 do
        if self:busy() and self:carried() then return nil end
        if self:here().map ~= map or self:here().offstage then return nil end
        local at = self.app.simulation.position
        if far(at) <= reach then return far(at) end
        local directions = self:path(function(position) return far(position) <= reach end)
        if not directions then return far(at), true end
        self:follow(directions)
    end
    return far(self.app.simulation.position), true
end

-- Walks into a room of open land, by whatever way leads there.
function Player:enter(x, z)
    local map = self:here().map
    for _ = 1, 40 do
        if self:busy() then self:settle() end
        if self:here().map ~= map or self:at(map, x, z) then return end
        local directions = self:path(function(at)
            return at.x > x * 10 + 0.4 and at.x < x * 10 + 9.6 and at.z > z * 8 + 0.4 and at.z < z * 8 + 7.6
        end)
        if not directions then self:fail("no way to walk to %02X(%d,%d)", map, x, z) end
        self:follow(directions)
    end
    self:fail("never came to %02X(%d,%d)", map, x, z)
end

-- Along a planned way until something comes between.
function Player:follow(directions)
    for _, direction in ipairs(directions) do
        if self:threat(2.2) then
            for tick = 1, 240 do
                local enemy = self:threat(2.6)
                if self:busy() or not enemy then break end
                self:strike(enemy, tick)
            end
            return
        end
        if not self:step(direction) then return end
    end
end

-- Leaves by a room's door, stairs or cave mouth: walks beside the tile and presses on until the game takes the player.
function Player:leave(x, z, tile_x, tile_y, expected)
    local target, from = self:spot(x, z, tile_x, tile_y), self:here()
    if self.app.room_session.doors and (from.room.x ~= x or from.room.z ~= z) then self:travel(x, z) end
    for reach = 0, 3 do
        local off, short = self:walk(target, 0.3 + reach * 0.5)
        if off == nil then break end
        if not short then
            for tick = 1, 60 do
                local at = self.app.simulation.position
                local dx, dz = offset(at, target)
                if self:busy() then break end
                local first = math.abs(dx) > math.abs(dz) and (dx > 0 and "right" or "left") or (dz > 0 and "down" or "up")
                local second = math.abs(dx) > math.abs(dz) and (dz > 0 and "down" or "up") or (dx > 0 and "right" or "left")
                self:tick(tick % 20 < 15 and first or second)
            end
            self:settle()
            if self:here().map ~= from.map or self:here().room.x ~= x or self:here().room.z ~= z then break end
        end
    end
    local to = self:here()
    if expected and not self:at(expected[1], expected[2], expected[3]) then
        self:fail("%02X(%d,%d) tile (%d,%d) does not lead to %02X(%d,%d)", from.map, x, z, tile_x, tile_y, expected[1], expected[2], expected[3])
    end
    self:say("through %02X(%d,%d) tile (%d,%d)", from.map, x, z, tile_x, tile_y)
    return to
end

-- Fights the room's boss to its end and through the story that follows.
function Player:beat(name)
    self:settle()
    for _ = 1, 300 do if self.app.boss_fight then break end self:tick() end
    local fight = self.app.boss_fight
    if not fight then self:fail("no %s here", name) end
    local hp, helped = fight.runtime.hp, self.helped
    if not self:fight(30000, function() return not self.app.boss_fight end) then
        self:fail("%s still has %d of %d HP", name, fight.runtime.hp, hp)
    end
    self:settle()
    self:say("%s (%d HP) is beaten, healed %d times", name, hp, self.helped - helped)
end

-- FFA's story flags as the disassembly names them, wScriptFlagsBB.b.
function Player:flag(byte, bit)
    return self.app.progression:get_script_flag(byte * 8 + bit).set
end

function Player:expect(byte, bit, what)
    if not self:flag(byte, bit) then self:fail("flag %02X.%d is not set: %s", byte, bit, what) end
    self:say("%s", what)
end

-- Every enemy of the room.
function Player:clear()
    if not self:fight(9000) then self:fail("%d enemies are left", #self:enemies()) end
    self:settle()
end

-- The room's people: the class of those a bump talks to.
function Player:person(index)
    local count = 0
    for _, actor in ipairs(self.app.targets) do
        if actor.position and math.floor((actor.collision_flags or 0) / 16) == 8 then
            count = count + 1
            if count == (index or 1) then return actor end
        end
    end
end

-- Walks up to someone and into them until they speak.
function Player:talk(index)
    for _ = 1, 12 do
        local person = self:person(index)
        if not person then self:fail("nobody number %d to talk to", index or 1) end
        self:walk(person.position, 1.1)
        for tick = 1, 40 do
            if self:busy() then
                self:settle()
                self:say("talked to someone")
                return
            end
            local dx, dz = offset(self.app.simulation.position, person.position)
            local across = math.abs(dx) > math.abs(dz)
            local toward = across and (dx > 0 and "right" or "left") or (dz > 0 and "down" or "up")
            local aside = across and (dz > 0 and "down" or "up") or (dx > 0 and "right" or "left")
            self:tick((across and math.abs(dz) or math.abs(dx)) > 0.3 and aside or toward)
        end
    end
    self:fail("number %d does not speak", index or 1)
end

-- Speaks to everyone here in turn, over and over, until the story moves on.
function Player:persuade(byte, bit, what)
    for turn = 0, 23 do
        if self:flag(byte, bit) then break end
        local people = 0
        while self:person(people + 1) do people = people + 1 end
        if people == 0 then self:fail("nobody here: %s", what) end
        self:talk(turn % people + 1)
    end
    self:expect(byte, bit, what)
end

-- The four ways out of a castle's or a cave's room, in the order of its door bytes: where the player stands before the doorway.
local SIDES = {
    { key = "right", dx = 1, dz = 0, x = 8.5, z = 4 }, { key = "left", dx = -1, dz = 0, x = 1.5, z = 4 },
    { key = "up", dx = 0, dz = -1, x = 5, z = 1.5 }, { key = "down", dx = 0, dz = 1, x = 5, z = 6.5 },
}
function Player:door_bytes(_, x, z)
    if x < 0 or z < 0 or not self:authored(x, z) then return nil end
    local record = self.app.room_session:record({ x = x, z = z })
    return record and record.doors and record.doors.bytes
end

function Player:authored(x, z)
    return self.app.room_session:authors({ map = self:here().map, room = { x = x, z = z } })
end

local WALL = { [2] = true, [9] = true, [0x89] = true }

-- Through a side of the room, pressing its door open; false when it does not give way.
function Player:cross(side)
    local from = self:here()
    local x, z = from.room.x, from.room.z
    local function through() return not self:at(from.map, x, z) end
    self:walk({ x = x * 10 + side.x, z = z * 8 + side.z }, 0.6)
    for tick = 1, 240 do
        if through() then break end
        if self:busy() then self:settle() end
        if through() then break end
        local at = self.app.simulation.position
        local dx, dz = x * 10 + side.x - at.x, z * 8 + side.z - at.z
        local off = side.dx ~= 0 and dz or dx
        if math.abs(off) > 0.1 then
            self:tick(side.dx ~= 0 and (off > 0 and "down" or "up") or (off > 0 and "right" or "left"))
        else self:tick(side.key) end
    end
    if self:busy() then self:settle() end
    return through()
end

-- From room to room of a map whose rooms join by doors, to the room (x, z).
function Player:travel(x, z)
    local map, shut = self:here().map, {}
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
            for index, side in ipairs(SIDES) do
                local nx, nz = rx + side.dx, rz + side.dz
                local at = name(nx, nz)
                if bytes and not WALL[bytes[index]] and not shut[name(rx, rz) .. side.key] and not seen[at]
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

return Player
