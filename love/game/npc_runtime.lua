local DamageReaction = require("love.game.damage_reaction")
local Target = require("love.game.target")
local NpcActor = require("love.game.npc_actor")

local NpcRuntime = {}
NpcRuntime.__index = NpcRuntime

local function copy_state(target, state)
    for key, value in pairs(state) do
        target[key] = value
    end
end

function NpcRuntime.new(targets, world, random_state, behavior_table, obstruction)
    local runtime = setmetatable({ targets = {}, actors = {}, world = nil,
        random_state = nil, behavior_table = nil, obstruction = obstruction }, NpcRuntime)
    runtime:set_targets(targets, world, random_state, behavior_table, obstruction)
    return runtime
end

function NpcRuntime:set_targets(targets, world, random_state, behavior_table, obstruction)
    self.targets = targets or {}
    self.world = world or self.world
    self.random_state = random_state or self.random_state
    self.behavior_table = behavior_table or self.behavior_table
    self.obstruction = obstruction or self.obstruction
    self.actors = {}
    if self.world and self.random_state and self.behavior_table then
        for index, target in ipairs(self.targets) do
            self.actors[index] = NpcActor.new(target, self.world, self.random_state,
                self.behavior_table, self.obstruction)
        end
    end
end

function NpcRuntime:tick(player_position, player_hp)
    local spawn_requests = {}
    for index, target in ipairs(self.targets) do
        if target.active ~= false and target.damage_timer > 0 then
            local recovery = DamageReaction.tick(target)
            assert(recovery.ok, recovery.error)
            copy_state(target, recovery.state)
            if recovery.apply_pending_damage then
                local applied = Target.apply_pending_damage(target)
                target.active = not applied.defeated
            end
        end
        local actor = self.actors[index]
        if actor and target.active ~= false and target.damage_timer == 0 and player_position then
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
    return { ok = true, spawn_requests = spawn_requests }
end

return NpcRuntime
