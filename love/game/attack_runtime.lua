local Combat = require("love.game.combat")
local ActiveAttack = require("love.game.active_attack")
local DamageReaction = require("love.game.damage_reaction")
local Target = require("love.game.target")
local WeaponDamage = require("love.game.weapon_damage")
local MagicDamage = require("love.game.magic_damage")
local AttackPlacement = require("love.game.attack_record_placement")
local AttackAssets = require("love.assets.attack")

-- The seven-slot attack-object table and its dispatcher pass (bank01
-- runPlayerAttackObjectFunctions $52b3). One pass walks all seven slots and runs whichever
-- function state each holds; a slot that retires during the pass does not stop the others, and a
-- slot whose function byte is $00 is skipped entirely rather than dispatched into attackObjectFunctionNop
-- ($52bc-$52bd), so it contributes nothing to the survivor count C.
--
-- Placement fires from inside that pass, once per record application, which is the guest's own
-- frequency: bank00's tile seam runs when moveGridlessObject moves a slot, not once per tick. The
-- enemy scan rides that same seam for the same reason (see _scan), so a steady tick queries neither.
--
-- wMainGameState is NOT owned here. Attack owns that byte (see love/game/attack.lua): the launch,
-- the state-$02 gate and the two $00 restores are writes to it, and a second copy is how issue 142
-- lost the connection between the table and the player state.
local AttackRuntime = {}
AttackRuntime.__index = AttackRuntime

AttackRuntime.SLOT_COUNT = 7
-- 03:4724 and 04:44AE: the Blood Sword gives a quarter of the damage back as HP.
AttackRuntime.BLOOD_SWORD_ID, AttackRuntime.IMMUNE_SFX = 9, 0x15

-- bank00 initSpecialAttackTimer $2ec9 arms timer $01e0 from timerNew, bank01 useSpecialAttack
-- $5a8f-$5a92 starts it, and bank01 gameStateSpecialAttack $4ddf is what checks it. The budget is
-- 480 ticks: the guest producer measures it by running the real timer and the differential compares
-- all three of its samples (launch frame $01e0, one tick before expiry, expiry).
AttackRuntime.SPECIAL_ATTACK_TICKS = 480

-- bank01 createSpecialEffect $5dbe writes $0a to wPlayerCurrentAttackTypeAndFacing, which
-- playerUseWeaponOrItem $5bd6 adds to the frame pointer: the first stream word after the header.
AttackRuntime.EFFECT_STREAM_INDEX = (0x0A - AttackAssets.FRAME_FIXED_BYTES) / 2
AttackRuntime.EFFECT_FRAME_DELTA = 0x10
-- bank01 $5c80: only a class-$50 slot damages the homing target when its stream ends.
AttackRuntime.EFFECT_DAMAGE_COLLISION_FLAGS = 0x50

-- Script control sets wMainGameStateFlags bits 2/3: moveGridlessObject skips the tile check (bank00
-- $091b) and moveObject skips checkNpcsForCollisions ($0973), so the move is never refused.
local function script_controlled_placement()
    return { allowed = true }
end

local function failure(message)
    return { ok = false, error = message }
end


function AttackRuntime.new()
    return setmetatable({
        timeline = nil,
        player_combat = nil,
        random_state = nil,
        last_hit_target = -1,
        last_collision_direction = 0,
        last_hit_damage = -1,
        collision_scans = 0,
        source_projector = nil,
        collision_query = nil,
        spell_attack = nil,
        sound_effect_request = nil,
        last_error = nil,
        last_pass = nil,
        slots = {},
        special_timer = 0,
        homing_target = nil,
        attack_animation_frame = 0,
        frame_source = nil,
        hooks = {},
    }, AttackRuntime)
end

-- `hooks`: heal_player(amount) and strike_projectile(position, range_pixels), which answers whether a
-- projectile was there to be struck out of the air.
-- `sound_effect_request` is the playback boundary, injected: the damage reaction's play_sfx id is
-- handed to it at the moment the hit is applied, so it is dispatched once and never re-read from
-- a field that still holds last tick's value.
function AttackRuntime:configure(player_combat, random_state, source_projector, collision_query,
    sound_effect_request, hooks)
    self.player_combat = player_combat
    self.random_state = random_state
    self.source_projector = source_projector
    self.collision_query = collision_query
    self.sound_effect_request = sound_effect_request
    self.hooks = hooks or {}
end

-- The player's attack occupies the slot its frame header names (bank01 playerAttackObjectInit
-- $59d0), so the slot index is data rather than a fixed constant.
--
-- The launch is three guest steps, not one: bank01 playerUseWeaponOrItem ($5ba8) writes
-- wAttackFrameSpeedTimers[slot] = 1 and wAttackFrameSteps[slot] = 0, $5b33-$5b37 writes function
-- $01 into that one slot, then $5b3c calls attackObjectFunctionNormal. So the launch frame itself
-- runs the speed tick, queries the tile seam, uploads the sprite and advances the step -- and
-- retires on the spot when the collision is refused, which is what restores normal input in that
-- same frame (issue 142).
--
-- The return value is the guest's own launch flag. $5b3c ends with `ld A,C / or A,$00 / ret`, and C
-- is the launched slot's `inc C`, so Z means that one slot retired in the launch frame. bank01
-- .a_or_b_button branches on it at $4a5f and restores wMainGameState to $00 at $4a68.
--
-- The launch writes one slot and clears nothing. Clearing the whole table here retired live slots
-- the guest never touches -- playerAttackObjectInit ($59d0) and playerAttackDestroy ($5d82) are
-- separate routines and the launch calls neither -- which is how a launch could leave the player in
-- attack state $02 with no slot and no scheduled completion.
--
-- `position` is the player's authored position. The record destinations are relative to the player
-- object's source Y/X, which `source_projector` (Terrain:source_pixel_position) gives once here; the
-- player does not move while a slot is live, so it is the Y/X every later record application reads.
function AttackRuntime:begin(frame_definition, program, facing, position, targets, spell_attack)
    local player_source = type(self.source_projector) == "function" and self.source_projector(position) or nil
    if not player_source then
        self.last_error = "attack launch has no player source position"
        return false
    end
    local slot = ActiveAttack.new(0)
    if not slot:begin(frame_definition, program, facing, position, player_source) then
        return false
    end
    local index = frame_definition.object_id or 0
    if index < 0 or index >= AttackRuntime.SLOT_COUNT then
        return false
    end
    slot.slot = index
    self.slots[index + 1] = slot
    self.timeline = slot
    self.spell_attack = spell_attack
    self.special_timer = spell_attack and AttackRuntime.SPECIAL_ATTACK_TICKS or 0
    self.last_hit_target = -1
    self.last_collision_direction = 0
    self.last_hit_damage = -1
    slot.speed_timer = 1
    local launched = slot:tick(0, function(active, candidate)
        return self:_placement_verdict(active, candidate)
    end)
    if not launched.ok then
        -- A control byte this port does not model refuses from inside the launch's own function call, so
        -- the slot has already applied its record and is still live. Nothing in the guest refuses here,
        -- so this is the one-slot form: the launched slot stops and the other six are left alone, which
        -- is how a stopped slot reads in WRAM.
        self.last_error = launched.error
        self:_retire_slot(index)
        return false
    end
    if not slot.active then
        -- The launch frame retired on the spot, which is the guest's `or A,$00` at $5b40 returning
        -- Z. The guest keeps the slot in its table with the function byte at $00, so the entry stays
        -- observable here rather than vanishing.
        return false
    end
    self:_scan(slot, targets)
    return true
end

-- bank01 runPlayerAttackObjectFunctions ($52b3): one pass over the seven bytes of
-- wAttackFrameFunctions. A slot whose byte is $00 is skipped without being called ($52bc-$52bd),
-- every other slot runs whichever function its byte names, and C is incremented by each function
-- that leaves its slot live. $52c9-$52ca then loads C and compares it with zero, so the routine's
-- flag is Z exactly when nothing survived -- which is the flag bank01 .a_or_b_button branches on at
-- $4a5f and gameStateAttack branches on at $4ecd.
--
-- The pass runs whatever the table holds. A table with no live slot is not "nothing to do": the
-- zero-survivor pass is precisely what ends the player's attack state, and bank01 gameStateAttack
-- calls the dispatcher unconditionally at $4eca once its state-$02 gate has passed. A caller that
-- skips the pass for an empty table cannot distinguish "still attacking" from "already finished".
--
-- `ran` is whether the pass had a slot to dispatch into and `survivors` is the guest's C. They are
-- not the same question, and the lifecycle owner needs the second one.
--
-- `script_control` is wMainGameStateFlags bits 2/3 during a script: no tile verdict and no scan.
function AttackRuntime:dispatch_pass(targets, input_direction, script_control)
    local ran = false
    local survivors = 0
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot then
            ran = true
            -- bank00 $0938: the object move is where the scan runs, and the seam is this callback. A
            -- record application that never reached the seam -- one that only waited on the speed timer
            -- -- did not scan, which is the frequency the guest's own recovery transition depends on.
            local applied = false
            local placement = script_control and script_controlled_placement
                or function(active, candidate)
                    applied = true
                    return self:_placement_verdict(active, candidate)
                end
            local result = slot:tick(input_direction or 0, placement, self)
            if not result.ok then
                -- The same refusal as the launch: the slot that refused stops and contributes no
                -- survivor, and the rest of the table is untouched.
                self.last_error = result.error
                self:_retire_slot(index - 1)
                return { ok = false, ran = ran, survivors = survivors }
            end
            if applied then
                self:_scan(slot, targets)
            end
            survivors = survivors + (result.survivors or 0)
        end
    end
    return { ok = true, ran = ran, survivors = survivors }
end

-- One whole continuing frame: the dispatcher pass plus the two things bank01 runs around it. That is
-- bank01 gameStateAttack $4ea9-$4ee1 with the state writes left out, because Attack owns that byte.
--
--   $4ddf  gameStateSpecialAttack's timerCheckExpiredOrTickAllTimers -- the special attack's budget
--   $4ea0  playerAttackDestroy once that budget has run out
--   $4ebc  call_00_2f3e's player-animation refresh, which writes nothing into this table
--
-- The budget expiry deliberately does not restore wMainGameState itself. bank01 $4de3-$4ea5 does, but
-- on the special attack's own state $05; under attack state $02 the expiry is just a pass that leaves
-- no survivor, and $4edc decides what that means. So the expiry tears the table down and republishes C.
--
-- `last_pass` carries the pass result so a caller branching on bank01 $52c9's C can read the flag after
-- the frame has also spent the budget, and `ran` says whether the pass had a slot to dispatch into --
-- which is how a continuation is told from a frame the gate skipped.
function AttackRuntime:tick(targets, input_direction)
    local pass = self:dispatch_pass(targets, input_direction)
    if pass.ok and self.special_timer > 0 then
        self.special_timer = self.special_timer - 1
        if self.special_timer == 0 then
            -- bank01 $4ea0: playerAttackDestroy, the routine that does walk all seven slots.
            self:destroy_all()
            pass = { ok = true, ran = true, survivors = 0 }
        end
    end
    self.last_pass = pass
    if not pass.ok then
        return pass.ran
    end
    self:_publish_follow_up(targets)
    if not self:is_active() then
        self:_reset()
    end
    return pass.ran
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

-- bank01 createSpecialEffect ($5db6), reached only from bank00 specialEffectInit ($0ece). `anchor` is the
-- anchor object's unsigned Y/X, stored as wFireHomingTarget; `frame_source(type)` decodes
-- attackFrames[type]. The caller then drives dispatch_pass under script control.
function AttackRuntime:begin_special_effect(frame_type, anchor, frame_source)
    if type(frame_source) ~= "function" or type(self.sound_effect_request) ~= "function" then
        return failure("special effect requires an attack-frame source and a sound effect boundary")
    end
    if type(frame_type) ~= "number" or frame_type < 0 or frame_type > 0xFF
        or frame_type ~= math.floor(frame_type) then
        return failure("special effect frame type must be an unsigned byte")
    end
    if not AttackPlacement.candidate(anchor, { source_x_offset = 0, source_y_offset = 0 }) then
        return failure("special effect anchor must be unsigned object pixels")
    end
    self.homing_target = { x = anchor.x, y = anchor.y }
    self:destroy_all()
    self.frame_source = frame_source
    self.attack_animation_frame = (frame_type - AttackRuntime.EFFECT_FRAME_DELTA) % 256
    return self:_launch_effect_frame(nil)
end

-- bank01 advanceAttackFrameAndCallFunction07 ($5c9f): launch attackFrames[wPlayerAttackAnimationFrame + $10] as function
-- $07 and run attackObjectFunction07 once. `requester` is the state-07 slot whose bit-3 record asked.
function AttackRuntime:_launch_effect_frame(requester)
    local frame_type = (self.attack_animation_frame + AttackRuntime.EFFECT_FRAME_DELTA) % 256
    -- $5b6d: playerUseWeaponOrItem stores the frame type before it reads the pointer.
    self.attack_animation_frame = frame_type
    local frame, frame_error = self.frame_source(frame_type)
    if not frame then
        return failure(string.format("special effect frame $%02x has no attack frame: %s", frame_type,
            tostring(frame_error)))
    end
    local index = frame.object_id
    if type(index) ~= "number" or index < 0 or index >= AttackRuntime.SLOT_COUNT then
        return failure(string.format("special effect frame $%02x names no attack slot", frame_type))
    end
    if requester and requester.slot == index then
        return failure(string.format("special effect follow-up frame $%02x launches into the same slot %d"
            .. " that requested it, which is not modelled", frame_type, index))
    end
    local stream = frame.programs and frame.programs[AttackRuntime.EFFECT_STREAM_INDEX + 1]
    local slot = self.slots[index + 1] or ActiveAttack.new(index)
    slot.slot = index
    if not stream or not slot:begin_effect(frame, stream) then
        return failure(string.format("special effect frame $%02x has no stream to launch", frame_type))
    end
    self.slots[index + 1] = slot
    -- $5be9: playSFX masks the request to seven bits.
    local played = self.sound_effect_request(stream.launch_sfx % 0x80)
    assert(played ~= nil, "the attack runtime sound effect boundary refused a request")
    local launched = slot:tick(0, script_controlled_placement, self)
    if not launched.ok then
        self.last_error = launched.error
        self:_retire_slot(index)
        return failure(launched.error)
    end
    return { ok = true, slot = index, frame_type = frame_type }
end

-- The three state-07 callbacks (bank01 attackObjectFunction07 $5bf1).
function AttackRuntime:effect_anchor()
    return self.homing_target
end

function AttackRuntime:launch_follow_up(slot)
    return self:_launch_effect_frame(slot)
end

-- $5c78-$5c8d. damageNpc ($48d7) finds no NPC record for the anchor object and returns, and
-- bossTakeDamage ($45fa) only spends wDamageDoneToBoss, which no boss runtime here accumulates.
function AttackRuntime:end_effect(slot)
    if slot.runtime.collision_flags == AttackRuntime.EFFECT_DAMAGE_COLLISION_FLAGS
        and not self.homing_target then
        return failure("special effect stream ended with no homing target to damage")
    end
    self:destroy_all()
    return { ok = true }
end

-- bank01 playerAttackObjectInit ($59d0) resets one slot: collision class $40, the $00f8 start
-- position and the function byte $00. This is the one-slot form, which is what bank01 $5b3c reaches
-- from inside attackObjectFunctionNormal when a record application refuses.
--
-- `slot_index` is the guest's own object id -- the same value BC carries and the same value a frame
-- header names. wAttackFrameFunctions is addressed from zero; this table is addressed from one, so the
-- conversion lives here and the callers pass the guest's number. Getting that wrong retires nothing at
-- all, silently, because the wrong entry is simply absent.
function AttackRuntime:_retire_slot(slot_index)
    local slot = self.slots[slot_index + 1]
    if slot and slot.active then
        slot:retire()
    end
end

-- bank01 playerAttackDestroy ($5d82): walk the seven bytes once and call playerAttackObjectInit on
-- every nonzero one. That routine writes no program step, so a whole-table teardown takes the
-- step-preserving retirement -- a spent special attack budget at $4ea0 and a session leaving the
-- attack. The seven-byte table itself survives, so a retired slot still reports function $00 rather
-- than disappearing, and a probe can read what the launch left behind.
function AttackRuntime:destroy_all()
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot and slot.active then
            slot:retire_preserving_step()
        end
    end
    self.timeline = nil
    self.spell_attack = nil
    self.special_timer = 0
end

function AttackRuntime:_reset()
    self:destroy_all()
end

function AttackRuntime:_placement_verdict(slot, candidate)
    if type(self.collision_query) ~= "function" then
        return { allowed = false, error = "attack runtime placement is not configured" }
    end
    local anchor = slot.anchor_position
    local resolved = candidate or AttackPlacement.candidate(slot.player_source, slot.current_record)
    if not resolved then
        return { allowed = false, error = "attack record has no source-pixel destination" }
    end
    local collision = self.collision_query(slot.definition.collision_flags, resolved, anchor,
        slot.definition.animation_type)
    if type(collision) ~= "table" or collision.ok ~= true or type(collision.allowed) ~= "boolean" then
        return { allowed = false, error = "attack record collision preflight returned an invalid result" }
    end
    return collision
end

-- One collision scan, at the guest's own frequency.
--
-- bank00 moveGridlessObject ($08d4) is where the tile seam runs, and the enemy scan rides behind it:
-- bank00 $0938 is moveObject's call into checkNpcsForCollisions, which is bank02 $4244's scan that
-- stops at the first nonzero response and hands each hit to bank03 processHitNpc ($4a26). So a scan
-- belongs to a record application, not to a tick. A steady tick applies no record, the guest moves
-- nothing, and therefore scans nothing -- which is why a pass that is only waiting on the speed timer
-- must not resolve the current record.
--
-- The two positions are different spaces and both are needed. The placement candidate is the
-- unsigned-byte source pixel the tile seam asks about (AttackPlacement.candidate); the overlap test
-- runs in the room's voxel space (AttackPlacement.position). The candidate is deliberately not reused
-- here: it has no z, and passing it as the attack position would scan in source pixels.
--
-- `direction` is the guest's register D, not the frame's launch facing: bank01
-- attackObjectFunctionNormal reloads D from the slot's own direction byte at $5509-$5511 before its
-- moveObject call, so a steered or re-entered slot keeps the direction it had. Only the facing code
-- travels: bank03 processHitNpc's checkObjectsCollisionDirection ($4a63) and every `and A,$0f` in the
-- caller's direction chain read the low nibble, and the diagonals carry bit 7 to say "flip the
-- diagonal", so $84 is facing $04 and not facing $84.
function AttackRuntime:_scan(slot, targets)
    if not slot or not slot.active or not slot.current_record then
        return true
    end
    self.last_error = nil
    local anchor = slot.anchor_position
    if not AttackPlacement.candidate(slot.player_source, slot.current_record) then
        self.last_error = "attack record has no source-pixel destination"
        return false
    end
    self.collision_scans = self.collision_scans + 1
    local attack = {
        object_id = slot.definition.object_id,
        collision_flags = slot.definition.collision_flags,
        range_pixels = slot.definition.range_pixels,
        record = slot.current_record,
        position = AttackPlacement.position(anchor, slot.current_record),
        direction = slot.runtime.selector % 16,
    }
    local hit = Combat.first_player_attack_hit(attack, targets or {})
    if not hit.hit then
        -- projectileCollisionHandling's .test_hit 09:443C.
        if self.hooks.strike_projectile then self.hooks.strike_projectile(attack.position, attack.range_pixels) end
        return true
    end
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
        self:_scan(slot, targets)
    end
end

-- .immune 03:47EB: no damage, and the sound of it.
function AttackRuntime:_turn_away()
    self.last_hit_damage = 0
    if type(self.sound_effect_request) == "function" then self.sound_effect_request(AttackRuntime.IMMUNE_SFX) end
end

function AttackRuntime:_apply_hit(targets, hit)
    if hit.shielded or not self.player_combat or not self.random_state then
        self:_turn_away()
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
    local stats, spell = target.stats or {}, self.spell_attack
    local damage
    if spell and not spell.no_effect then
        local magic_input = { attack_power = spell.magic_power,
            magic_defense = stats.magical_defense or 0, attack_elements = spell.attack_elements,
            weapon_bonus_elements = self.player_combat.weapon_bonus_elements,
            weakness_mask = stats.weakness_mask or 0, immunity_mask = stats.immunity_mask or 0,
            charge = spell.will_used or 0, random_byte = 0,
            main_game_state = self.player_combat.main_game_state or 0 }
        damage = MagicDamage.resolve(magic_input)
        if damage.ok and not damage.elementally_immune and damage.base_damage > 0 then
            magic_input.random_byte = self.random_state:next_byte()
            damage = MagicDamage.resolve(magic_input)
        end
    else
        -- An item that swings like a weapon (the Mattock, $48) strikes with the weapon's own power and its
        -- own elements (getPlayerAttackElements 00:3DC0).
        local random_byte = self.random_state:next_byte()
        damage = WeaponDamage.resolve({ attack_power = self.player_combat.attack_power,
            physical_defense = stats.physical_defense or 0,
            attack_elements = spell and spell.attack_elements or self.player_combat.attack_elements,
            weapon_bonus_elements = self.player_combat.weapon_bonus_elements,
            weakness_mask = stats.weakness_mask or 0, immunity_mask = stats.immunity_mask or 0,
            charge = self.player_combat.will_charge, random_byte = random_byte })
    end
    assert(damage.ok, damage.error)
    self.last_hit_damage = damage.queued_damage
    local turned_away = damage.elementally_immune or damage.base_damage == 0
    if not turned_away and not (spell and not spell.no_effect)
        and self.player_combat.weapon_id == AttackRuntime.BLOOD_SWORD_ID and self.hooks.heal_player then
        self.hooks.heal_player(math.floor(damage.queued_damage / 4))
    end
    if target.boss then
        if turned_away then
            self.last_hit_damage = 0
            target.boss:refuse_hit()
        else
            target.boss:hit(damage.queued_damage)
        end
        return
    end
    if turned_away then
        self:_turn_away()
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