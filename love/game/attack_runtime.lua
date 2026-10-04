local Combat = require("love.game.combat")
local ActiveAttack = require("love.game.active_attack")
local DamageReaction = require("love.game.damage_reaction")
local Target = require("love.game.target")
local WeaponDamage = require("love.game.weapon_damage")
local MagicDamage = require("love.game.magic_damage")
local AttackPlacement = require("love.game.attack_record_placement")

-- The seven-slot attack-object table and its dispatcher pass (bank01
-- runPlayerAttackObjectFunctions $52b3). One pass walks all seven slots and runs whichever
-- function state each holds; a slot that retires during the pass does not stop the others.
--
-- Placement fires from inside that pass, once per record application, which is the guest's own
-- frequency: bank00's tile seam runs when moveGridlessObject moves a slot, not once per tick. The
-- previous shape resolved the current record at begin, again at the top of tick and again at the
-- bottom, so a steady tick queried the collision seam three times for a sprite the guest draws
-- zero times.
local AttackRuntime = {}
AttackRuntime.__index = AttackRuntime

AttackRuntime.SLOT_COUNT = 7
-- bank00 initSpecialAttackTimer $2ec9: the special attack's own budget, in ticks.
AttackRuntime.SPECIAL_ATTACK_TICKS = 480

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
        sound_effect_request = nil,
        last_error = nil,
        slots = {},
        special_timer = 0,
        main_game_state = 0,
    }, AttackRuntime)
end

-- `sound_effect_request` is the playback boundary, injected: the damage reaction's play_sfx id is
-- handed to it at the moment the hit is applied, so it is dispatched once and never re-read from
-- a field that still holds last tick's value.
function AttackRuntime:configure(player_combat, random_state, source_projector, collision_query,
    sound_effect_request)
    self.player_combat = player_combat
    self.random_state = random_state
    self.source_projector = source_projector
    self.collision_query = collision_query
    self.sound_effect_request = sound_effect_request
end

-- The player's attack occupies the slot its frame header names (bank01 playerAttackObjectInit
-- $59d0), so the slot index is data rather than a fixed constant.
-- The launch is two guest calls, not one: bank01 playerUseWeaponOrItem ($5ba8) writes
-- wAttackFrameSpeedTimers[slot] = 1 and wAttackFrameSteps[slot] = 0, then $5b3c calls
-- attackObjectFunctionNormal. So the launch frame itself runs the speed tick, queries the tile seam,
-- uploads the sprite and advances the step -- and retires on the spot when the collision is refused,
-- which is what restores normal input in that same frame (issue 142).
function AttackRuntime:begin(frame_definition, program, facing, position, targets, spell_attack)
    local slot = ActiveAttack.new(0)
    if not slot:begin(frame_definition, program, facing, position) then
        return false
    end
    local index = frame_definition.object_id or 0
    if index < 0 or index >= AttackRuntime.SLOT_COUNT then
        return false
    end
    slot.slot = index
    self.slots = {}
    self.slots[index + 1] = slot
    self.timeline = slot
    self.spell_attack = spell_attack
    self.special_timer = spell_attack and AttackRuntime.SPECIAL_ATTACK_TICKS or 0
    self.hit_targets = {}
    self.last_hit_target = -1
    self.last_collision_direction = 0
    self.last_hit_damage = -1
    slot.speed_timer = 1
    local launched = slot:tick(0, function(active, candidate)
        return self:_placement_verdict(active, candidate)
    end)
    if not launched.ok then
        self.last_error = launched.error
        self:_reset()
        return false
    end
    if not slot.active then
        -- The launch frame retired on the spot. The guest keeps the slot in its table with the
        -- function byte at $00, so the entry stays observable here rather than vanishing.
        self:_reset()
        self.slots[index + 1] = slot
        self.timeline = slot
        return false
    end
    if not self:_resolve_current(slot, targets) then
        self:_reset()
        return false
    end
    return true
end

function AttackRuntime:tick(targets, input_direction)
    local ran = false
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot then
            ran = true
            local result = slot:tick(input_direction or 0, function(active, candidate)
                return self:_placement_verdict(active, candidate)
            end)
            if not result.ok then
                self.last_error = result.error
                self:_reset()
                return true
            end
            self:_resolve_current(slot, targets)
        end
    end
    if self.special_timer > 0 then
        self.special_timer = self.special_timer - 1
        if self.special_timer == 0 then
            for index = 1, AttackRuntime.SLOT_COUNT do
                local slot = self.slots[index]
                if slot and slot.active then
                    slot:retire()
                end
            end
        end
    end
    self:_publish_follow_up(targets)
    if not self:is_active() then
        self:_reset()
    end
    return ran
end

function AttackRuntime:is_active()
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot and slot.active then
            return true
        end
    end
    return false
end

function AttackRuntime:active_slot()
    return self.timeline
end

function AttackRuntime:special_timer_remaining()
    return self.special_timer
end

-- bank01's state-01 conversion writes the main game state directly; the session reads it back here
-- rather than the runtime reaching into the simulation.
function AttackRuntime:main_game_state()
    return self.main_game_state
end

-- Retire every live slot and drop the spell context, keeping the seven-entry table itself: the
-- guest's wAttackFrameFunctions is a fixed seven bytes, so a retired slot reports function $00
-- rather than disappearing, and a probe can still read what the launch left behind.
function AttackRuntime:_reset()
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot and slot.active then
            slot:retire()
        end
    end
    self.timeline = nil
    self.spell_attack = nil
    self.special_timer = 0
end

function AttackRuntime:_placement_verdict(slot, candidate)
    if type(self.source_projector) ~= "function" or type(self.collision_query) ~= "function" then
        return { allowed = false, error = "attack runtime placement is not configured" }
    end
    local anchor = slot.source_position
    local source = self.source_projector(anchor)
    local resolved = candidate or AttackPlacement.candidate(source, slot.current_record)
    if not resolved then
        return { allowed = false, error = "attack record has no source-pixel destination" }
    end
    local collision = self.collision_query(slot.definition.collision_flags, resolved, anchor)
    if type(collision) ~= "table" or collision.ok ~= true or type(collision.allowed) ~= "boolean" then
        return { allowed = false, error = "attack record collision preflight returned an invalid result" }
    end
    return collision
end

function AttackRuntime:_resolve_current(slot, targets)
    if not slot or not slot.active or not slot.current_record then
        return true
    end
    self.last_error = nil
    local anchor = slot.source_position
    local source = self.source_projector and self.source_projector(anchor) or nil
    local candidate = AttackPlacement.candidate(source, slot.current_record)
    if not candidate then
        self.last_error = "attack record has no source-pixel destination"
        return false
    end
    local attack = {
        object_id = slot.definition.object_id,
        collision_flags = slot.definition.collision_flags,
        range_pixels = slot.definition.range_pixels,
        record = slot.current_record,
        position = AttackPlacement.position(anchor, slot.current_record),
        direction = ActiveAttack.FACING_DIRECTION_MASKS[slot.facing + 1],
    }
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

function AttackRuntime:_publish_follow_up(targets)
    if self.timeline and self.timeline.active then
        return
    end
    local slot = self.timeline
    if not slot or not self.spell_attack then
        return
    end
    local follow_up_type = slot:follow_up_type()
    local follow_up_frame = follow_up_type and self.spell_attack.follow_up_frames
        and self.spell_attack.follow_up_frames[follow_up_type]
    if not follow_up_frame then
        return
    end
    local stream_index = self.spell_attack.stream_index
        or ActiveAttack.normal_stream_index(slot.facing, false)
    local stream = follow_up_frame.programs[stream_index + 1]
    if slot:begin_follow_up(follow_up_frame, stream) then
        self.slots[(slot.slot or 0) + 1] = slot
        self.timeline = slot
        self:_resolve_current(slot, targets)
    end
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
    if reaction.play_sfx >= 0 and type(self.sound_effect_request) == "function" then
        local played = self.sound_effect_request(reaction.play_sfx)
        assert(played ~= nil, "the attack runtime sound effect boundary refused a request")
    end
    for key, value in pairs(reaction.state) do
        target[key] = value
    end
end

return AttackRuntime