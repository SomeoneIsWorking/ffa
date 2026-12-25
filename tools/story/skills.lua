-- What the scripted player does with its things: choosing them in the menu, using them on tiles, opening chests, buying.
local MetatileAttributes = require("love.game.room_metatile_attributes")
local NativeMenu = require("love.game.native_menu")
local ActiveAttack = require("love.game.active_attack")
local PushObject = require("love.app.push_object")
local Boxes = require("tools.story.boxes")
local Will = require("love.game.will_charge")

local Skills = {}

local FACING = { left = "west", right = "east", up = "north", down = "south" }

local function press(player, button)
    player:tick(button)
    player:tick()
end

local PAGES = { { NativeMenu.ITEMS, "item_definitions" }, { NativeMenu.KEYS, "item_definitions" }, { NativeMenu.MAGIC, "spell_definitions" },
    { NativeMenu.EQUIPMENT, "equipment_definitions" } }

-- The menu page and row that hold something by its name in the ROM; `kind` "item" tells the Bronze Key from bronze armour,
-- and a number is the thing's own, where gear shares a name. "Battle" is the best axe there is: a better one takes the Battle Axe's place.
local function find(player, name, kind)
    local menu = player.app.player_menu
    local page, cursor = menu.page, menu.cursor
    local best
    for _, listed in ipairs(PAGES) do
        local candidate, definitions = listed[1], listed[2]
        menu.page = candidate
        for row, entry in ipairs(menu:entries()) do
            local definition = player.app.inventory[definitions][entry.id]
            if name == "Battle" and definition and definition.icon == "AXE" then
                if not best or definition.power > best.power then best = { power = definition.power, candidate, row, entry } end
            elseif definition and definition.name:match("^%s*(.-)%s*$") == name and (not kind or kind == entry.id or definitions == "item_definitions" and kind == "item") then
                menu.page, menu.cursor = page, cursor
                return candidate, row, entry
            end
        end
    end
    menu.page, menu.cursor = page, cursor
    if best then return best[1], best[2], best[3] end
end

function Skills:has(name, kind) return find(self, name, kind) ~= nil end

-- Chooses an item, a spell or gear in the menu, by the buttons; `id` is the gear's own number, where names are shared.
function Skills:equip(name, id)
    if self:busy() then self:settle() end
    local menu = self.app.player_menu
    local page, row = find(self, name, id)
    if not page then self:fail("no %s in the pack", name) end
    -- What the story asks for works from the pack.
    if self.chosen == name or page == NativeMenu.KEYS then return end
    for _ = 1, 600 do if menu:is_open() then break end press(self, "m") end
    if not menu:is_open() then self:fail("the menu does not open") end
    while menu.page ~= page do press(self, "right") end
    while menu.cursor ~= row do press(self, "down") end
    press(self, "z")
    local message = menu.message
    press(self, "x")
    if not message:find("in use", 1, true) then self:fail("%s cannot be chosen: %s", name, message) end
end

-- The best gear of each kind the pack holds.
function Skills:dress()
    local inventory = self.app.inventory
    for _, kind in ipairs({ "armor", "helm", "shield" }) do
        local worn = inventory.equipment_definitions[inventory["equipped_" .. kind .. "_id"]]
        local best, own, power = nil, nil, worn and worn.power or 0
        for _, id in ipairs(inventory.equipment_slots) do
            local definition = inventory.equipment_definitions[id]
            if definition and definition.category_flags == (worn and worn.category_flags) and definition.power > power then
                best, own, power = definition.name:match("^%s*(.-)%s*$"), id, definition.power
            end
        end
        if best then self:equip(best, own) end
    end
end

local SIDES = { { 0, 1, "up" }, { 0, -1, "down" }, { 1, 0, "left" }, { -1, 0, "right" } }

local function tile_word(player, x, z, tile_x, tile_y)
    return MetatileAttributes.word(player.app.room_art_runtime:current(), player.app.map_collision.metatile_attributes,
        { x = x, z = z }, tile_x * 2, tile_y * 2)
end

-- Whether a tile is open floor just now.
function Skills:is_open(x, z, tile_x, tile_y) return tile_word(self, x, z, tile_x, tile_y) % 0x40 >= 0x30 end

-- How far into its room the player stands, in tiles.
function Skills:here_x() return self.app.simulation.position.x - self:here().room.x * 10 end

-- A tile that runs a script: stairs, a switch.
local STAIRS = 0x8000

-- Steps on a floor switch until the tile it changes is another one. FFA's floors ask nothing of a hero who blinks.
function Skills:switch(x, z, tile_x, tile_y, shows_x, shows_y)
    local before = tile_word(self, x, z, shows_x, shows_y)
    if before >= STAIRS then return end -- trodden on already
    for _ = 1, 6 do
        self:fight(3000) -- one behind a wall is no hindrance
        for _ = 1, 200 do if self.app.player_hurt.timer == 0 then break end self:tick() end
        self:take(x, z, tile_x, tile_y, function() return tile_word(self, x, z, shows_x, shows_y) ~= before end)
        if tile_word(self, x, z, shows_x, shows_y) ~= before then self:forget() self:say("a switch at (%d,%d)", tile_x, tile_y) return end
    end
    self:fail("the switch (%d,%d) of (%d,%d) does nothing", tile_x, tile_y, x, z)
end

-- The things of the room that can be pushed and hold down nothing yet, the nearest to `goal` first.
function Skills:loose(goal)
    self.placed = self.placed or {}
    local function far(thing) return math.abs(thing.position.x - goal.x) + math.abs(thing.position.z - goal.z) end
    local things = {}
    for _, target in ipairs(self.app.targets) do
        if target.position and PushObject.is_pushable(target) and not self.placed[target] then things[#things + 1] = target end
    end
    table.sort(things, function(one, other) return far(one) < far(other) end)
    return things
end

-- Pushes a statue, snowman or empty chest of the room onto a tile, which holds the switch there down: the nearest that has a way there.
-- What rides a moving floor has no way to plan: the nearest is then pushed straight at it, one way and then the other.
-- With `others` to be had it is left alone instead, and the answer is nil.
function Skills:push(x, z, tile_x, tile_y, others)
    local goal, room, thing = self:spot(x, z, tile_x, tile_y), { x = x, z = z }, nil
    local turned, things = false, self:loose(goal)
    for _, one in ipairs(things) do
        if Boxes.next_push(self, one, goal, room) then thing = one break end
    end
    thing = thing or things[1]
    local function object()
        if not (thing and thing.position) then self:fail("nothing to push here") end
        return thing
    end
    for _ = 1, 40 do
        local at = object().position
        if math.abs(goal.x - at.x) < 0.1 and math.abs(goal.z - at.z) < 0.1 then
            self.placed[thing] = true
            self:forget()
            self:say("pushed onto (%d,%d)", tile_x, tile_y)
            return true
        end
        local way = Boxes.next_push(self, thing, goal, room)
        if not way and others then return nil end
        way = way or Boxes.straight(thing, goal, turned)
        local across, ends = way[1] ~= 0, way[4]
        self:walk({ x = at.x - way[1] * 1.3, z = at.z - way[2] * 1.3 }, 0.4)
        local still = 0
        for _ = 1, 400 do
            local pushed, me = object().position, self.app.simulation.position
            local off = across and ends.x - pushed.x or ends.z - pushed.z
            if math.abs(off) < 0.05 or still > 40 or self:busy() then break end
            local aside = across and pushed.z - me.z or pushed.x - me.x
            if math.abs(aside) > 0.3 then self:tick(across and (aside > 0 and "down" or "up") or (aside > 0 and "right" or "left"))
            else self:tick(way[3]) end
            local after = object().position
            still = after.x == pushed.x and after.z == pushed.z and still + 1 or 0
        end
        if self:busy() then self:settle() end
        if still > 40 then turned = not turned end
        if self:threat(2) then self:fight(900) end
    end
    self:fail("what is to be pushed onto (%d,%d) of (%d,%d) stays where it is", tile_x, tile_y, x, z)
end

-- Clears a rock or a tree: goes beside the tile, faces it and uses the weapon ("z") or the item ("c") until it changes.
-- A fight on the way may have changed the weapon in hand.
function Skills:clear_tile(x, z, tile_x, tile_y, button, weapon)
    local target = self:spot(x, z, tile_x, tile_y)
    local map = self:here().map
    local before = tile_word(self, x, z, tile_x, tile_y)
    for try = 1, 3 * #SIDES do
        local side = SIDES[(try - 1) % #SIDES + 1]
        if not self:at(map) then self:go(map, x, z) end -- a blow threw the hero into a cave
        if try > #SIDES and #self:enemies() > 0 then self:fight(1500) end
        local from = { x = target.x + side[1], z = target.z + side[2] }
        local off, short = self:walk(from, 0.3)
        -- Half a cell short is near enough for a blow.
        if off and (not short or off <= 0.55) then
            self:forget()
            -- Square before the tile, or the blow lands on the one beside it.
            local across = side[1] == 0 and "x" or "z"
            for _ = 1, 16 do
                local aside = from[across] - self.app.simulation.position[across]
                if math.abs(aside) < 0.1 then break end
                self:tick(across == "x" and (aside > 0 and "right" or "left") or across == "z" and (aside > 0 and "down" or "up"))
            end
            for _ = 1, 8 do
                if weapon then self:equip(weapon) end
                -- One who reels from a blow swings nothing.
                for _ = 1, 200 do if self.app.player_hurt.timer == 0 then break end self:tick() end
                self:tick(side[3])
                self:tick(side[3])
                self:tick(button)
                for _ = 1, 40 do self:tick() end
                if self:busy() then self:settle() end
                if not self:at(map) then break end
                if tile_word(self, x, z, tile_x, tile_y) ~= before then
                    self:forget()
                    self:say("the way is clear at (%d,%d)", tile_x, tile_y)
                    return true
                end
                if self:threat(2.5) then self:fight(600) end
                self:walk(from, 0.3)
            end
        end
    end
    self:fail("tile (%d,%d) of (%d,%d) does not give way", tile_x, tile_y, x, z)
end

-- Cuts a way through trees or plants, tile after tile of the map; FFA's darker trees leave a stump, which is no way.
-- They grow again once their room is left, so one behind the player may have to be cut a second time.
function Skills:cut_way(weapon, tiles)
    local function cut(at)
        local x, z = math.floor(at[1] / 10), math.floor(at[2] / 8)
        -- One blow may have cut the next tile as well.
        if not self:is_open(x, z, at[1] % 10, at[2] % 8) then self:clear_tile(x, z, at[1] % 10, at[2] % 8, "z", weapon) end
    end
    for index, at in ipairs(tiles) do
        self:tries(3, function() cut(at) end, function() for before = 1, index - 1 do pcall(cut, tiles[before]) end end)
    end
end

-- FFA's tile classes a weapon clears (love/game/attack_tile.lua): rock, trees and crystals, plants.
local ROCK, STUMP, TREE, PLANT = 2, 4, 5, 6

-- What breaks rocks and secret walls: the Morning Star, or a Mattock by its button. As the button and the weapon.
function Skills:breaker()
    if self:has("Star") then return "z", "Star" end
    return self:has("Mattok") and "s" or nil
end

-- Clears the first thing on the shortest way over this room's tiles to a place in it, whatever the player can clear counting as
-- some steps more. Answers whether something gave way.
function Skills:break_rock(target)
    local button, weapon = self:breaker()
    local clears = { [ROCK] = button and { button, weapon }, [TREE] = self:has("Battle") and { "z", "Battle" },
        [PLANT] = self:has("Sickle") and { "z", "Sickle" } }
    local here = self:here().room
    -- On the line between two tiles one stands on whichever is open.
    local function tile_of(at)
        local tile_x, tile_y
        for _, off in ipairs({ { 0, 0.01 }, { 0.01, 0.01 }, { 0, 0 }, { 0.01, 0 } }) do
            tile_x, tile_y = math.floor(at.x - off[1]) - here.x * 10, math.floor(at.z - off[2]) - here.z * 8
            if self:is_open(here.x, here.z, tile_x, tile_y) then break end
        end
        return tile_x, tile_y
    end
    local from_x, from_y = tile_of(self.app.simulation.position)
    local to_x, to_y = tile_of(target)
    local cost, before, done = { [from_y * 10 + from_x] = 0 }, {}, {}
    local function step(tile_x, tile_y)
        local word = tile_word(self, here.x, here.z, tile_x, tile_y)
        if word % 0x40 >= 0x30 then return 1 end
        return word < STAIRS and clears[word % 8] and 12 or nil, clears[word % 8]
    end
    while true do
        local at
        for tile, spent in pairs(cost) do if not done[tile] and (not at or spent < cost[at]) then at = tile end end
        if not at then return false end
        if at == to_y * 10 + to_x then break end
        done[at] = true
        for _, side in ipairs(SIDES) do
            local tile_x, tile_y = at % 10 + side[1], math.floor(at / 10) + side[2]
            local more = tile_x >= 0 and tile_x < 10 and tile_y >= 0 and tile_y < 8 and step(tile_x, tile_y)
            local tile = tile_y * 10 + tile_x
            if more and (not cost[tile] or cost[at] + more < cost[tile]) then cost[tile], before[tile] = cost[at] + more, at end
        end
    end
    local first
    local at = to_y * 10 + to_x
    while before[at] do
        if step(at % 10, math.floor(at / 10)) > 1 then first = at end
        at = before[at]
    end
    if not first then return false end
    local _, tool = step(first % 10, math.floor(first / 10))
    return self:clear_tile(here.x, here.z, first % 10, math.floor(first / 10), tool[1], tool[2])
end

-- Someone in the way, just spoken to, walks on when left alone for a while.
function Skills:make_way()
    local at = self.app.simulation.position
    for index = 1, 8 do
        local person = self:person(index)
        if not person then return end
        local dx, dz = person.position.x - at.x, person.position.z - at.z
        if math.max(math.abs(dx), math.abs(dz)) < 1.3 then
            local back = math.abs(dx) > math.abs(dz) and (dx > 0 and "left" or "right") or dz > 0 and "up" or "down"
            for _ = 1, 32 do if self:busy() then break end self:tick(back) end
            for _ = 1, 150 do if self:busy() then break end self:tick() end
            return
        end
    end
end

-- Whether the door on a side (1 east, 2 west, 3 north, 4 south) of the room the hero is in stands open.
function Skills:door_open(side) return math.floor(self.app.room_session.doors.states / 2 ^ (side - 1)) % 2 == 1 end

-- Steps on a floor plate until it has opened a door of its room, coming from the tile `from` where a floor runs past the plate.
function Skills:tread_door(x, z, tile_x, tile_y, side, from)
    for _ = 1, 6 do
        if self:door_open(side) then return self:forget() end
        self:clear()
        if from then self:walk(self:spot(x, z, unpack(from)), 0.3) end
        self:take(x, z, tile_x, tile_y, function() return self:door_open(side) end)
    end
    self:fail("the plate (%d,%d) of (%d,%d) opens no door", tile_x, tile_y, x, z)
end

-- Magic comes back from the pack's Ethers, and with none left it is given, and counted.
function Skills:drink_magic()
    local mana = self.app.player_mana
    if mana.current_mana > 0 then return end
    for _, name in ipairs({ "Ether", "X-Ether" }) do
        if self:has(name) and mana.current_mana == 0 then
            self:equip(name)
            press(self, "c")
            for _ = 1, 60 do self:tick() end
            if self:busy() then self:settle() end
        end
    end
    if mana.current_mana == 0 then
        mana.current_mana = mana.max_mana
        self.magic_given = (self.magic_given or 0) + 1
    end
    self:say("magic back to %d", mana.current_mana)
end

-- One tick of getting in line with an enemy and casting at it; `casts` counts the spells each has had. The spell waits until the
-- enemy stands where it is `wanted`.
function Skills:cast_toward(enemy, casts, wanted)
    -- What holds a plate down already must stay there, so nothing is walked into it.
    local function toward(button, other)
        for _, way in ipairs({ button, other }) do
            if not Boxes.before(self, way) then return self:tick(way) end
        end
        self:tick()
    end
    local at = self.app.simulation.position
    local dx, dz = enemy.position.x - at.x, enemy.position.z - at.z
    local across, down = dx > 0 and "right" or "left", dz > 0 and "down" or "up"
    local far, near = across, down
    if math.abs(dz) > math.abs(dx) then dx, dz, far, near = dz, dx, down, across end
    if math.abs(dz) > 0.4 then toward(near, far)
    elseif math.abs(dx) > 3 or Boxes.before(self, far) then toward(far, near)
    else
        self:tick(far)
        self:drink_magic()
        if self.app.simulation.facing == FACING[far] and (self.cast_at or 0) + 45 < self.ticks
            and (not wanted or wanted(enemy)) then
            self.cast_at = self.ticks
            -- One that four casts leave as it is stands behind something.
            casts[enemy] = (casts[enemy] or 0) + 1
            if casts[enemy] % 4 == 0 then self.beyond = self.beyond or {} self.beyond[enemy] = self.ticks + 300 end
            self:tick("v")
        else self:tick() end
    end
end

-- Turns an enemy into a snowman, which can be pushed, and beats the others unless it is to `spare` them, going to and
-- fro between those places for more: one pushed into an enemy goes with it.
function Skills:freeze(count, spare, wanted)
    self:equip("Ice")
    local casts, rounds = {}, 0
    for tick = 1, 8000 do
        if self:busy() then self:settle() end
        local stand = 0
        for _, target in ipairs(self.app.targets) do
            if target.position and PushObject.is_pushable(target) then stand = stand + 1 end
        end
        if stand >= (count or 1) then self:say("%d frozen", stand) return spare or self:fight(3000) end
        local enemy = self:threat(20)
        for _ = 1, 320 do if enemy then break end self:tick() enemy = self:threat(20) end
        if not enemy and spare and rounds < 6 then
            -- Others come where the player is far from.
            rounds = rounds + 1
            self:walk(spare[rounds % #spare + 1])
            for _ = 1, 60 do self:tick() end
        elseif not enemy then self:fail("nobody is left to freeze")
        elseif spare and tick % 900 == 0 then
            -- A moving floor may run against the straight way to it.
            self:walk(spare[tick / 900 % #spare + 1])
        end
        if enemy then self:cast_toward(enemy, casts, wanted) end
    end
    self:fail("the spell freezes nobody")
end

-- Turns the creature caged behind a tile into a snowman where it stands: Ice flies over it. A tree there is cut first, as it does over
-- the stump.
function Skills:freeze_behind(x, z, tile_x, tile_y, button)
    local step, tree = Boxes.STEPS[button], self:spot(x, z, tile_x, tile_y)
    local cage = { x = tree.x + step[1], z = tree.z + step[2] }
    -- From half a step back: right before the tree the axe reaches the creature too.
    for _ = 1, 8 do
        if tile_word(self, x, z, tile_x, tile_y) % 8 ~= STUMP then break end
        self:walk({ x = tree.x - step[1] * 1.5, z = tree.z - step[2] * 1.5 }, 0.1)
        self:equip("Battle")
        self:tick(button)
        self:tick("z")
        for _ = 1, 60 do self:tick() end
        self:forget()
    end
    for _ = 1, 10 do
        self:walk({ x = tree.x - step[1], z = tree.z - step[2] }, 0.2)
        self:drink_magic()
        self:equip("Ice")
        self:tick(button)
        self:tick(button)
        self:tick("v")
        for _ = 1, 90 do self:tick() end
        for _, thing in ipairs(self.app.targets) do
            if thing.position and PushObject.is_pushable(thing)
                and math.abs(thing.position.x - cage.x) + math.abs(thing.position.z - cage.z) < 1.2 then
                return self:say("one frozen behind (%d,%d)", tile_x, tile_y)
            end
        end
    end
    self:fail("nothing behind (%d,%d) freezes", tile_x, tile_y)
end

-- Casts Ice from a tile and steers it, tile by tile, along `ways` to the creature at their end.
function Skills:guide_ice(x, z, from, ways)
    for _ = 1, 12 do
        self.gentle = true
        self:walk(self:spot(x, z, from[1], from[2]), 0.1)
        self:drink_magic()
        self:equip("Ice")
        local at, steps = { from[1], from[2] }, {}
        for way in ways:gmatch("%a+") do
            at = { at[1] + Boxes.STEPS[way][1], at[2] + Boxes.STEPS[way][2] }
            steps[#steps + 1] = { way, at[1] * 16 + 8, at[2] * 16 + 16 }
        end
        local at_end = at
        self:tick(steps[1][1])
        self:tick(steps[1][1])
        self:tick("v")
        local index, flown = 1, false
        for _ = 1, 900 do
            local slot
            for _, one in pairs(self.app.attack_runtime.slots) do if one.active and one.function_state == ActiveAttack.FUNCTION_STEERING then slot = one end end
            if flown and not slot or index > #steps then break end
            if slot then
                flown = true
                local step = steps[index]
                local dx, dy = step[2] - slot.runtime.source_x, step[3] - slot.runtime.source_y
                local way = Boxes.STEPS[step[1]]
                if dx * way[1] + dy * way[2] < 3 then index = index + 1 end
                self:tick(steps[math.min(index, #steps)][1])
            else self:tick() end
        end
        for _ = 1, 90 do self:tick() end
        self.gentle = nil
        for _, thing in ipairs(self.app.targets) do
            if thing.position and PushObject.is_pushable(thing) then
                local ends = self:spot(x, z, at_end[1], at_end[2])
                if math.abs(thing.position.x - ends.x) + math.abs(thing.position.z - ends.z) < 1.2 then
                    return self:say("one frozen at the end of the maze")
                end
                self:fail("the Ice struck another on its way")
            end
        end
    end
    self:fail("the Ice never comes to the end of the maze")
end

-- Does something in a room until it is done with the player still there: a blow can throw a hero back onto the stairs he came by.
-- `enter` leads there when the rooms before it have to be set up for it.
function Skills:within(map, x, z, deed, enter)
    for _ = 1, 6 do
        if enter and not self:at(map, x, z) then enter() else self:go(map, x, z) end
        deed()
        if self:at(map, x, z) then return end
    end
    self:fail("%02X(%d,%d) never lets the player finish", map, x, z)
end

-- Breaks what stands on a tile, coming at it in this direction.
function Skills:shatter(x, z, tile_x, tile_y, direction)
    local step, at = Boxes.STEPS[direction], self:spot(x, z, tile_x, tile_y)
    self:equip("Star")
    for _ = 1, 6 do
        self:walk({ x = at.x - step[1] * 1.2, z = at.z - step[2] * 1.2 }, 0.3)
        self:tick(direction)
        self:tick(direction, "z")
        for _ = 1, 60 do self:tick() end
        self:forget()
        local whole = false
        for _, thing in ipairs(self.app.targets) do
            whole = whole or thing.position and PushObject.is_pushable(thing)
                and math.abs(thing.position.x - at.x) + math.abs(thing.position.z - at.z) < 0.6
        end
        if not whole then return self:say("(%d,%d) is free again", tile_x, tile_y) end
    end
    self:fail("what stands on (%d,%d) does not break", tile_x, tile_y)
end

-- Makes snowmen, going to and fro between `places`, until one can be pushed onto the tile, and pushes it there.
function Skills:hold_down(x, z, tile_x, tile_y, places)
    local goal, room = self:spot(x, z, tile_x, tile_y), { x = x, z = z }
    self.gentle = true
    for _ = 1, 6 do
        local things = self:loose(goal)
        -- One may have been frozen right there.
        local first = things[1] and things[1].position
        if first and math.abs(first.x - goal.x) < 0.1 and math.abs(first.z - goal.z) < 0.1 then
            self.placed[things[1]] = true
            return self:say("frozen on (%d,%d)", tile_x, tile_y)
        end
        for _, thing in ipairs(things) do
            if Boxes.next_push(self, thing, goal, room) and self:push(x, z, tile_x, tile_y, true) then return end
        end
        self.gentle = nil
        local stand = #things
        for _ in pairs(self.placed) do stand = stand + 1 end
        local asked = {}
        self:freeze(stand + 1, places, function(enemy)
            local at = Boxes.key(enemy.position)
            if asked[at] == nil then asked[at] = Boxes.next_push(self, { position = enemy.position }, goal, room) ~= nil end
            return asked[at]
        end)
        self.gentle = true
    end
    self:fail("nothing can be pushed onto (%d,%d)", tile_x, tile_y)
end

-- The Mana Shrine's three dragons share one lair, 01(0,0): `below` is the room whose stairs lead up to it, and { x, z } the room on
-- map $01 its own stairs lead on to.
function Skills:dragon(below, byte, bit, beyond)
    self:go(unpack(below))
    self:go(0x01, 0, 0)
    self:beat("the dragon")
    self:expect(byte, bit, "the dragon is beaten")
    self:take(0, 0, 8, 1)
    if not self:at(0x01, unpack(beyond)) then self:fail("the lair does not lead on to 01(%d,%d)", unpack(beyond)) end
end

-- A puzzle that can go wrong, tried again after `leave` has taken the player out of its room.
function Skills:tries(count, puzzle, leave)
    for try = 1, count do
        self.placed = nil
        -- A monster shut in behind a snowman never comes: better to begin again soon.
        self.bides = 7000
        local solved, problem = pcall(puzzle)
        self.gentle, self.bides = nil, nil
        if solved then return end
        if try == count or not tostring(problem):find("STUCK") then error(problem, 0) end
        self:say("once more: %s", problem)
        leave()
    end
end

-- Steps on a floor plate until it has set or cleared a flag.
function Skills:tread(x, z, tile_x, tile_y, byte, bit, set)
    for _ = 1, 6 do
        if self:flag(byte, bit) == set then return self:forget() end
        self:clear()
        self:take(x, z, tile_x, tile_y, function() return self:flag(byte, bit) == set end)
    end
    self:fail("the plate (%d,%d) of (%d,%d) does nothing", tile_x, tile_y, x, z)
end

-- One go at walking onto the nearest rail of this room.
local function board(player)
    local room = player:here().room
    local rails = {}
    for tile_y = 0, 7 do
        for tile_x = 0, 9 do
            if math.floor(tile_word(player, room.x, room.z, tile_x, tile_y) / 0x4000) % 2 == 1 then rails[#rails + 1] = player:spot(room.x, room.z, tile_x, tile_y) end
        end
    end
    if #rails == 0 then player:fail("no rail here") end
    local directions = player:path(function(at)
        local least = math.huge
        for _, rail in ipairs(rails) do least = math.min(least, math.max(math.abs(at.x - rail.x), math.abs(at.z - rail.z))) end
        return least
    end, 0.1)
    if #directions > 0 then return player:follow(directions) end
    -- Thrown onto the rail's very edge: a step to its middle.
    local at, nearest = player.app.simulation.position, rails[1]
    local function off(rail) return math.max(math.abs(at.x - rail.x), math.abs(at.z - rail.z)) end
    for _, rail in ipairs(rails) do if off(rail) < off(nearest) then nearest = rail end end
    local across, down = nearest.x > at.x and "right" or "left", nearest.z > at.z and "down" or "up"
    player:tick(({ across, down, "up" })[math.floor(player.ticks / 30) % 3 + 1])
end

-- Rides FFA's mine cart, which nothing steers, to the room (x, z). Its points are thrown by striking the levers beside the rail
-- in passing: { room x, room z, from and to where on the rail's x a swing hits it, the tile it changes x, y, the button toward it }.
function Skills:ride_to(x, z, weapon, levers)
    local map, before = self:here().map, {}
    for index, lever in ipairs(levers) do before[index] = tile_word(self, lever[1], lever[2], lever[5], lever[6]) end
    self:equip(weapon)
    local swung, passes, still, last = {}, {}, 0, nil
    for _ = 1, 40000 do
        if self:busy() then self:settle() end
        if self:here().map ~= map or self:at(map, x, z) and not self.app.simulation.slide then self:say("off the cart") return end
        -- A blow knocks the hero off the rail.
        if not self.app.simulation.slide then board(self) end
        local button, swing
        for index, lever in ipairs(levers) do
            if self:at(map, lever[1], lever[2]) and tile_word(self, lever[1], lever[2], lever[5], lever[6]) == before[index] then
                local at = self.app.simulation.position.x - lever[1] * 10
                if at > lever[3] and at < lever[4] then
                    button = lever[7]
                    -- One swing a pass, each time a little later, till the arc meets the lever.
                    if not swung[index] then
                        passes[index] = (passes[index] or 0) + 1
                        swung[index] = lever[3] + (passes[index] - 1) % 8 / 8 * (lever[4] - lever[3])
                    end
                    if swung[index] and at >= swung[index] then swing, swung[index] = true, math.huge end
                end
            elseif swung[index] then
                swung[index] = nil
            end
        end
        -- Caught between two rails the hero goes the way they face.
        local at = self.app.simulation.position
        still = last and last.x == at.x and last.z == at.z and still + 1 or 0
        last = at
        if still > 30 then button = ({ "left", "right", "up", "down" })[math.floor(still / 20) % 4 + 1] end
        self:tick(button, swing and "z" or nil)
    end
    self:fail("the cart never comes to (%d,%d)", x, z)
end

-- Swings the Chain at a post from a tile, over whatever lies between. `near`: one tile's pull is all the way.
function Skills:chain(x, z, tile_x, tile_y, button, near)
    for try = 1, 21 do
        if #self:enemies() > 0 then self:fight(500) end
        local stand = self:spot(x, z, tile_x, tile_y)
        -- Then half a step to either side, for the post may stand a little higher or lower than the hero.
        local aside = try > 14 and -0.25 or try > 7 and 0.25 or 0
        if button == "left" or button == "right" then stand.z = stand.z + aside else stand.x = stand.x + aside end
        self:walk(stand, aside == 0 and 0.3 or 0.1)
        self:equip("Chain")
        -- With a full Will bar the chain flies a tile farther, which some gaps are made for: every other throw waits for it.
        if try % 2 == 0 then
            for _ = 1, 3000 do
                if self:busy() or self.app.will_charge.charge >= Will.MAX_CHARGE then break end
                self:tick()
            end
        end
        -- From the brink the chain, three tiles long, reaches farthest; a nearer post it only catches from farther back.
        for _ = 1, ({ 8, 10, 1, 4, 16, 12, 2 })[(try - 1) % 7 + 1] do self:tick(button) end
        local from = self.app.simulation.position
        from = { x = from.x, z = from.z }
        self:tick(button, "z")
        -- The chain pulls by whole tiles; a step begun is only walked to its end.
        local at, pulled = from, false
        for _ = 1, 90 do
            self:tick()
            local now = self.app.simulation.position
            pulled = pulled or math.abs(now.x - at.x) + math.abs(now.z - at.z) > 0.5
            at = { x = now.x, z = now.z }
        end
        local way = Boxes.STEPS[button]
        local far = (at.x - from.x) * way[1] + (at.z - from.z) * way[2]
        local function off(position) return math.abs(position.x - from.x) + math.abs(position.z - from.z) end
        -- After one tile the chain may have let go before the gap: then the hero can still walk back.
        if pulled and (far > 1.3 or far > 0.8 and (near or select(2, self:path(off, 0.6, 10)))) then
            self:forget()
            self:say("the chain pulls the hero over")
            -- In a fight it would throw itself at posts.
            if self:has("Star") then self:equip("Star") end
            return
        end
    end
    self:fail("the chain finds no hold from (%d,%d) of (%d,%d)", tile_x, tile_y, x, z)
end

-- Opens the room's story chest, by walking into it.
function Skills:open_chest(what, kind)
    for _ = 1, 120 do if self:person() then break end self:tick() end
    -- A fight may have run into the chest already.
    for _ = 1, what and 4 or 1 do
        if what and self:has(what, kind) then break end
        self:talk()
    end
    if what and not self:has(what, kind) then self:fail("the chest does not give %s", what) end
    self:say("found %s", what or "something")
end

-- Carried round by a floor, throws the chain toward `button` on passing the tile, and is pulled off to the post there.
function Skills:chain_in_passing(x, z, tile_x, tile_y, button)
    self:equip("Chain")
    local at, facing, throws, off = self:spot(x, z, tile_x, tile_y), FACING[button], 0, 0
    for _ = 1, 20000 do
        local simulation = self.app.simulation
        local here = simulation.position
        off = simulation.slide and 0 or off + 1
        -- The floor draws the chain along with the hero. Every round is the same to the pixel, so each throw comes at another moment.
        local ahead = ({ 1.25, 1.5, 1, 1.75, 0.75, 0.5, 0.25, 0 })[throws % 8 + 1]
        if off > 120 then
            board(self)
        elseif simulation.slide and simulation.facing == facing and math.abs(here.x - at.x - ahead) < 0.2
            and math.abs(here.z - at.z) < 0.6 then
            throws = throws + 1
            self:tick(button, "z")
            for _ = 1, 90 do self:tick() end
            if not simulation.slide then self:forget() self:say("the chain pulls the hero off the floor") return end
        else self:tick(button) end
        if self:busy() then self:settle() end
    end
    self:fail("the floor never brings the hero past (%d,%d)", tile_x, tile_y)
end

-- Trade is tools/story/trade.lua.
return function(Player) for name, skill in pairs(Skills) do Player[name] = skill end end
