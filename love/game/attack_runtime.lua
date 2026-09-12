local Combat = require("love.game.combat")
local ActiveAttack = require("love.game.active_attack")
local DamageReaction = require("love.game.damage_reaction")
local Target = require("love.game.target")
local WeaponDamage = require("love.game.weapon_damage")
local MagicDamage = require("love.game.magic_damage")
local AttackPlacement = require("love.game.attack_record_placement")

local AttackRuntime = {}
AttackRuntime.__index = AttackRuntime

function AttackRuntime.new()
    return setmetatable({
        timeline = nil,
        player_combat = nil,
        random_state = nil,
        hit_targets = {},
        last_hit_target = -1,
        last_collision_direction = 0,
        last_hit_damage = -1,
        source_projector = nil,
        collision_query = nil,
        spell_attack = nil,
        last_error = nil,
    }, AttackRuntime)
end

function AttackRuntime:configure(player_combat, random_state, source_projector, collision_query)
    self.player_combat = player_combat
    self.random_state = random_state
    self.source_projector = source_projector
    self.collision_query = collision_query
end

function AttackRuntime:begin(frame_definition, program, facing, position, targets, spell_attack)
    local timeline = ActiveAttack.new()
    if not timeline:begin(frame_definition, program, facing, position) then
        return false
    end
    self.timeline = timeline
    self.spell_attack = spell_attack
    self.hit_targets = {}
    self.last_hit_target = -1
    self.last_collision_direction = 0
    self.last_hit_damage = -1
    if not self:_resolve_current(targets) then
        self.timeline = nil
        return false
    end
    return true
end

function AttackRuntime:tick(targets)
    if not self.timeline or not self.timeline.active then
        return false
    end
    if not self:_resolve_current(targets) then
        self.timeline = nil
        return true
    end
    self.timeline:tick()
    if not self.timeline.active and self.spell_attack then
        local follow_up_type = self.timeline:follow_up_type()
        local follow_up_frame = follow_up_type and self.spell_attack.follow_up_frames
            and self.spell_attack.follow_up_frames[follow_up_type]
        if follow_up_frame then
            local stream_index = self.spell_attack.stream_index
                or ActiveAttack.normal_stream_index(self.timeline.facing, false)
            local stream = follow_up_frame.programs[stream_index + 1]
            if not self.timeline:begin_follow_up(follow_up_frame, stream) then
                self.timeline = nil
            end
        end
    end
    if self.timeline.active then
        if not self:_resolve_current(targets) then
            self.timeline = nil
            return true
        end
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
        return true
    end
    self.last_error = nil
    local placement = AttackPlacement.place({
        object_id = self.timeline.definition.object_id,
        collision_flags = self.timeline.definition.collision_flags,
        range_pixels = self.timeline.definition.range_pixels,
        record = self.timeline.current_record,
    }, self.timeline.source_position, self.source_projector, self.collision_query)
    if not placement.ok then
        self.last_error = placement.error
        return false
    end
    if placement.remove then return true end
    local attack = placement.slot
    attack.direction = ActiveAttack.FACING_DIRECTION_MASKS[self.timeline.facing + 1]
    local hit = Combat.first_player_attack_hit(attack, targets or {})
    if not hit.hit or self.hit_targets[hit.target_id] then
        return true
    end
    self.hit_targets[hit.target_id] = true
    self.last_hit_target = hit.target_id
    self.last_collision_direction = hit.collision_direction
    self:_apply_hit(targets or {}, hit)
    return true
end

function AttackRuntime:_apply_hit(targets, hit)
    if hit.shielded or not self.player_combat or not self.random_state then
        self.last_hit_damage = 0
        return
    end
    local target
    for _, candidate in ipairs(targets) do
        if candidate.object_id == hit.target_id then
            target = candidate
            break
        end
    end
    assert(target, "attack collision resolved an absent target")
    local stats = target.stats or {}
    local damage
    if self.spell_attack then
        local magic_input = { attack_power = self.spell_attack.magic_power,
            magic_defense = stats.magical_defense or 0, attack_elements = self.spell_attack.attack_elements,
            weapon_bonus_elements = self.player_combat.weapon_bonus_elements,
            weakness_mask = stats.weakness_mask or 0, immunity_mask = stats.immunity_mask or 0,
            charge = self.spell_attack.will_used or 0, random_byte = 0,
            main_game_state = self.player_combat.main_game_state or 0 }
        damage = MagicDamage.resolve(magic_input)
        if damage.ok and not damage.elementally_immune and damage.base_damage > 0 then
            magic_input.random_byte = self.random_state:next_byte()
            damage = MagicDamage.resolve(magic_input)
        end
    else
        local random_byte = self.random_state:next_byte()
        damage = WeaponDamage.resolve({ attack_power = self.player_combat.attack_power,
            physical_defense = stats.physical_defense or 0, attack_elements = self.player_combat.attack_elements,
            weapon_bonus_elements = self.player_combat.weapon_bonus_elements,
            weakness_mask = stats.weakness_mask or 0, immunity_mask = stats.immunity_mask or 0,
            charge = self.player_combat.will_charge, random_byte = random_byte })
    end
    assert(damage.ok, damage.error)
    self.last_hit_damage = damage.queued_damage
    if damage.elementally_immune or damage.base_damage == 0 then
        self.last_hit_damage = 0
        return
    end
    assert(Target.queue_damage(target, damage.queued_damage))
    local reaction = DamageReaction.begin(target, hit.collision_direction)
    assert(reaction.ok, reaction.error)
    for key, value in pairs(reaction.state) do
        target[key] = value
    end
end

return AttackRuntime
