-- What the scripted player does with its things: choosing them in the menu, using them on tiles, opening chests, buying.
local MetatileAttributes = require("love.game.room_metatile_attributes")
local NativeMenu = require("love.game.native_menu")
local PushObject = require("love.app.push_object")

local Skills = {}

local function press(player, button)
    player:tick(button)
    player:tick()
end

local PAGES = { [NativeMenu.ITEMS] = "item_definitions", [NativeMenu.MAGIC] = "spell_definitions",
    [NativeMenu.EQUIPMENT] = "equipment_definitions" }

-- The menu page and row that hold something by its name in the ROM; `kind` "item" tells the Bronze Key from bronze armour,
-- and a number is the thing's own, where gear shares a name.
local function find(player, name, kind)
    local menu = player.app.player_menu
    local page, cursor = menu.page, menu.cursor
    for candidate, definitions in pairs(PAGES) do
        menu.page = candidate
        for row, entry in ipairs(menu:entries()) do
            local definition = player.app.inventory[definitions][entry.id]
            if definition and definition.name:match("^%s*(.-)%s*$") == name and (not kind or kind == entry.id or candidate == NativeMenu.ITEMS and kind == "item") then
                menu.page, menu.cursor = page, cursor
                return candidate, row, entry
            end
        end
    end
    menu.page, menu.cursor = page, cursor
end

function Skills:has(name, kind) return find(self, name, kind) ~= nil end

-- Chooses an item, a spell or gear in the menu, by the buttons; `id` is the gear's own number, where names are shared.
function Skills:equip(name, id)
    if self:busy() then self:settle() end
    local menu = self.app.player_menu
    local page, row = find(self, name, id)
    if not page then self:fail("no %s in the pack", name) end
    if self.chosen == name then return end
    for _ = 1, 60 do if menu:is_open() then break end press(self, "m") end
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
        self:clear()
        for _ = 1, 200 do if self.app.player_hurt.timer == 0 then break end self:tick() end
        self:take(x, z, tile_x, tile_y, function() return tile_word(self, x, z, shows_x, shows_y) ~= before end)
        if tile_word(self, x, z, shows_x, shows_y) ~= before then self:forget() self:say("a switch at (%d,%d)", tile_x, tile_y) return end
    end
    self:fail("the switch (%d,%d) of (%d,%d) does nothing", tile_x, tile_y, x, z)
end

-- Pushes the room's statue, snowman or empty chest onto a tile, which holds the switch there down.
function Skills:push(x, z, tile_x, tile_y)
    local goal, turned = self:spot(x, z, tile_x, tile_y), false
    local function object()
        for _, target in ipairs(self.app.targets) do
            if target.position and PushObject.is_pushable(target) then return target end
        end
        self:fail("nothing to push here")
    end
    for _ = 1, 24 do
        local at = object().position
        local dx, dz = goal.x - at.x, goal.z - at.z
        if math.abs(dx) < 0.1 and math.abs(dz) < 0.1 then self:forget() self:say("pushed onto (%d,%d)", tile_x, tile_y) return end
        local across = math.abs(dx) >= 0.1 and (not turned or math.abs(dz) < 0.1)
        local way = across and { dx > 0 and 1 or -1, 0, dx > 0 and "right" or "left" } or { 0, dz > 0 and 1 or -1, dz > 0 and "down" or "up" }
        self:walk({ x = at.x - way[1] * 1.3, z = at.z - way[2] * 1.3 }, 0.4)
        local still = 0
        for _ = 1, 400 do
            local pushed, me = object().position, self.app.simulation.position
            local off = across and goal.x - pushed.x or goal.z - pushed.z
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
    local before = tile_word(self, x, z, tile_x, tile_y)
    for try = 1, 3 * #SIDES do
        local side = SIDES[(try - 1) % #SIDES + 1]
        if try > #SIDES and #self:enemies() > 0 then self:fight(1500) end
        local from = { x = target.x + side[1], z = target.z + side[2] }
        local off, short = self:walk(from, 0.3)
        if off and not short then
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
function Skills:cut_way(weapon, tiles)
    for _, at in ipairs(tiles) do
        local x, z = math.floor(at[1] / 10), math.floor(at[2] / 8)
        -- One blow may have cut the next tile as well.
        if not self:is_open(x, z, at[1] % 10, at[2] % 8) then self:clear_tile(x, z, at[1] % 10, at[2] % 8, "z", weapon) end
    end
end

local ROCK = 2

-- With the way to `target` in this room blocked, takes the Mattock to the rock in reach that lies nearest to it; false with none.
function Skills:break_rock(target)
    if not self:has("Mattok") then return false end
    local room = self:here().room
    local best, least
    for tile_y = 0, 7 do
        for tile_x = 0, 9 do
            local word = tile_word(self, room.x, room.z, tile_x, tile_y)
            if word % 0x40 < 0x30 and word % 8 == ROCK then
                local spot = self:spot(room.x, room.z, tile_x, tile_y)
                local off = math.abs(spot.x - target.x) + math.abs(spot.z - target.z)
                local _, short = self:path(function(at) return math.abs(at.x - spot.x) + math.abs(at.z - spot.z) end, 1.3)
                if not short and (not least or off < least) then best, least = { tile_x, tile_y }, off end
            end
        end
    end
    return best ~= nil and self:clear_tile(room.x, room.z, best[1], best[2], "s")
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

-- Steps on a floor plate until it has opened a door of its room.
function Skills:tread_door(x, z, tile_x, tile_y, side)
    for _ = 1, 6 do
        if self:door_open(side) then return self:forget() end
        self:clear()
        self:take(x, z, tile_x, tile_y, function() return self:door_open(side) end)
    end
    self:fail("the plate (%d,%d) of (%d,%d) opens no door", tile_x, tile_y, x, z)
end

-- Turns an enemy into a snowman, which can be pushed, and beats the others: one pushed into an enemy goes with it.
function Skills:freeze()
    self:equip("Ice")
    for tick = 1, 4000 do
        if self:busy() then self:settle() end
        for _, target in ipairs(self.app.targets) do
            if target.position and PushObject.is_pushable(target) then self:say("a snowman stands") return self:fight(3000) end
        end
        local enemy, at = self:threat(20), self.app.simulation.position
        for _ = 1, 90 do if enemy then break end self:tick() enemy = self:threat(20) end
        if not enemy then self:fail("nobody is left to freeze") end
        local dx, dz = enemy.position.x - at.x, enemy.position.z - at.z
        local across, down = dx > 0 and "right" or "left", dz > 0 and "down" or "up"
        local far, near = across, down
        if math.abs(dz) > math.abs(dx) then dx, dz, far, near = dz, dx, down, across end
        if math.abs(dz) > 0.4 then self:tick(near)
        elseif math.abs(dx) > 5 then self:tick(far)
        else self:tick(far) self:tick(tick % 8 == 0 and "v" or nil) end
    end
    self:fail("the spell freezes nobody")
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
    for _ = 1, 12000 do
        if self:busy() then self:settle() end
        if self:here().map ~= map or self:at(map, x, z) and not self.app.simulation.slide then self:say("off the cart") return end
        -- A blow knocks the hero off the rail.
        if not self.app.simulation.slide then board(self) end
        local button, swing
        for index, lever in ipairs(levers) do
            if self:at(map, lever[1], lever[2]) and tile_word(self, lever[1], lever[2], lever[5], lever[6]) == before[index] then
                local at = self.app.simulation.position.x - lever[1] * 10
                if at > lever[3] and at < lever[4] then button, swing = lever[7], self.ticks % 4 == 0 end
            end
        end
        self:tick(button, swing and "z" or nil)
    end
    self:fail("the cart never comes to (%d,%d)", x, z)
end

-- Swings the Chain at a post from a tile, over whatever lies between.
function Skills:chain(x, z, tile_x, tile_y, button)
    for try = 1, 6 do
        if #self:enemies() > 0 then self:fight(1500) end
        self:walk(self:spot(x, z, tile_x, tile_y), 0.3)
        self:equip("Chain")
        -- From the brink the chain, three tiles long, reaches farthest; a nearer post it only catches from farther back.
        for _ = 1, ({ 8, 1, 4, 16, 12, 2 })[try] do self:tick(button) end
        local from = self.app.simulation.position
        from = { x = from.x, z = from.z }
        self:tick(button, "z")
        for _ = 1, 90 do self:tick() end
        local at = self.app.simulation.position
        if math.abs(at.x - from.x) + math.abs(at.z - from.z) > 0.8 then self:forget() self:say("the chain pulls the hero over") return end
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

-- Gold that a price asks for and the purse lacks is given, and counted.
function Skills:afford(price)
    local progression = self.app.progression
    if progression.money < price then
        self.given_gold = (self.given_gold or 0) + price - progression.money
        progression.money = price
    end
end

-- Buys from the salesman here, `wanted` as { name, count, price }, the price for things of one name. What he offers first is taken: yes is the answer to everything.
function Skills:buy(...)
    local window = self.app.shop_window
    for _, want in ipairs({ ... }) do
        for _ = 1, want[2] do
            self:walk_into(self:person(1), function() return self:busy() ~= nil end)
            for _ = 1, 3000 do
                if window:is_open() then break end
                press(self, "z")
                for _ = 1, 8 do self:tick() end
            end
            if not window:is_open() then self:fail("no shop opens") end
            local row, entry
            for index, candidate in ipairs(window.stock) do
                if candidate.name and candidate.name:gsub("%s+$", "") == want[1] and (not want[3] or candidate.price == want[3]) then row, entry = index, candidate end
            end
            if not row then self:fail("%s is not sold here", want[1]) end
            self:afford(entry.price)
            press(self, "z")
            while window.cursor ~= row do press(self, "down") end
            press(self, "z")
            self:settle()
        end
        self:say("bought %d %s", want[2], want[1])
    end
end

return function(Player) for name, skill in pairs(Skills) do Player[name] = skill end end
