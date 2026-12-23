local DamageReaction = require("love.game.damage_reaction")
local Target = require("love.game.target")
local NpcActor = require("love.game.npc_actor")
local NpcDeathRewards = require("love.game.npc_death_rewards")
local DeathChestConversion = require("love.game.death_chest_conversion")
local DeathChestPosition = require("love.game.death_chest_position")

local NpcRuntime = {}
NpcRuntime.__index = NpcRuntime

local function copy_state(target, state)
    for key, value in pairs(state) do
        target[key] = value
    end
end

function NpcRuntime.new(targets, world, random_state, behavior_table, obstruction, progression,
    room_spawn_types)
    local runtime = setmetatable({ targets = {}, actors = {}, world = nil,
        random_state = nil, behavior_table = nil, obstruction = obstruction, progression = nil,
        death_rewards = nil, last_death_reward = nil, last_death_chest_selection = nil,
        room_spawn_types = nil }, NpcRuntime)
    runtime:set_targets(targets, world, random_state, behavior_table, obstruction, progression,
        room_spawn_types)
    return runtime
end

function NpcRuntime:set_targets(targets, world, random_state, behavior_table, obstruction, progression,
    room_spawn_types)
    self.targets = targets or {}
    self.world = world or self.world
    self.random_state = random_state or self.random_state
    self.behavior_table = behavior_table or self.behavior_table
    self.obstruction = obstruction or self.obstruction
    self.progression = progression or self.progression
    self.room_spawn_types = room_spawn_types
    self.death_rewards = self.progression and self.random_state
        and NpcDeathRewards.new(self.progression, self.random_state) or nil
    self.last_death_reward = nil
    self.last_death_chest_selection = nil
    -- An entry carried into the new list (a companion, or an area whose script runs again) keeps its action.
    local kept = {}
    for index, actor in ipairs(self.actors) do
        if actor.world == self.world then kept[actor.entry] = actor end
    end
    self.actors = {}
    if self.world and self.random_state and self.behavior_table then
        for index, target in ipairs(self.targets) do
            self.actors[index] = kept[target] or NpcActor.new(target, self.world, self.random_state,
                self.behavior_table, self.obstruction)
        end
    end
end

function NpcRuntime:set_room_spawn_types(spawn_types)
    if type(spawn_types) ~= "table" or #spawn_types ~= 3 then
        return { ok = false, error = "room NPC runtime requires three active spawn types" }
    end
    self.room_spawn_types = spawn_types
    return { ok = true }
end

-- The target list is the room lifecycle's entry list, so the lifecycle appends and this builds the actor.
function NpcRuntime:attach_actor(target)
    if type(target) ~= "table" or target.active == false then
        return { ok = false, error = "room NPC runtime can only attach an active target" }
    end
    if not self.world or not self.random_state or not self.behavior_table then
        return { ok = false, error = "room NPC runtime is not configured for dynamic actors" }
    end
    if self.targets[#self.targets] ~= target or #self.actors ~= #self.targets - 1 then
        return { ok = false, error = "room NPC runtime can only attach the lifecycle's newest entry" }
    end
    self.actors[#self.actors + 1] = NpcActor.new(target, self.world, self.random_state,
        self.behavior_table, self.obstruction)
    return { ok = true, index = #self.targets }
end

function NpcRuntime:select_death_chest(target, drop_roll_hit)
    local script_index = target.definition and target.definition.chest_script_index
    assert(type(script_index) == "number", "source NPC death lacks a decoded chest script index")
    local position = target.position
    if drop_roll_hit and script_index ~= 0 then
        local placement = DeathChestPosition.nearest_authored(self.world, target.position)
        assert(placement.ok, placement.error)
        position = placement.position
    end
    local selection = DeathChestConversion.resolve(drop_roll_hit, target.actor_id,
        self.room_spawn_types, script_index, position)
    assert(selection.ok, selection.error)
    self.last_death_chest_selection = selection
    return selection
end

function NpcRuntime:retire_defeated_source(object_id)
    for index, target in ipairs(self.targets) do
        if target.object_id == object_id then
            if target.kind ~= "source_npc" or target.active ~= false then
                return { ok = false, error = "retired NPC must be a defeated source actor" }
            end
            table.remove(self.targets, index)
            if #self.actors > 0 then table.remove(self.actors, index) end
            return { ok = true, object_id = object_id }
        end
    end
    return { ok = false, error = "defeated source NPC is absent from the runtime" }
end

function NpcRuntime:tick(player_position, player_hp)
    local spawn_requests = {}
    local chest_selections = {}
    for index, target in ipairs(self.targets) do
        if target.active ~= false and target.damage_timer > 0 then
            local recovery = DamageReaction.tick(target)
            assert(recovery.ok, recovery.error)
            copy_state(target, recovery.state)
            if recovery.apply_pending_damage then
                local applied = Target.apply_pending_damage(target)
                target.active = not applied.defeated
                if applied.defeated and self.death_rewards then
                    local reward = self.death_rewards:apply({ object_id = target.object_id,
                        actor_id = target.actor_id, collision_flags = target.collision_flags,
                        experience = target.stats and target.stats.experience or 0,
                        gold = target.stats and target.stats.gold or 0 })
                    assert(reward.ok, reward.error)
                    self.last_death_reward = reward
                    if target.kind == "source_npc" then
                        chest_selections[#chest_selections + 1] = {
                            object_id = target.object_id,
                            selection = self:select_death_chest(target, reward.drop_roll_hit == true),
                        }
                    end
                end
            end
        end
        local actor = self.actors[index]
        -- A companion the player rides has no HP and only stands out of sight (03:4EA0).
        if actor and target.active ~= false and target.current_hp > 0 and target.damage_timer == 0
            and player_position then
            local result = actor:tick(player_position, player_hp or 19)
            if result.projectile_spawn_request then
                spawn_requests[#spawn_requests + 1] = {
                    position = target.position,
                    direction = target.direction,
                    owner_object_id = target.object_id,
                    projectile_type = result.projectile_type,
                }
            end
        end
    end
    return { ok = true, spawn_requests = spawn_requests, chest_selections = chest_selections }
end

return NpcRuntime
