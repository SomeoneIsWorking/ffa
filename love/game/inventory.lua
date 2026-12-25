local Inventory = {}
Inventory.__index = Inventory
Inventory.ITEM_CAPACITY = 16
Inventory.MAGIC_CAPACITY = 8
-- FFA's pack holds twelve pieces of gear; this one has room for one of each of the game's forty and some twice (plan 0195).
Inventory.EQUIPMENT_CAPACITY, Inventory.GUEST_EQUIPMENT_CAPACITY = 48, 12
Inventory.EMPTY_ID = 0
Inventory.MULTI_USE_MASK = 0x80
-- Things of a kind share a slot, up to this many uses (plan 0195); FFA gives each its own.
Inventory.STACK_LIMIT = 99
-- What only the story asks for has a page of its own and takes no place among the items (plan 0195): the Bone and Bronze Keys,
-- the Mirror, Amanda, Oil and the bag of Fang. No script asks for the Ruby or the Opal, which are there to be sold.
Inventory.KEY_ITEMS = { [0x20] = true, [0x21] = true, [0x27] = true, [0x2A] = true, [0x2D] = true, [0x3B] = true }
Inventory.CATEGORY_WEAPON = 0x01
Inventory.CATEGORY_ARMOR = 0x02
Inventory.CATEGORY_HELM = 0x04
Inventory.CATEGORY_SHIELD = 0x08
Inventory.EQUIPMENT_CATEGORY_MASK = 0x0F
-- The unified inventory IDs (constants.inc INV_*): spells $01-$08, items $09-$41 (stored as-is),
-- equipment from $42 (stored as INV - $41).
Inventory.LAST_MAGIC_ID, Inventory.LAST_ITEM_ID = 0x08, 0x41

local function failure(message)
    return { ok = false, error = message }
end

local function valid_id(definitions, value)
    return type(value) == "number" and value == math.floor(value) and value > 0 and definitions[value] ~= nil
end

local function copy_array(values)
    local result = {}
    for index, value in ipairs(values) do
        result[index] = value
    end
    return result
end

local function filled(size, value)
    local result = {}
    for index = 1, size do
        result[index] = value
    end
    return result
end

function Inventory.new(item_definitions, spell_definitions, equipment_definitions)
    if type(item_definitions) ~= "table" or next(item_definitions) == nil
        or type(spell_definitions) ~= "table" or next(spell_definitions) == nil
        or type(equipment_definitions) ~= "table" or next(equipment_definitions) == nil then
        return nil, "inventory tables must not be empty"
    end
    return setmetatable({ item_definitions = item_definitions, spell_definitions = spell_definitions,
        equipment_definitions = equipment_definitions, item_slots = filled(Inventory.ITEM_CAPACITY, 0),
        item_amounts = filled(Inventory.ITEM_CAPACITY, 0), magic_slots = filled(Inventory.MAGIC_CAPACITY, 0),
        equipment_slots = filled(Inventory.EQUIPMENT_CAPACITY, 0),
        equipment_powers = filled(Inventory.EQUIPMENT_CAPACITY, 0), equipped_weapon_id = 0,
        equipped_magic_id = 0, equipped_helm_id = 0, equipped_armor_id = 0,
        equipped_shield_id = 0, equipped_item_id = 0, key_items = {} }, Inventory)
end

function Inventory:_first_empty(slots)
    for index, value in ipairs(slots) do
        if value == Inventory.EMPTY_ID then
            return index
        end
    end
    return nil
end

function Inventory:_find_masked(slots, value)
    for index, stored_id in ipairs(slots) do
        if stored_id % Inventory.MULTI_USE_MASK == value then
            return index
        end
    end
    return nil
end

function Inventory:_contains(slots, value)
    return type(value) == "number" and value == math.floor(value) and value > 0
        and self:_find_masked(slots, value) ~= nil
end

function Inventory:_key_place(item_id)
    for place, held in ipairs(self.key_items) do if held == item_id then return place end end
    return nil
end

function Inventory:give_item(item_id)
    if not valid_id(self.item_definitions, item_id) then
        return failure("item ID " .. tostring(item_id) .. " is not in its decoded table")
    end
    local definition = self.item_definitions[item_id]
    if Inventory.KEY_ITEMS[item_id] then
        -- One is as good as two.
        if not self:_key_place(item_id) then self.key_items[#self.key_items + 1] = item_id end
        return { ok = true, added = true, stored_id = item_id, amount = 1 }
    end
    local held = definition.default_amount > 0 and self:_find_masked(self.item_slots, item_id)
    if held then
        if self.item_amounts[held] + definition.default_amount > Inventory.STACK_LIMIT then
            return { ok = true, added = false, reason = "capacity", definition = definition, kind_full = true }
        end
        self.item_amounts[held] = self.item_amounts[held] + definition.default_amount
        return { ok = true, added = true, slot = held, stored_id = self.item_slots[held], amount = self.item_amounts[held] }
    end
    local slot = self:_first_empty(self.item_slots)
    if not slot then
        return { ok = true, added = false, reason = "capacity", definition = definition }
    end
    local stored_id = definition.multi_use and item_id + Inventory.MULTI_USE_MASK or item_id
    self.item_slots[slot] = stored_id
    self.item_amounts[slot] = definition.default_amount
    return { ok = true, added = true, slot = slot, stored_id = stored_id,
        amount = self.item_amounts[slot] }
end

function Inventory:give_magic(spell_id)
    if not valid_id(self.spell_definitions, spell_id) then
        return failure("spell ID " .. tostring(spell_id) .. " is not in its decoded table")
    end
    local slot = self:_first_empty(self.magic_slots)
    if not slot then
        return { ok = true, added = false, reason = "capacity", definition = self.spell_definitions[spell_id] }
    end
    self.magic_slots[slot] = spell_id
    return { ok = true, added = true, slot = slot }
end

function Inventory:give_equipment(equipment_id)
    if not valid_id(self.equipment_definitions, equipment_id) then
        return failure("equipment ID " .. tostring(equipment_id) .. " is not in its decoded table")
    end
    local slot = self:_first_empty(self.equipment_slots)
    if not slot then
        return { ok = true, added = false, reason = "capacity", definition = self.equipment_definitions[equipment_id] }
    end
    self.equipment_slots[slot] = equipment_id
    self.equipment_powers[slot] = self.equipment_definitions[equipment_id].power
    return { ok = true, added = true, slot = slot, power = self.equipment_powers[slot] }
end

function Inventory:contains_item(item_id) return self:_key_place(item_id) ~= nil or self:_contains(self.item_slots, item_id) end
function Inventory:contains_magic(spell_id) return self:_contains(self.magic_slots, spell_id) end
function Inventory:contains_equipment(equipment_id) return self:_contains(self.equipment_slots, equipment_id) end

-- The kind and per-kind ID a unified inventory ID names.
function Inventory.resolve_unified(id)
    if id <= Inventory.LAST_MAGIC_ID then return "magic", id end
    if id <= Inventory.LAST_ITEM_ID then return "item", id end
    return "equipment", id - Inventory.LAST_ITEM_ID
end

function Inventory:is_worn(equipment_id)
    return equipment_id == self.equipped_weapon_id or equipment_id == self.equipped_helm_id
        or equipment_id == self.equipped_armor_id or equipment_id == self.equipped_shield_id
end

-- findSpellItemOrEquipment 00:33CF over wEquippedWeapon..wEquippedItem: the equipped gear and the
-- spell or item on B. The port keeps the spell and item in separate fields; the guest shares one byte.
function Inventory:has_equipped(id)
    local kind, local_id = Inventory.resolve_unified(id)
    if kind == "magic" then return self.equipped_magic_id == local_id end
    if kind == "item" then return self.equipped_item_id % Inventory.MULTI_USE_MASK == local_id end
    return self:is_worn(local_id)
end

-- The same search from wItemInventory: owned anywhere, equipped included.
function Inventory:owns(id)
    local kind, local_id = Inventory.resolve_unified(id)
    if kind == "magic" then return self:contains_magic(local_id) or self:has_equipped(id) end
    if kind == "item" then return self:contains_item(local_id) or self:has_equipped(id) end
    return self:contains_equipment(local_id) or self:has_equipped(id)
end

function Inventory:_remove(slots, value, label)
    if type(value) ~= "number" or value ~= math.floor(value) or value < 1 then
        return false, label .. " ID is invalid"
    end
    local index = self:_find_masked(slots, value)
    if not index then
        return false
    end
    slots[index] = Inventory.EMPTY_ID
    return true, nil, index
end

-- One of a kind goes, with all the uses it came with.
function Inventory:remove_item(item_id)
    if type(item_id) ~= "number" or item_id ~= math.floor(item_id) or item_id < 1 then return false, "item ID is invalid" end
    local key = self:_key_place(item_id)
    if key then table.remove(self.key_items, key) return true end
    local slot = self:_find_masked(self.item_slots, item_id)
    if not slot then return false end
    self:_take(slot, math.max(1, self.item_definitions[item_id].default_amount))
    return true
end

-- Takes `count` uses out of a slot, and answers how many are left; an empty slot leaves the hand too.
function Inventory:_take(slot, count)
    local left = math.max(self.item_amounts[slot] - count, 0)
    if left == 0 then
        if self.equipped_item_id % Inventory.MULTI_USE_MASK == self.item_slots[slot] % Inventory.MULTI_USE_MASK then self.equipped_item_id = 0 end
        self.item_slots[slot] = Inventory.EMPTY_ID
    end
    self.item_amounts[slot] = left
    return left
end

-- An older save's things: those of a kind, each in a slot of its own, are put together, and the story's go to their own page.
function Inventory:combine_items()
    local first = {}
    for slot, stored in ipairs(self.item_slots) do
        local definition = stored ~= 0 and self.item_definitions[stored % Inventory.MULTI_USE_MASK]
        local into = first[stored]
        if definition and Inventory.KEY_ITEMS[stored % Inventory.MULTI_USE_MASK] then
            self:give_item(stored % Inventory.MULTI_USE_MASK)
            self:_take(slot, self.item_amounts[slot])
        elseif definition and definition.default_amount > 0 then
            local amount = math.max(1, self.item_amounts[slot])
            if into and self.item_amounts[into] + amount <= Inventory.STACK_LIMIT then
                self.item_amounts[into] = self.item_amounts[into] + amount
                self.item_slots[slot], self.item_amounts[slot] = Inventory.EMPTY_ID, 0
            else first[stored], self.item_amounts[slot] = slot, amount end
        end
    end
end

function Inventory:remove_magic(spell_id)
    local removed, error_message = self:_remove(self.magic_slots, spell_id, "spell")
    return removed, error_message
end

function Inventory:remove_equipment(equipment_id)
    local removed, error_message, index = self:_remove(self.equipment_slots, equipment_id, "equipment")
    if removed and index then self:clear_equipment_slot(index) end
    return removed, error_message
end

local function valid_slot(slot, capacity)
    return type(slot) == "number" and slot == math.floor(slot) and slot >= 1 and slot <= capacity
end

-- vendorFindAndRemoveSoldItem 02:5272: a sold entry's ID and amount (or power) are zeroed in place.
function Inventory:clear_item_slot(slot)
    if not valid_slot(slot, Inventory.ITEM_CAPACITY) then return failure("item slot " .. tostring(slot) .. " is invalid") end
    self.item_slots[slot], self.item_amounts[slot] = Inventory.EMPTY_ID, 0
    return { ok = true }
end

function Inventory:clear_equipment_slot(slot)
    if not valid_slot(slot, Inventory.EQUIPMENT_CAPACITY) then
        return failure("equipment slot " .. tostring(slot) .. " is invalid")
    end
    self.equipment_slots[slot], self.equipment_powers[slot] = Inventory.EMPTY_ID, 0
    return { ok = true }
end

-- call_02_4db0 02:4DC1-4DF4: the chosen slot and the worn piece trade places, so what was worn goes into the bag.
function Inventory:_equip_category(equipment_id, category, field)
    local definition = self.equipment_definitions[equipment_id]
    local slot = self:_find_masked(self.equipment_slots, equipment_id)
    if not slot or not definition
        or definition.category_flags % (category * 2) < category then
        return false
    end
    local worn = self[field]
    local worn_definition = self.equipment_definitions[worn]
    self.equipment_slots[slot] = worn
    self.equipment_powers[slot] = worn_definition and worn_definition.power or 0
    self[field] = equipment_id
    return true
end

function Inventory:equip_weapon(equipment_id)
    return self:_equip_category(equipment_id, Inventory.CATEGORY_WEAPON, "equipped_weapon_id")
end

function Inventory:equip_equipment(equipment_id)
    local definition = self.equipment_definitions[equipment_id]
    if not self:contains_equipment(equipment_id) or not definition then
        return false
    end
    local category = definition.category_flags % 16
    local fields = { [Inventory.CATEGORY_WEAPON] = "equipped_weapon_id",
        [Inventory.CATEGORY_ARMOR] = "equipped_armor_id", [Inventory.CATEGORY_HELM] = "equipped_helm_id",
        [Inventory.CATEGORY_SHIELD] = "equipped_shield_id" }
    return fields[category] ~= nil and self:_equip_category(equipment_id, category, fields[category])
end

function Inventory:equip_magic(spell_id)
    if not self:contains_magic(spell_id) then return false end
    self.equipped_magic_id = spell_id
    return true
end

function Inventory:equip_item(item_id)
    if type(item_id) ~= "number" or item_id < 1 then return false end
    local index = self:_find_masked(self.item_slots, item_id)
    if not index then return false end
    self.equipped_item_id = self.item_slots[index]
    return true
end

function Inventory:install_equipped_loadout(loadout)
    if type(loadout) ~= "table" then
        return failure("equipped loadout is missing required slots")
    end
    local fields = { weapon_id = { field = "equipped_weapon_id", category = Inventory.CATEGORY_WEAPON },
        helm_id = { field = "equipped_helm_id", category = Inventory.CATEGORY_HELM },
        armor_id = { field = "equipped_armor_id", category = Inventory.CATEGORY_ARMOR },
        shield_id = { field = "equipped_shield_id", category = Inventory.CATEGORY_SHIELD } }
    for key, requirement in pairs(fields) do
        local value = loadout[key]
        local definition = self.equipment_definitions[value]
        if not definition then return failure("equipped loadout has unknown equipment ID " .. tostring(value)) end
        if definition.category_flags % (requirement.category * 2) < requirement.category then
            return failure("equipment ID " .. tostring(value) .. " cannot occupy '" .. key .. "'")
        end
    end
    for key, requirement in pairs(fields) do
        self[requirement.field] = loadout[key]
    end
    return { ok = true }
end

function Inventory:snapshot()
    return { item_slots = copy_array(self.item_slots), item_amounts = copy_array(self.item_amounts),
        magic_slots = copy_array(self.magic_slots), equipment_slots = copy_array(self.equipment_slots),
        equipment_powers = copy_array(self.equipment_powers), equipped_weapon_id = self.equipped_weapon_id,
        equipped_magic_id = self.equipped_magic_id, equipped_helm_id = self.equipped_helm_id,
        equipped_armor_id = self.equipped_armor_id, equipped_shield_id = self.equipped_shield_id,
        equipped_item_id = self.equipped_item_id, key_items = copy_array(self.key_items) }
end

local function valid_array(values, size)
    return type(values) == "table" and #values == size
end

function Inventory:validate(snapshot)
-- equipment_powers is NOT a persisted field: wEquipmentInventoryPowers sits below jp_02_71fb's saved
    -- block, so no save carries it and restore() recomputes it with project_equipment_powers(). A
    -- snapshot without it is therefore the normal shape of a decoded save, not a malformed one; it
    -- is still validated when present.
    local powers_ok = snapshot.equipment_powers == nil
        or valid_array(snapshot.equipment_powers, Inventory.EQUIPMENT_CAPACITY)
    if type(snapshot) ~= "table" or not valid_array(snapshot.item_slots, Inventory.ITEM_CAPACITY)
        or not valid_array(snapshot.item_amounts, Inventory.ITEM_CAPACITY)
        or not valid_array(snapshot.magic_slots, Inventory.MAGIC_CAPACITY)
        or not valid_array(snapshot.equipment_slots, Inventory.EQUIPMENT_CAPACITY)
        or not powers_ok then
        return failure("inventory snapshot has an invalid slot capacity")
    end
    for index, stored_id in ipairs(snapshot.item_slots) do
        if type(stored_id) ~= "number" or stored_id ~= math.floor(stored_id)
            or stored_id < 0 or stored_id > 0xFF then
            return failure("inventory snapshot contains an invalid item slot value")
        end
        local item_id = stored_id % Inventory.MULTI_USE_MASK
        if stored_id ~= 0 and (not valid_id(self.item_definitions, item_id)
            or (stored_id >= Inventory.MULTI_USE_MASK and not self.item_definitions[item_id].multi_use)) then
            return failure("inventory snapshot contains an unknown item ID")
        end
        if type(snapshot.item_amounts[index]) ~= "number" or snapshot.item_amounts[index] ~= math.floor(snapshot.item_amounts[index])
            or snapshot.item_amounts[index] < 0 or snapshot.item_amounts[index] > 0xFF then return failure("inventory item amounts are invalid") end
    end
    -- A save from before the story's things had a page of their own carries none.
    for _, item_id in ipairs(snapshot.key_items or {}) do
        if not Inventory.KEY_ITEMS[item_id] or not valid_id(self.item_definitions, item_id) then
            return failure("inventory snapshot contains an unknown key item")
        end
    end
    for _, spell_id in ipairs(snapshot.magic_slots) do
        if type(spell_id) ~= "number" or spell_id ~= math.floor(spell_id)
            or spell_id < 0 or spell_id > 0xFF
            or spell_id ~= 0 and not valid_id(self.spell_definitions, spell_id) then
            return failure("inventory snapshot contains an unknown spell ID")
        end
    end
    for index, equipment_id in ipairs(snapshot.equipment_slots) do
        if equipment_id ~= 0 and not valid_id(self.equipment_definitions, equipment_id) then
            return failure("inventory snapshot contains an unknown equipment ID")
        end
        -- equipment_powers is optional (see above), so index it only when the snapshot carries it.
        local power = snapshot.equipment_powers and snapshot.equipment_powers[index]
        if power ~= nil and (type(power) ~= "number" or power < 0 or power > 0xFFFF
            or power ~= math.floor(power)) then
            return failure("inventory equipment powers are invalid")
        end
    end
    local equipped = { { "equipped_weapon_id", Inventory.CATEGORY_WEAPON },
        { "equipped_helm_id", Inventory.CATEGORY_HELM }, { "equipped_armor_id", Inventory.CATEGORY_ARMOR },
        { "equipped_shield_id", Inventory.CATEGORY_SHIELD } }
    for _, entry in ipairs(equipped) do
        local value = snapshot[entry[1]]
        local definition = value == 0 and nil or self.equipment_definitions[value]
        if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > 0xFF
            or value ~= 0 and (not definition or definition.category_flags % (entry[2] * 2) < entry[2]) then
            return failure("inventory snapshot has an invalid equipped category")
        end
    end
    if type(snapshot.equipped_magic_id) ~= "number" or snapshot.equipped_magic_id ~= math.floor(snapshot.equipped_magic_id)
        or snapshot.equipped_magic_id < 0 or snapshot.equipped_magic_id > 0xFF
        or type(snapshot.equipped_item_id) ~= "number" or snapshot.equipped_item_id ~= math.floor(snapshot.equipped_item_id)
        or snapshot.equipped_item_id < 0 or snapshot.equipped_item_id > 0xFF then
        return failure("inventory snapshot has invalid equipped IDs")
    end
    local magic_valid = snapshot.equipped_magic_id == 0
    if not magic_valid then
        for _, spell_id in ipairs(snapshot.magic_slots) do
            if spell_id == snapshot.equipped_magic_id then magic_valid = true end
        end
    end
    if not magic_valid then
        return failure("inventory snapshot has an unknown equipped spell")
    end
    if snapshot.equipped_item_id ~= 0 and not valid_id(self.item_definitions,
        snapshot.equipped_item_id % Inventory.MULTI_USE_MASK) then
        return failure("inventory snapshot has an unknown equipped item")
    end
    return { ok = true }
end

-- wEquipmentInventoryPowers lives at $d6b3, below jp_02_71fb's saved block, so no save carries it.
-- loadSRAMInitGame's .loop_equipment walks wEquipmentInventory and looks each entry's power up in
-- equipmentDataTable, writing zero for an empty slot. This is that projection.
function Inventory:project_equipment_powers()
    local powers = filled(Inventory.EQUIPMENT_CAPACITY, 0)
    for index, equipment_id in ipairs(self.equipment_slots) do
        local definition = self.equipment_definitions[equipment_id]
        if definition then powers[index] = definition.power end
    end
    self.equipment_powers = powers
    return powers
end

function Inventory:restore(snapshot)
    local valid = self:validate(snapshot)
    if not valid.ok then return valid end
    self.item_slots, self.item_amounts, self.magic_slots = copy_array(snapshot.item_slots),
        copy_array(snapshot.item_amounts), copy_array(snapshot.magic_slots)
    self.equipment_slots, self.key_items = copy_array(snapshot.equipment_slots), copy_array(snapshot.key_items or {})
    self:project_equipment_powers()
    self.equipped_weapon_id = snapshot.equipped_weapon_id
    self.equipped_helm_id = snapshot.equipped_helm_id
    self.equipped_armor_id = snapshot.equipped_armor_id
    self.equipped_shield_id = snapshot.equipped_shield_id
    self.equipped_magic_id, self.equipped_item_id = snapshot.equipped_magic_id, snapshot.equipped_item_id
    return { ok = true, inventory = self:snapshot() }
end

function Inventory:consume_equipped_item()
    if self.equipped_item_id == 0 then return failure("no item is equipped") end
    return self:consume_item(self.equipped_item_id % Inventory.MULTI_USE_MASK)
end

-- One use of a thing in the pack, in hand or not.
function Inventory:consume_item(item_id)
    if self:_key_place(item_id) then return { ok = true, item_id = item_id, consumed = self:remove_item(item_id), remaining = 0, removed = true } end
    local slot = self:_find_masked(self.item_slots, item_id)
    if not slot then return failure("item " .. tostring(item_id) .. " is not in the item inventory") end
    local left = self:_take(slot, 1)
    return { ok = true, item_id = item_id, consumed = true, remaining = left, removed = left == 0 }
end

return Inventory
