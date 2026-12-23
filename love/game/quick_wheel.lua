-- The weapon wheel and the magic wheel (plan 0195): while a wheel's button is held the game stands still and what the player
-- owns of that kind stands in a ring. The directions point at one, the attack button goes round, and letting go takes it.
local Input = require("love.input")
local Inventory = require("love.game.inventory")

local QuickWheel = {}
QuickWheel.__index = QuickWheel

local function trimmed(name) return (name:gsub("%s+$", "")) end

-- What stands in each wheel, its button, what is in use, and how another is taken.
QuickWheel.KINDS = {
    { button = Input.WHEEL,
        entries = function(inventory)
            local ids, list = { inventory.equipped_weapon_id }, {}
            for _, id in ipairs(inventory.equipment_slots) do ids[#ids + 1] = id end
            for _, id in ipairs(ids) do
                local definition = inventory.equipment_definitions[id]
                if definition and definition.category_flags % 2 == Inventory.CATEGORY_WEAPON then
                    list[#list + 1] = { id = id, name = trimmed(definition.name), icon = definition.icon, note = tostring(definition.power) }
                end
            end
            return list
        end,
        in_use = function(inventory) return inventory.equipped_weapon_id end,
        take = function(inventory, id) return inventory:equip_equipment(id) end },
    { button = Input.MAGIC_WHEEL,
        entries = function(inventory)
            local list = {}
            for _, id in ipairs(inventory.magic_slots) do
                local definition = inventory.spell_definitions[id]
                if definition then
                    list[#list + 1] = { id = id, name = trimmed(definition.name), note = definition.mana_cost .. "MP" }
                end
            end
            return list
        end,
        in_use = function(inventory) return inventory.equipped_magic_id end,
        take = function(inventory, id) return inventory:equip_magic(id) end },
}

-- `equipment_changed` refreshes what the player's strength is worked out from.
function QuickWheel.new(equipment_changed)
    return setmetatable({ cursor = 1, entries = {}, equipment_changed = equipment_changed }, QuickWheel)
end

function QuickWheel:is_open() return self.kind ~= nil end

function QuickWheel:close() self.kind = nil end

-- An entry's direction from the ring's middle, the first at the top and on clockwise.
function QuickWheel.place(index, count)
    local angle = (index - 1) * 2 * math.pi / count
    return math.sin(angle), -math.cos(angle)
end

-- Opens the wheel whose button was just pressed. One with nothing in it stays shut.
function QuickWheel:show(inventory, newly_pressed)
    for _, kind in ipairs(QuickWheel.KINDS) do
        if Input.pressed(newly_pressed, kind.button) then
            local entries, seen = {}, {}
            for _, entry in ipairs(kind.entries(inventory)) do
                if not seen[entry.id] then entries[#entries + 1], seen[entry.id] = entry, true end
            end
            -- In the order of FFA's table, so each keeps its place in the ring.
            table.sort(entries, function(a, b) return a.id < b.id end)
            if #entries == 0 then return false end
            self.kind, self.inventory, self.entries, self.cursor = kind, inventory, entries, 1
            for index, entry in ipairs(entries) do if entry.id == kind.in_use(inventory) then self.cursor = index end end
            return true
        end
    end
    return false
end

function QuickWheel:_point(held)
    local function way(more, less) return (Input.pressed(held, more) and 1 or 0) - (Input.pressed(held, less) and 1 or 0) end
    local x, y = way(Input.RIGHT, Input.LEFT), way(Input.DOWN, Input.UP)
    if x == 0 and y == 0 then return end
    local best, nearest = self.cursor, -math.huge
    for index = 1, #self.entries do
        local at_x, at_y = QuickWheel.place(index, #self.entries)
        local near = at_x * x + at_y * y
        if near > nearest + 1e-6 then best, nearest = index, near end
    end
    self.cursor = best
end

-- One tick of an open wheel. Letting go takes what is pointed at; B or the menu button leaves things as they are.
function QuickWheel:handle(held, newly_pressed)
    local function pressed(...)
        for _, button in ipairs({ ... }) do if Input.pressed(newly_pressed, button) then return true end end
        return false
    end
    if pressed(Input.MENU, Input.B) then
        self:close()
    elseif Input.pressed(held, self.kind.button) then
        if pressed(Input.LEFT, Input.RIGHT, Input.UP, Input.DOWN) then self:_point(held) end
        if pressed(Input.A) then self.cursor = self.cursor % #self.entries + 1 end
    else
        local kind, entry = self.kind, self.entries[self.cursor]
        self:close()
        if entry.id == kind.in_use(self.inventory) then return { ok = true } end
        if not kind.take(self.inventory, entry.id) then return { ok = false, error = entry.name .. " cannot be taken in hand" } end
        return self.equipment_changed()
    end
    return { ok = true }
end

function QuickWheel:view()
    return { open = self:is_open(), entries = self.entries, cursor = self.cursor }
end

return QuickWheel
