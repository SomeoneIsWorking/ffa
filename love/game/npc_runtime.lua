local DamageReaction = require("love.game.damage_reaction")
local Target = require("love.game.target")

local NpcRuntime = {}
NpcRuntime.__index = NpcRuntime

local function copy_state(target, state)
    for key, value in pairs(state) do
        target[key] = value
    end
end

function NpcRuntime.new(targets)
    return setmetatable({ targets = targets or {} }, NpcRuntime)
end

function NpcRuntime:set_targets(targets)
    self.targets = targets or {}
end

function NpcRuntime:tick()
    for _, target in ipairs(self.targets) do
        if target.active ~= false and target.damage_timer > 0 then
            local recovery = DamageReaction.tick(target)
            assert(recovery.ok, recovery.error)
            copy_state(target, recovery.state)
            if recovery.apply_pending_damage then
                local applied = Target.apply_pending_damage(target)
                target.active = not applied.defeated
            end
        end
    end
end

return NpcRuntime
