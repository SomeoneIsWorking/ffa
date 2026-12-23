local DeathChest = require("love.game.death_chest")
local DeathChestPosition = require("love.game.death_chest_position")
local Conversion = require("love.game.death_chest_conversion")
local Slots = require("love.game.room_object_slots")
local NpcRoster = require("love.assets.npc_roster")

local Lifecycle = {}
Lifecycle.__index = Lifecycle

local function failure(message)
    return { ok = false, error = message }
end

function Lifecycle.new(entries, chest_assets, random, world)
    if type(entries) ~= "table" or #entries > Slots.RUNTIME_LIMIT
        or type(chest_assets) ~= "table" or type(chest_assets.actors) ~= "table"
        or not random or type(random.next_byte) ~= "function"
        or not world or type(world.floor_at) ~= "function" then
        return nil, "room NPC lifecycle requires live entries, decoded chests, RNG, and world"
    end
    local self = setmetatable({ entries = entries, chests = {}, assets = chest_assets.actors,
        random = random, world = world, slots = Slots.new() }, Lifecycle)
    for _, entry in ipairs(entries) do
        if entry.kind ~= "source_npc" or entry.active == false then
            return nil, "room NPC lifecycle requires active source entries"
        end
        local allocation = self.slots:allocate_npc()
        if not allocation.ok or allocation.object_id ~= entry.object_id then
            return nil, "room NPC source object allocations disagree with the active roster"
        end
        entry.runtime_slot = allocation.runtime_slot
    end
    return self
end

function Lifecycle:commit_death(object_id, selection)
    local source
    for _, entry in ipairs(self.entries) do
        if entry.object_id == object_id then source = entry; break end
    end
    if not source or source.kind ~= "source_npc" or source.active ~= false
        or type(selection) ~= "table" or not selection.ok then
        return failure("room death requires a defeated source NPC and valid chest selection")
    end
    if self.slots:runtime_slot_for_object(object_id) == nil then
        return failure("room death has no allocated source runtime record")
    end
    if selection.converted and not self.assets[selection.chest_actor_id] then
        return failure("selected death chest has no decoded asset bundle")
    end
    local released = self.slots:release_npc(object_id)
    if not released.ok then return released end
    if not selection.converted then
        return { ok = true, converted = false, released = released }
    end
    local allocation = self.slots:allocate_npc()
    if not allocation.ok then return allocation end
    local created = DeathChest.create(allocation.object_id, allocation.runtime_slot,
        selection.chest_actor_id, selection.position, self.assets[selection.chest_actor_id],
        self.random, selection.open_script_index)
    if not created.ok then return created end
    self.chests[#self.chests + 1] = created.chest
    return { ok = true, converted = true, released = released, chest = created.chest }
end

-- checkForFollower 00:28C2: the companion is the class-$Dx actor in record 0, or there is none.
Lifecycle.FOLLOWER_CLASS = 0xD0
function Lifecycle:follower()
    for _, entry in ipairs(self.entries) do
        if entry.runtime_slot == 0 and entry.active ~= false
            and entry.collision_flags - entry.collision_flags % 16 == Lifecycle.FOLLOWER_CLASS then
            return entry
        end
    end
    return nil
end

function Lifecycle:can_add_source_actor()
    return self.slots:can_allocate_npc()
end

function Lifecycle:add_source_actor(npc_assets, source_entry)
    if type(npc_assets) ~= "table" or type(source_entry) ~= "table" then
        return failure("room story spawn requires NPC assets and a source entry")
    end
    local allocation = self.slots:allocate_npc()
    if not allocation.ok then return allocation end
    source_entry.object_id, source_entry.runtime_slot = allocation.object_id, allocation.runtime_slot
    local entry, entry_error = NpcRoster.entry_from_assets(npc_assets, source_entry, self.random)
    if not entry then
        local released = self.slots:release_npc(allocation.object_id)
        if not released.ok then
            error("room story spawn could not restore a failed object allocation: " .. tostring(released.error))
        end
        return failure(entry_error)
    end
    self.entries[#self.entries + 1] = entry
    return { ok = true, entry = entry }
end

-- A script's delete (destroyNPC 03:4348): the record and its object are free, nothing is rewarded.
function Lifecycle:release_source_actor(object_id)
    for _, entry in ipairs(self.entries) do
        if entry.object_id == object_id then
            local released = self.slots:release_npc(object_id)
            if not released.ok then return released end
            entry.active = false
            return { ok = true, entry = entry, released = released }
        end
    end
    return failure("released source actor is not in the room")
end

function Lifecycle:source_actor(object_id)
    for _, entry in ipairs(self.entries) do
        if entry.object_id == object_id and entry.active ~= false then return entry end
    end
    return nil
end

-- spawnEmptyChest 00:2CBF at the tile nearest `position`, in a free record.
function Lifecycle:add_empty_chest(position)
    local placement = DeathChestPosition.nearest_authored(self.world, position)
    if not placement.ok then return placement end
    local allocation = self.slots:allocate_npc()
    if not allocation.ok then return allocation end
    local created = DeathChest.create(allocation.object_id, allocation.runtime_slot,
        Conversion.EMPTY_CHEST_ACTOR_ID, placement.position,
        self.assets[Conversion.EMPTY_CHEST_ACTOR_ID], self.random)
    if not created.ok then return created end
    self.chests[#self.chests + 1] = created.chest
    return { ok = true, chest = created.chest }
end

function Lifecycle:replace_dynamic_chest(object_id)
    local index, chest
    for candidate, entry in ipairs(self.chests) do
        if entry.object_id == object_id then index, chest = candidate, entry; break end
    end
    if not chest or chest.actor_id == Conversion.EMPTY_CHEST_ACTOR_ID then
        return failure("empty-chest replacement requires a live dynamic chest")
    end
    local placement = DeathChestPosition.nearest_authored(self.world, chest.position)
    if not placement.ok then return placement end
    local released = self.slots:release_npc(object_id)
    if not released.ok then return released end
    local allocation = self.slots:allocate_npc()
    if not allocation.ok then return allocation end
    local created = DeathChest.create(allocation.object_id, allocation.runtime_slot,
        Conversion.EMPTY_CHEST_ACTOR_ID, placement.position,
        self.assets[Conversion.EMPTY_CHEST_ACTOR_ID], self.random)
    if not created.ok then return created end
    self.chests[index] = created.chest
    return { ok = true, chest = created.chest, released = released }
end

-- wNpcRuntimeData's occupied records in slot order: the live source entry or chest holding each.
function Lifecycle:runtime_records()
    local holders = {}
    for _, entry in ipairs(self.entries) do
        if entry.active ~= false then holders[entry.object_id] = entry end
    end
    for _, chest in ipairs(self.chests) do holders[chest.object_id] = chest end
    local records = {}
    for slot = 0, Slots.RUNTIME_LIMIT - 1 do
        local object_id = self.slots.runtime_object_ids[slot]
        if object_id ~= nil then
            local holder = holders[object_id]
            if not holder or holder.runtime_slot ~= slot then
                return nil, string.format("NPC runtime slot %d has no live holder for object %d", slot, object_id)
            end
            records[#records + 1] = holder
        end
    end
    return records
end

function Lifecycle:collision_targets()
    local targets = {}
    for _, entry in ipairs(self.entries) do
        if entry.active ~= false then targets[#targets + 1] = entry end
    end
    for _, chest in ipairs(self.chests) do targets[#targets + 1] = chest end
    return targets
end

return Lifecycle
