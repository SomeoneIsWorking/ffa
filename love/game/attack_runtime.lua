local Combat = require("love.game.combat")
local ActiveAttack = require("love.game.active_attack")

local AttackRuntime = {}
AttackRuntime.__index = AttackRuntime

function AttackRuntime.new()
    return setmetatable({
        timeline = nil,
        hit_targets = {},
        last_hit_target = -1,
        last_collision_direction = 0,
    }, AttackRuntime)
end

function AttackRuntime:begin(frame_definition, program, facing, position, targets)
    local timeline = ActiveAttack.new()
    if not timeline:begin(frame_definition, program, facing, position) then
        return false
    end
    self.timeline = timeline
    self.hit_targets = {}
    self.last_hit_target = -1
    self.last_collision_direction = 0
    self:_resolve_current(targets)
    return true
end

function AttackRuntime:tick(targets)
    if not self.timeline or not self.timeline.active then
        return false
    end
    self:_resolve_current(targets)
    self.timeline:tick()
    if self.timeline.active then
        self:_resolve_current(targets)
    end
    if not self.timeline.active then
        self.timeline = nil
    end
    return true
end

function AttackRuntime:is_active()
    return self.timeline ~= nil and self.timeline.active
end

function AttackRuntime:_resolve_current(targets)
    if not self.timeline or not self.timeline.active then
        return
    end
    local hit = Combat.first_player_attack_hit(self.timeline:attack_probe(), targets or {})
    if not hit.hit or self.hit_targets[hit.target_id] then
        return
    end
    self.hit_targets[hit.target_id] = true
    self.last_hit_target = hit.target_id
    self.last_collision_direction = hit.collision_direction
end

return AttackRuntime
