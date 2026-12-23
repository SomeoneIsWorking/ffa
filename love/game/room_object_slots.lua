local Slots = {}
Slots.__index = Slots
Slots.FIRST_OBJECT_ID, Slots.OBJECT_LIMIT, Slots.RUNTIME_LIMIT = 7, 20, 8

local function failure(message)
    return { ok = false, error = message }
end

function Slots.new()
    return setmetatable({ object_in_use = {}, runtime_object_ids = {} }, Slots)
end

function Slots:_free_records()
    local object_id, runtime_slot
    for candidate = Slots.FIRST_OBJECT_ID, Slots.OBJECT_LIMIT - 1 do
        if not self.object_in_use[candidate] then object_id = candidate; break end
    end
    for candidate = 0, Slots.RUNTIME_LIMIT - 1 do
        if self.runtime_object_ids[candidate] == nil then runtime_slot = candidate; break end
    end
    return object_id, runtime_slot
end

function Slots:can_allocate_npc()
    local object_id, runtime_slot = self:_free_records()
    return object_id ~= nil and runtime_slot ~= nil
end

function Slots:allocate_npc()
    local object_id, runtime_slot = self:_free_records()
    if not object_id then return failure("source object table has no free object record") end
    if runtime_slot == nil then
        return failure("source NPC runtime table has no free record after object allocation")
    end
    self.object_in_use[object_id] = true
    self.runtime_object_ids[runtime_slot] = object_id
    return { ok = true, object_id = object_id, runtime_slot = runtime_slot }
end

-- createObject 00:0A74 for an object with no NPC record: a boss's part. Nil when the table is full.
function Slots:allocate_object()
    local object_id = self:_free_records()
    if object_id then self.object_in_use[object_id] = true end
    return object_id
end

function Slots:release_object(object_id)
    self.object_in_use[object_id] = nil
end

function Slots:release_npc(object_id)
    if type(object_id) ~= "number" or object_id ~= math.floor(object_id)
        or object_id < Slots.FIRST_OBJECT_ID or object_id >= Slots.OBJECT_LIMIT then
        return failure("source NPC object ID is outside the allocatable range")
    end
    for slot = 0, Slots.RUNTIME_LIMIT - 1 do
        if self.runtime_object_ids[slot] == object_id then
            self.runtime_object_ids[slot] = nil
            self.object_in_use[object_id] = nil
            return { ok = true, object_id = object_id, runtime_slot = slot }
        end
    end
    return failure("source NPC object has no live runtime record")
end

function Slots:runtime_slot_for_object(object_id)
    for slot = 0, Slots.RUNTIME_LIMIT - 1 do
        if self.runtime_object_ids[slot] == object_id then return slot end
    end
    return nil
end

return Slots
