local Input = require("love.input")
local Inventory = require("love.game.inventory")

local NativeMenu = {}
NativeMenu.__index = NativeMenu
NativeMenu.ITEMS, NativeMenu.MAGIC, NativeMenu.EQUIPMENT, NativeMenu.SYSTEM = 1, 2, 3, 4
NativeMenu.PAGE_COUNT = 4
NativeMenu.SYSTEM_OPTIONS = {
    { operation = "save", slot = 1 }, { operation = "save", slot = 2 },
    { operation = "load", slot = 1 }, { operation = "load", slot = 2 },
    { operation = "map", label = "Map" },
    { operation = "ask", label = "Ask your companion" },
}

function NativeMenu.new(inventory, equipment_changed)
    return setmetatable({ inventory = inventory, equipment_changed = equipment_changed,
        open = false, page = NativeMenu.ITEMS, cursor = 1, message = "", pending_command = nil }, NativeMenu)
end

function NativeMenu:set_inventory(inventory)
    self.inventory = inventory
end

function NativeMenu:handle(newly_pressed)
    if not self.open then
        if not Input.pressed(newly_pressed, Input.MENU) then return nil end
        self.open, self.page, self.cursor, self.message, self.pending_command = true, NativeMenu.ITEMS, 1, "", nil
        return { kind = "opened" }
    end
    if Input.pressed(newly_pressed, Input.B) then
        self:close()
        return { kind = "closed" }
    end
    if Input.pressed(newly_pressed, Input.LEFT) then
        self:_set_page(self.page - 1)
        return { kind = "changed" }
    end
    if Input.pressed(newly_pressed, Input.RIGHT) then
        self:_set_page(self.page + 1)
        return { kind = "changed" }
    end
    local entries = self:entries()
    if Input.pressed(newly_pressed, Input.UP) then
        self:_move_cursor(-1, #entries)
        return { kind = "changed" }
    end
    if Input.pressed(newly_pressed, Input.DOWN) then
        self:_move_cursor(1, #entries)
        return { kind = "changed" }
    end
    if Input.pressed(newly_pressed, Input.A) then return self:_select(entries) end
    return { kind = "blocked" }
end

function NativeMenu:close()
    self.open, self.message, self.pending_command = false, "", nil
end

function NativeMenu:is_open()
    return self.open
end

function NativeMenu:set_message(message)
    self.message = message or ""
end

function NativeMenu:entries()
    if self.page == NativeMenu.SYSTEM then
        local result = {}
        for index, option in ipairs(NativeMenu.SYSTEM_OPTIONS) do
            result[index] = { operation = option.operation, slot = option.slot,
                label = option.label or string.format("%s slot %d", option.operation == "save" and "Save" or "Load", option.slot) }
        end
        return result
    end
    if not self.inventory then return {} end
    local result = {}
    if self.page == NativeMenu.ITEMS then
        for slot, stored_id in ipairs(self.inventory.item_slots) do
            if stored_id ~= Inventory.EMPTY_ID then
                result[#result + 1] = { id = stored_id % Inventory.MULTI_USE_MASK,
                    stored_id = stored_id, amount = self.inventory.item_amounts[slot], slot = slot }
            end
        end
    elseif self.page == NativeMenu.MAGIC then
        for slot, spell_id in ipairs(self.inventory.magic_slots) do
            if spell_id ~= Inventory.EMPTY_ID then
                result[#result + 1] = { id = spell_id, stored_id = spell_id, amount = 0, slot = slot }
            end
        end
    else
        for slot, equipment_id in ipairs(self.inventory.equipment_slots) do
            if equipment_id ~= Inventory.EMPTY_ID then
                result[#result + 1] = { id = equipment_id, stored_id = equipment_id,
                    amount = self.inventory.equipment_powers[slot], slot = slot }
            end
        end
    end
    return result
end

function NativeMenu:view(item_definitions, spell_definitions, equipment_definitions)
    item_definitions, spell_definitions, equipment_definitions = item_definitions or {}, spell_definitions or {},
        equipment_definitions or {}
    local entries = self:entries()
    local labels = {}
    for index, entry in ipairs(entries) do
        local label = entry.label
        if self.page == NativeMenu.ITEMS then
            local item = item_definitions[entry.id] or {}
            label = string.format("Item $%02X   x%d   elem $%02X", entry.id, entry.amount or 0,
                item.element_mask or 0)
        elseif self.page == NativeMenu.MAGIC then
            label = string.format("Spell $%02X", entry.id)
        elseif self.page == NativeMenu.EQUIPMENT then
            label = string.format("Equip $%02X   power %d", entry.id, entry.amount or 0)
        end
        labels[index] = { label = label, selected = index == self.cursor }
    end
    return { open = self.open, page = self.page, page_title = ({ "ITEM", "MAGIC", "EQUIP", "SYSTEM" })[self.page],
        options = labels, message = self.message, note = "" }
end

function NativeMenu:_set_page(page)
    self.page = (page - 1) % NativeMenu.PAGE_COUNT + 1
    self.cursor, self.message, self.pending_command = 1, "", nil
end

function NativeMenu:_move_cursor(delta, count)
    if count == 0 then self.cursor = 1; return end
    self.cursor = (self.cursor - 1 + delta) % count + 1
    self.message, self.pending_command = "", nil
end

function NativeMenu:_select(entries)
    if #entries == 0 then
        self.message, self.pending_command = "No entries", nil
        return { kind = "changed", selected = false }
    end
    local entry = entries[self.cursor]
    if entry.operation == "ask" or entry.operation == "map" then
        self:close()
        return { kind = entry.operation }
    end
    if self.page == NativeMenu.SYSTEM then
        local command = { operation = entry.operation, slot = entry.slot }
        if not self.pending_command or self.pending_command.operation ~= command.operation
            or self.pending_command.slot ~= command.slot then
            self.pending_command = command
            self.message = string.format("Press Z again to %s slot %d", entry.operation, entry.slot)
            return { kind = "changed", selected = false }
        end
        self.pending_command, self.message = nil, ""
        return { kind = "execute", operation = entry.operation, slot = entry.slot }
    end
    self.pending_command = nil
    local selected
    if self.page == NativeMenu.ITEMS then
        selected = self.inventory:equip_item(entry.id)
    elseif self.page == NativeMenu.MAGIC then
        selected = self.inventory:equip_magic(entry.id)
    else
        selected = self.inventory:equip_equipment(entry.id)
        if selected and type(self.equipment_changed) == "function" then
            local refreshed = self.equipment_changed()
            selected = refreshed and refreshed.ok == true
            if not selected then self.message = (refreshed and refreshed.error) or "combat refresh failed" end
        end
    end
    if selected then self.message = string.format("Selected $%02X", entry.id)
    elseif self.message == "" then self.message = "Selection failed" end
    return { kind = "changed", selected = selected, page = self.page, id = entry.id }
end

return NativeMenu
