-- A scripted player for the shipping App: it only presses keys. It finds its way over the ground the movement owner walks,
-- fights what stands in its way, reads messages, and counts whatever help it is given. tools/play_story.lua gives it its route.
local App = require("love.app")
local Attack = require("love.game.attack")
local BossFight = require("love.app.boss_fight")
local LevelUp = require("love.game.level_up")
local LiveTiles = require("love.app.live_tiles")
local Slide = require("love.game.object_slide")
local PushObject = require("love.app.push_object")
local Reach = require("love.game.navigation_reach")
local Runner = require("love.game.room_story_runner")
local RoomFlow = require("love.app.room_flow")
local Simulation = require("love.game.simulation")

local Player = {}
Player.__index = Player

local OPPOSITE = { up = "down", down = "up", left = "right", right = "left" }
Player.BUTTONS = { "up", "down", "left", "right", "z", "x", "c", "m", "v", "s", "a" }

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
    if self.trace then self:trace() end
end

-- Ticks in one room without another line of the story after which something is wrong.
local PATIENCE = 25000

-- Whether the next blow could kill: the touch of an enemy in the room, the hardest blow taken on this map so far, or what no one has shown yet.
function Player:in_danger(vitals)
    local app, blow = self.app, 0
    for _, target in ipairs(BossFight.objects(app)) do
        blow = math.max(blow, (target.active and target.stats and target.stats.touch_damage or 0) - app.player_combat.total_dp + 1)
    end
    return vitals.current_hp < vitals.max_hp
        and vitals.current_hp <= math.max(blow * 1.25, (self.blow or 0) * 1.25, 10 + vitals.max_hp * 0.5)
end

-- Help is counted: a hero about to die is healed and the story goes on.
function Player:watch()
    local vitals = self.app.player_vitals
    if not self.app.simulation or not vitals then return end
    if vitals.current_hp <= 0 then
        self:fail("the hero died, with %d HP a moment before", self.last_hp or 0)
    end
    self.blow = math.max(self.blow or 0, (self.last_hp or 0) - vitals.current_hp)
    self.last_hp = vitals.current_hp
    local place = self:where()
    place = place:match("^%S+")
    if place ~= self.place then
        -- The next room of the same map holds the same enemies, another map much the same.
        if not self.place or place:sub(1, 2) ~= self.place:sub(1, 2) then self.blow = (self.blow or 0) * 0.8 end
        self.place, self.arrived = place, self.ticks
    end
    local boss = self.app.boss_fight and self.app.boss_fight.runtime.hp
    if boss ~= self.boss_hp then self.boss_hp, self.arrived = boss, self.ticks end
    if self.ticks - self.arrived > (self.bides or PATIENCE) then
        self.arrived = self.ticks
        self:fail("nothing goes on here any more")
    end
    if self:in_danger(vitals) then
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
    if app.chest_session and app.chest_session:is_active() then return "chest" end
    if RoomFlow.script_running(app) then return "story" end
    if app.level_up and app.level_up.is_active and app.level_up:is_active() then return "level up" end
    if app.status_infliction and app.status_infliction:is_active() then return "ailment" end
    -- Behind a flying sword the hero is over whatever lies there, and comes back.
    if app.attack.state == Attack.FLYING_SWORD or app.attack.state == Attack.SWORD_RETURN then return "flight" end
    return nil
end

-- Levels go to Power and Stamina in turn: all Power leaves a hero whom one blow in Medusa's cave kills.
function Player:wants_another_class()
    local choosing, stats = self.app.level_up, self.app.player_stats.values
    return choosing.phase == LevelUp.SELECT
        and LevelUp.CHOICE_NAMES[choosing.cursor] ~= (stats.stamina <= stats.power and "Stamina" or "Power")
end

-- FFA's last picture stays until the Game Boy is switched off: The End.
function Player:ended()
    local story = self.app.room_story_session
    return story ~= nil and story.runner ~= nil and story.runner.state == Runner.HALTED
end

-- Reads and waits until the player can walk again, or the game is over.
function Player:settle(limit)
    local free, loose = 0, 0 -- a floor pressing the hero on a shut door starts its empty script every other tick
    if self:busy() then
        self.stories = (self.stories or 0) + 1
        self:forget()
    end
    for tick = 1, limit or self.patience or 12000 do
        if self:ended() then return true end
        local busy = self:busy()
        free, loose = busy and 0 or free + 1, loose + (busy and 0 or 1)
        if free > 4 or loose > 60 then return true end
        if busy == "names" then
            if tick % 40 == 20 then self:tick("z") elseif tick % 40 == 0 then self:tick("m") else self:tick() end
        elseif busy == "shop" then
            self:tick(tick % 12 == 0 and "x" or nil)
        elseif busy == "level up" and self:wants_another_class() then
            self:tick(tick % 12 == 0 and "down" or nil)
        else self:tick(busy and busy ~= "flight" and tick % 12 == 0 and "z" or nil) end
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

local BUTTON = { north = "up", south = "down", west = "left", east = "right" }

-- Where a floor that carries what stands on it leaves the hero, or nil when it goes round for ever.
function Player:ride(probe, direction)
    local world = self.app.world
    for _ = 1, 240 do
        local source, room = world:source_pixel_position(probe.position), world:room_position(probe.position)
        local way = source and room and Slide.way(source, nil, direction, LiveTiles.words(self.app, room))
        if not way then return probe.position end
        direction = BUTTON[way] or way
        for _ = 1, Reach.LATTICE_TICKS / probe.speed do
            if not probe:tick({ [direction] = true }) then return probe.position end
        end
    end
end

-- Where a half-cell step from `position` leads, or nil. The ground is asked once: `forget` when it may have changed.
function Player:step_from(position, direction)
    local app = self.app
    if self.walked_world ~= app.world or self.walked_form ~= app.simulation.form then
        self.walked, self.walked_world, self.walked_form = {}, app.world, app.simulation.form
    end
    local room = math.floor(position.x / 10) + 64 * math.floor(position.z / 8)
    local walked = self.walked[room]
    if not walked then walked = {} self.walked[room] = walked end
    local at = key(position) .. direction
    if walked[at] == nil then
        local probe = Simulation.new(position, app.world, app.prop_collision)
        probe.form, probe.speed, probe.water = app.simulation.form, app.simulation.speed, app.simulation.water
        walked[at] = probe.position
        for _ = 1, Reach.LATTICE_TICKS / probe.speed do
            if not probe:tick({ [direction] = true }) then walked[at] = false break end
        end
        if walked[at] then
            local ends = self:ride(probe, direction)
            walked[at] = ends and key(ends) ~= key(position) and ends or false
        end
    end
    return walked[at] or nil
end

-- Asks the ground of the hero's room, and of those beside it, anew.
function Player:forget()
    local at = self.app.simulation.position
    local room = math.floor(at.x / 10) + 64 * math.floor(at.z / 8)
    for _, other in ipairs({ 0, 1, -1, 64, -64 }) do if self.walked then self.walked[room + other] = nil end end
end

-- The way to the nearest place whose `far(position)` is `reach` or less, over the half-cell steps the movement owner walks, as
-- directions. With no such place, the way to where `far` is least, and true. It goes round people while it can,
-- and stays within `radius` of the start if one is given.
function Player:path(far, reach, radius)
    local people = {}
    for _, object in ipairs(self.app.targets or {}) do
        if object.position and object.active ~= false and (PushObject.is_pushable(object) or math.floor((object.collision_flags or 0) / 16) == 8) then
            people[#people + 1] = object.position
        end
    end
    if #people > 0 then
        local directions, short = self:way(far, reach, people, radius)
        if not short then return directions end
    end
    return self:way(far, reach, {}, radius)
end

local function near_one(people, position)
    for _, at in ipairs(people) do
        if math.abs(at.x - position.x) < 1 and math.abs(at.z - position.z) < 1 then return true end
    end
    return false
end

function Player:way(far, reach, people, radius)
    -- A plan that leads to no step is made again and again.
    self.plans = self.planned == self.ticks and self.plans + 1 or 1
    self.planned = self.ticks
    if self.plans > 200 then self.plans = 0 self:fail("only plans are made: %s", debug.traceback()) end
    local start = self.app.simulation.position
    local seen, queue, head = { [key(start)] = {} }, { start }, 1
    local arrived = self:on_door(start) -- stepping off the door one came by is no way through it
    local function shut(position)
        local door = self:on_door(position)
        return door and door ~= arrived
    end
    local function way(name)
        local directions = {}
        while seen[name].from do
            table.insert(directions, 1, seen[name].direction)
            name = seen[name].from
        end
        return directions
    end
    local best, least = key(start), far(start)
    if least <= reach then return {} end
    while head <= #queue do
        local position = queue[head]
        head = head + 1
        for _, direction in ipairs(Reach.DIRECTIONS) do
            local reached = self:step_from(position, direction)
            local name = reached and key(reached)
            if reached and not seen[name]
                and (not radius or math.abs(reached.x - start.x) <= radius and math.abs(reached.z - start.z) <= radius) then
                local off = far(reached)
                if off <= reach or not shut(reached) and not near_one(people, reached) then
                    seen[name] = { from = key(position), direction = direction }
                    if off <= reach then return way(name) end
                    if off < least then best, least = name, off end
                    queue[#queue + 1] = reached
                end
            end
        end
    end
    return way(best), true
end

-- The live enemies of the room and the parts of its boss. One that blinks from a blow is of class 1 for that while.
function Player:enemies()
    local app, found = self.app, {}
    if app.simulation.form ~= "normal" then return found end -- a rider neither strikes nor is struck
    for _, object in ipairs(BossFight.objects(app, true)) do
        local boss = object.boss
        local class = object.collision_flags and math.floor(object.collision_flags / 16)
        -- A mimic plays a chest in the middle of the fight.
        self.fought = self.fought or setmetatable({}, { __mode = "k" })
        self.fought[object] = self.fought[object] or class == 0x9
        local mimic = class == 0xB and self.fought[object]
        if object.position and (boss or class == 0x9 or class == 0x1 or mimic or object.hostile) and (object.current_hp or 1) > 0 and not object.dead
            and not object.out_of_view and not self:is_proof(object) then
            found[#found + 1] = object
        end
    end
    return found
end

local PROOF_AFTER = 3

-- Whether no weapon of the pack hurts an enemy of this kind, as far as the player has seen.
function Player:is_proof(enemy)
    local seen = self.proof and self.proof[enemy.actor_id]
    return seen and seen.all or false
end

local function kind_of(enemy) return enemy.actor_id or enemy.boss and "boss " .. enemy.boss.definition.id end

-- Takes the strongest weapon of the pack in hand, but for those `seen` to do nothing. The Chain, which throws the hero at posts, is the last.
function Player:arm(seen)
    local inventory, best, own, most = self.app.inventory, nil, nil, nil
    for _, id in ipairs(inventory.equipment_slots) do
        local weapon = inventory.equipment_definitions[id]
        local strikes = weapon and weapon.category_flags % 2 == 1 and (seen[id] or 0) < PROOF_AFTER
        local worth = strikes and weapon.power - (weapon.name:find("^Chain") and 0x100 or 0)
        if strikes and (not best or worth > most) then best, own, most = weapon, id, worth end
    end
    if best then self:equip((best.name:gsub("%s+$", "")), own) end
    return best ~= nil
end

-- Blows that do nothing: after some of them another weapon is tried, the strongest first.
function Player:judge_blow(enemy)
    local attack, inventory = self.app.attack_runtime, self.app.inventory
    local kind = kind_of(enemy)
    if not kind or attack.last_hit_target ~= enemy.object_id or attack.collision_scans == self.judged then return end
    self.judged = attack.collision_scans
    self.proof = self.proof or {}
    local seen = self.proof[kind] or {}
    self.proof[kind] = seen
    local held = inventory.equipped_weapon_id
    if attack.last_hit_damage ~= 0 then seen[held] = 0 return end
    seen[held] = (seen[held] or 0) + 1
    if seen[held] < PROOF_AFTER then return end
    if self:arm(seen) then return end
    if enemy.boss then self.proof[kind] = nil -- its weak moment may come yet
    else
        seen.all = true
        self:say("nothing in the pack hurts enemy $%02x", enemy.actor_id)
    end
end

local function offset(from, to) return to.x - from.x, to.z - from.z end

-- One tick of fighting `enemy`: line up with it, come near, face it and strike.
function Player:strike(enemy, tick)
    self:judge_blow(enemy)
    local dx, dz = offset(self.app.simulation.position, enemy.position)
    local across = math.abs(dx) > math.abs(dz)
    local toward = across and (dx > 0 and "right" or "left") or (dz > 0 and "down" or "up")
    local off = across and dz or dx
    local aside = across and (dz > 0 and "down" or "up") or (dx > 0 and "right" or "left")
    local distance = math.max(math.abs(dx), math.abs(dz))
    local before = self.app.simulation.position
    local moving = math.abs(off) > 0.45 and aside or distance > 1.7 and toward
    if moving then
        self:tick(moving)
        -- A wall between: round it to a side the enemy can be struck from.
        local now = self.app.simulation.position
        self.stalled = now.x == before.x and now.z == before.z and (self.stalled or 0) + 1 or 0
        if self.stalled >= 8 then
            self.stalled = 0
            self:square()
            self:beside(enemy)
        end
    elseif distance < 0.9 and tick % 24 < 6 then self:tick(OPPOSITE[toward])
    elseif tick % 14 == 0 then self:tick(toward, "z")
    else self:tick(tick % 14 > 11 and toward or nil) end
end

-- Some steps toward the nearest spot in line with an enemy and a blow's length off, from where a walk into it meets no wall.
function Player:beside(enemy)
    local goal = { x = enemy.position.x, z = enemy.position.z }
    local directions = self:path(function(at)
        local x, z = math.abs(at.x - goal.x), math.abs(at.z - goal.z)
        return math.max(math.min(x, z), math.abs(math.max(x, z) - 1.2))
    end, 0.4)
    if #directions == 0 then
        self.beyond = self.beyond or setmetatable({}, { __mode = "k" })
        self.beyond[enemy] = self.ticks + 400
    end
    for step = 1, math.min(#directions, 6) do
        if not self:step(directions[step]) then self:forget() break end
    end
end

-- Fights until the room holds no enemy, or `done()`.
function Player:fight(limit, done)
    local start, quiet, armed = self.ticks, 0, false
    for tick = 1, limit or 6000 do
        if self.ticks - start > (limit or 6000) then break end
        if self:ended() or done and done() then return true end
        if self:busy() then self:settle() end
        local nearest, least
        for _, enemy in ipairs(self:enemies()) do
            local dx, dz = offset(self.app.simulation.position, enemy.position)
            local far = math.abs(dx) + math.abs(dz)
            if not least or far < least then nearest, least = enemy, far end
        end
        quiet = nearest and 0 or quiet + 1
        if nearest and not armed then
            armed = true
            self:arm(self.proof and self.proof[kind_of(nearest)] or {})
        end
        if not nearest then
            -- One that jumps or reels is no target for a moment, and still there.
            if not done and quiet > 40 then return true end
            self:tick()
        elseif least > 2.5 and not nearest.boss and self:approach(nearest) then -- on the way

        else
            self:strike(nearest, tick)
        end
    end
    return false
end

-- Some steps along the ground toward an enemy; false when none lead nearer.
function Player:approach(enemy)
    local goal = { x = enemy.position.x, z = enemy.position.z }
    local directions = self:path(function(at) return math.max(math.abs(at.x - goal.x), math.abs(at.z - goal.z)) end, 1.2, 9)
    for step = 1, math.min(#directions, 4) do
        if not self:step(directions[step]) then self:forget() break end
        if self:threat(1.8) then break end
    end
    return #directions > 0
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

-- One half-cell step; false when it led nowhere.
function Player:step(direction)
    local start = self.app.simulation.position
    for _ = 1, Reach.LATTICE_TICKS / self.app.simulation.speed do
        self:tick(direction)
        if self:busy() then return false end
    end
    for _ = 1, 600 do
        if not self.app.simulation.slide or self:busy() then break end
        self:tick()
    end
    local at = self.app.simulation.position
    return math.abs(at.x - start.x) + math.abs(at.z - start.z) >= 0.49
end

-- The nearest enemy within `reach`, but for one lately found to be out of reach. A gentle player leaves them all alone: a blow
-- would break the snowmen beside them.
function Player:threat(reach)
    if self.gentle then return nil end
    local nearest
    for _, enemy in ipairs(self:enemies()) do
        local dx, dz = offset(self.app.simulation.position, enemy.position)
        local far = math.abs(dx) + math.abs(dz)
        if far < reach and (self.beyond and self.beyond[enemy] or 0) < self.ticks then nearest, reach = enemy, far end
    end
    return nearest
end

-- Sees the story out, and says whether it put the player somewhere else.
function Player:carried()
    local at = self.app.simulation.position
    local map = self:here().map
    self:settle()
    local now = self.app.simulation.position
    return self:here().map ~= map or math.abs(now.x - at.x) + math.abs(now.z - at.z) > 2.5
end

-- Onto the half cells the steps are planned on, as far as nothing stands in the way.
function Player:square()
    for _, axis in ipairs({ "x", "z" }) do
        for _ = 1, 8 do
            local aside = math.floor(self.app.simulation.position[axis] * 2 + 0.5) / 2 - self.app.simulation.position[axis]
            if math.abs(aside) < 0.03 or self:busy() then break end
            self:tick(axis == "x" and (aside > 0 and "right" or "left") or axis == "z" and (aside > 0 and "down" or "up"))
        end
    end
    self:forget()
end

-- Walks as near to `target` as its feet come, fighting what comes close, and says how far off it still is. It stops when the
-- game takes the player elsewhere: another map, or another place than a step leads to.
function Player:walk(target, reach)
    reach = reach or 0.3
    local map = self:here().map
    local function far(position) return math.max(math.abs(position.x - target.x), math.abs(position.z - target.z)) end
    local vain, been = 0, {}
    for _ = 1, 400 do
        if self:busy() then if self:carried() then return nil end self:make_way() end
        if self:here().map ~= map or self:here().offstage then return nil end
        local at = self.app.simulation.position
        if far(at) <= reach then return far(at) end
        local here = at.x .. " " .. at.z
        been[here] = (been[here] or 0) + 1
        if been[here] % 3 == 2 then self:square() end
        local directions, short = self:path(far, reach)
        if #directions == 0 and been[here] == 1 then
            self:square()
            directions, short = self:path(far, reach)
        end
        if #directions == 0 or vain > 8 then return far(at), short or vain > 8 end
        self:follow(directions)
        local now = self.app.simulation.position
        vain = now.x == at.x and now.z == at.z and vain + 1 or 0
    end
    return far(self.app.simulation.position), true
end

-- Walks into a room of open land, by whatever way leads there.
function Player:enter(x, z)
    local map = self:here().map
    for _ = 1, 400 do
        if self:busy() then self:settle() end
        if self:here().map ~= map or self:at(map, x, z) then return end
        local directions, short = self:path(function(at)
            return math.max(0, x * 10 + 0.4 - at.x, at.x - x * 10 - 9.6) + math.max(0, z * 8 + 0.4 - at.z, at.z - z * 8 - 7.6)
        end, 0)
        if short and #directions == 0 then self:fail("no way to walk to %02X(%d,%d)", map, x, z) end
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
        if not self:step(direction) then
            -- Off the grid of his strides he would turn to and fro for ever: he stands still until the last one ends.
            for _ = 1, 12 do if self:busy() then break end self:tick() end
            return self:forget()
        end
    end
end

-- Steps on a room's door, stairs or cave mouth and presses on until the game takes the player; false when it does not.
function Player:take(x, z, tile_x, tile_y, done)
    local target, map = self:spot(x, z, tile_x, tile_y), self:here().map
    for try = 1, 4 do
        local off = self:walk(target, 0.3)
        if off and off > 2 then return false end
        for _ = 1, off and 60 or 0 do
            local dx, dz = offset(self.app.simulation.position, target)
            if self:busy() or done and done() then break end
            -- In line with the tile first, then onto it.
            local sideways, along = dx > 0 and "right" or "left", dz > 0 and "down" or "up"
            if try % 2 == 1 then self:tick(math.abs(dx) > 0.03 and sideways or along)
            else self:tick(math.abs(dz) > 0.03 and along or sideways) end
        end
        self:settle()
        if self:here().map ~= map or not self:at(map, x, z) or done and done() then return true end
        -- A tile asks nothing of a hero who blinks from a blow, nor of one who stands on it already: back off and come again.
        for _, back in ipairs({ "down", "up", "left", "right" }) do
            for _ = 1, 24 do self:tick(back) end
            if self:busy() then self:settle() end
            if not self:at(map, x, z) then return true end
            if not self:on_door(self.app.simulation.position) then break end
        end
        for _ = 1, 200 do if self.app.player_hurt.timer == 0 then break end self:tick() end
    end
    return false
end

-- Leaves by such a tile of any room of this map, to `expected`.
function Player:leave(x, z, tile_x, tile_y, expected)
    local from = self:here()
    if self.app.room_session.doors and (from.room.x ~= x or from.room.z ~= z) then self:travel(x, z) end
    self:take(x, z, tile_x, tile_y)
    if not self:at(expected[1], expected[2], expected[3]) then
        self:fail("%02X(%d,%d) tile (%d,%d) does not lead to %02X(%d,%d)", from.map, x, z, tile_x, tile_y, expected[1], expected[2], expected[3])
    end
    self:say("through %02X(%d,%d) tile (%d,%d)", from.map, x, z, tile_x, tile_y)
end

-- Fights the room's boss to its end and through the story that follows. An open door lets the player be driven out, even by a
-- dying one: then it is all to do again.
function Player:beat(name, tries)
    self:settle()
    for _ = 1, 300 do if self.app.boss_fight then break end self:tick() end
    local fight, at = self.app.boss_fight, self:here()
    if not fight then self:fail("no %s here", name) end
    local boss, helped, map, room = fight.runtime, self.helped, at.map, at.room
    local hp = boss.hp
    if not self:fight(30000, function() return self.app.boss_fight ~= fight end) then self:fail("%s still has %d of %d HP", name, boss.hp, hp) end
    self:settle()
    if boss.gone or self:ended() then return self:say("%s (%d HP) is beaten, healed %d times", name, hp, self.helped - helped) end
    if tries == 0 then self:fail("%s drives the player out again and again", name) end
    self:say("driven out by %s, which had %d of %d HP left", name, boss.hp, hp)
    self:go(map, room.x, room.z)
    return self:beat(name, (tries or 8) - 1)
end

-- FFA's story flags as the disassembly names them, wScriptFlagsBB.b.
function Player:flag(byte, bit)
    return self.app.progression:get_script_flag(byte * 8 + bit).set
end

function Player:expect(byte, bit, what)
    if not self:flag(byte, bit) then self:fail("flag %02X.%d is not set: %s", byte, bit, what) end
    self:say("%s", what)
end

-- Every enemy of the room, which may come a moment after the player.
function Player:clear()
    for _ = 1, 60 do if #self:enemies() > 0 then break end self:tick() end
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

-- Walks up to someone and into them until `heard()`.
function Player:walk_into(person, heard)
    if not person then self:fail("nobody there") end
    for _ = 1, 12 do
        self:walk(person.position, 1.1)
        if person.position and not self:busy() then self:beside(person) end
        for _ = 1, 40 do
            if heard() then return true end
            if not person.position then return false end
            local dx, dz = offset(self.app.simulation.position, person.position)
            local across = math.abs(dx) > math.abs(dz)
            local toward = across and (dx > 0 and "right" or "left") or (dz > 0 and "down" or "up")
            local aside = across and (dz > 0 and "down" or "up") or (dx > 0 and "right" or "left")
            self:tick((across and math.abs(dz) or math.abs(dx)) > 0.3 and aside or toward)
        end
    end
    self:fail("walking into them does nothing")
end

function Player:talk(index)
    local told = self.stories
    self:walk_into(self:person(index), function() return self:busy() ~= nil or self.stories ~= told end)
    self:settle()
    self:say("talked to someone")
end

-- Speaks to everyone in reach in turn, over and over, until the story moves on.
function Player:persuade(byte, bit, what)
    for turn = 0, 23 do
        if self:flag(byte, bit) then break end
        local near, index = {}, 1
        while self:person(index) do
            local at = self:person(index).position
            local _, short = self:path(function(from) return math.abs(at.x - from.x) + math.abs(at.z - from.z) end, 1.6)
            if not short then near[#near + 1] = index end
            index = index + 1
        end
        if #near == 0 then self:fail("nobody in reach: %s", what) end
        self:talk(near[turn % #near + 1])
    end
    self:expect(byte, bit, what)
end

require("tools.story.skills")(Player)
require("tools.story.route")(Player)
require("tools.story.trade")(Player)
require("tools.story.voyage")(Player)
require("tools.story.doors")(Player)

return Player
