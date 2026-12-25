local Combat = require("love.game.combat")
local ActiveAttack = require("love.game.active_attack")
local AttackHit = require("love.game.attack_hit")
local Homing = require("love.game.attack_homing")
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
-- wMainGameState is NOT owned here. Attack owns that byte (see love/game/attack.lua); a control byte that
-- asks for another state leaves it in `requested_state` for love/app/player_attack.lua to take.
local AttackRuntime = {}
AttackRuntime.__index = AttackRuntime

AttackRuntime.SLOT_COUNT = 7
-- playerUseWeaponOrItem 01:5B96: a frame of this range leaves wAttackRange as it is.
AttackRuntime.KEEPS_RANGE = 0xFF
-- playerOrFriendlyAttackCollisionHandling 01:5CEE: Ice turns what it strikes into a snowman, and the other
-- spells leave their impact on it.
AttackRuntime.ICE_CLASS, AttackRuntime.SPELL_CLASS = 0x5A, 0x50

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
        spinning = false,
        attack_range = 0,
        stream_index = 0,
        player = nil,
        targets = {},
        homing_target = nil,
        attack_animation_frame = 0,
        frame_source = nil,
        hooks = {},
    }, AttackRuntime)
end

-- `hooks`: heal_player(amount); strike_projectile(position, range_pixels), which answers whether a
-- projectile was there to be struck out of the air; freeze(target), which answers the snowman in its place
-- or nil; weigh_down(snowman), which tries the tiles under it; pull_player(), which draws the player on by a
-- chain and answers the new position; run_script(script) for a tile that runs one; and
-- player_source(position) where FFA has the player standing, when that is not the plain projection.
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

-- The decoded frames a launch can call for: frame_source(type) and the homing fire's curves.
function AttackRuntime:set_frames(frame_source, homing_patterns)
    self.play_frames, self.homing_patterns = frame_source, homing_patterns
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
-- `position` is the player's authored position, `context` what is launched: `special` with a full Will bar
-- (useEquippedWeaponOrItem 01:5A86), and the spell or item with its power and elements.
-- Answers the guest's flag: whether the launch frame left a survivor. A weapon thrown at once does not.
function AttackRuntime:begin(frame_definition, program, facing, position, targets, context)
    self.attack_animation_frame = frame_definition and frame_definition.animation_type or 0
    if not self:_place_player(position, facing) then
        self.last_error = "attack launch has no player source position"
        return false
    end
    if not frame_definition or type(frame_definition.programs) ~= "table" then return false end
    self.stream_index = 0
    for index, candidate in ipairs(frame_definition.programs) do
        if rawequal(candidate, program) then self.stream_index = index - 1 end
    end
    if context and context.stream_index then self.stream_index = context.stream_index end
    local spends = context and (context.attack_spell or context.no_effect)
    self.spell_attack = spends and context or nil
    self.special_timer = context and context.special and AttackRuntime.SPECIAL_ATTACK_TICKS or 0
    self.spinning, self.requested_state, self.script_control = false, nil, false
    self.last_hit_target, self.last_collision_direction, self.last_hit_damage = -1, 0, -1
    self.targets, self.frame_source = targets or {}, self.play_frames
    local launched = self:_launch(frame_definition, program, ActiveAttack.FUNCTION_NORMAL)
    if not launched.ok then
        self.last_error = launched.error
        return false
    end
    self.timeline = self.slots[launched.slot + 1]
    return launched.survivors > 0
end

function AttackRuntime:_place_player(position, facing)
    local project = self.hooks and self.hooks.player_source or self.source_projector
    local source = type(project) == "function" and position and project(position) or nil
    if not AttackPlacement.is_source_position(source) then return false end
    self.player = { position = { x = position.x, y = position.y, z = position.z },
        source = { x = source.x, y = source.y }, facing = facing or self.player and self.player.facing or 0 }
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot and slot.active and slot.player_source then
            slot.anchor_position, slot.player_source = self.player.position, self.player.source
        end
    end
    return true
end

-- playerUseWeaponOrItem 01:5B6D for one slot, and the slot's function once: the launch of a swing, of the
-- frame beside it and of an impact alike.
function AttackRuntime:_launch(frame, program, function_state)
    local index = frame.object_id or 0
    if index < 0 or index >= AttackRuntime.SLOT_COUNT then return failure("attack frame names no attack slot") end
    local slot = self.slots[index + 1] or ActiveAttack.new(index)
    slot.slot = index
    local installed
    if function_state == ActiveAttack.FUNCTION_EFFECT then
        installed = slot:begin_effect(frame, program)
    else
        installed = slot:begin(frame, program, self.player.facing, self.player.position, self.player.source)
        slot.speed_timer = 1
    end
    if not installed then return failure("attack frame has no stream to launch") end
    self.slots[index + 1], self.selected_slot = slot, slot
    if frame.range_pixels ~= AttackRuntime.KEEPS_RANGE then self.attack_range = frame.range_pixels end
    -- $5be5: the launch sound is two bytes before the stream; playSFX masks the request to seven bits.
    if program.launch_sfx and type(self.sound_effect_request) == "function" then
        assert(self.sound_effect_request(program.launch_sfx % 0x80) ~= nil,
            "the attack runtime sound effect boundary refused a request")
    end
    local ran = self:_run_slot(slot, 0)
    if not ran.ok then return ran end
    return { ok = true, slot = index, survivors = ran.survivors }
end

-- One slot's function with the scan its move carries: a blow that takes the slot out leaves no survivor.
function AttackRuntime:_run_slot(slot, input_direction)
    local moved = false
    local result = slot:tick(input_direction, function(active, candidate)
        if self.script_control then return script_controlled_placement() end
        local verdict = self:_placement_verdict(active, candidate)
        moved = verdict.allowed == true
        return verdict
    end, self)
    if not result.ok then
        -- What refuses stops; the rest of the table is left alone.
        self.last_error = result.error
        self:_retire_slot(slot.slot)
        return failure(result.error)
    end
    local survivors = result.survivors or 0
    if moved and slot.active then
        self:_scan(slot)
        if not slot.active then survivors = 0 end
    end
    return { ok = true, survivors = survivors }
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
    if targets then self.targets = targets end
    self.script_control = script_control == true
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot then
            ran = true
            if slot.active then self.selected_slot = slot end
            local result = self:_run_slot(slot, input_direction or 0)
            if not result.ok then return { ok = false, ran = ran, survivors = survivors } end
            survivors = survivors + result.survivors
        end
    end
    return { ok = true, ran = ran, survivors = survivors }
end

-- One whole continuing frame: the dispatcher pass plus the two things bank01 runs around it. That is
-- bank01 gameStateAttack $4ea9-$4ee1 with the state writes left out, because Attack owns that byte.
--
-- `player` is { position, facing } on a tick that can find the player elsewhere than the last: every record
-- lies around the place the player has now (01:5538).
--
-- The special attack's budget only counts in the spinning state it belongs to (gameStateSpecialAttack
-- 01:4DDC): the tick it runs out leaves no slot and no survivor, and says so in `last_pass.expired`.
function AttackRuntime:tick(targets, input_direction, player)
    if player then
        assert(self:_place_player(player.position, player.facing), "the player has no source position to swing from")
    end
    local pass = self:dispatch_pass(targets, input_direction)
    if pass.ok and self.special_timer > 0 then
        self.special_timer = self.special_timer - 1
        if self.special_timer == 0 and self.spinning then
            self:destroy_all()
            pass = { ok = true, ran = true, survivors = 0, expired = true }
        end
    end
    self.last_pass = pass
    if pass.ok and not self:is_active() then
        self:destroy_all()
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
    self:destroy_all()
    self.homing_target, self.homing_at = nil, { x = anchor.x, y = anchor.y }
    self.frame_source, self.script_control = frame_source, true
    self.stream_index = AttackRuntime.EFFECT_STREAM_INDEX
    self.attack_animation_frame = (frame_type - AttackRuntime.EFFECT_FRAME_DELTA) % 256
    return self:launch_follow_up(nil, ActiveAttack.FUNCTION_EFFECT)
end

-- What a slot's function asks of the table.

-- advanceAttackFrameAndCallFunctionNormal 01:5B46 and advanceAttackFrameAndCallFunction07 01:5C9F: the frame
-- $10 on, with the stream of the launch. `requester` is the slot whose control bit 3 asked, if any.
function AttackRuntime:launch_follow_up(requester, function_state)
    local frame_type = (self.attack_animation_frame + AttackRuntime.EFFECT_FRAME_DELTA) % 256
    -- $5b6d: playerUseWeaponOrItem stores the frame type before it reads the pointer.
    self.attack_animation_frame = frame_type
    local frame, frame_error
    if self.frame_source then frame, frame_error = self.frame_source(frame_type) end
    if not frame then
        return failure(string.format("attack frame $%02x does not exist: %s", frame_type, tostring(frame_error)))
    end
    if requester and requester.slot == frame.object_id then
        return failure(string.format("attack frame $%02x launches into the same slot %d that requested it, which "
            .. "no frame of FFA does", frame_type, requester.slot))
    end
    local stream = frame.programs and frame.programs[self.stream_index + 1]
    if not stream then return failure(string.format("attack frame $%02x has no stream to launch", frame_type)) end
    local selected = self.selected_slot
    local launched = self:_launch(frame, stream, function_state)
    if requester then self.selected_slot = selected end
    if not launched.ok then
        return failure(string.format("attack frame $%02x: %s", frame_type, tostring(launched.error)))
    end
    launched.frame_type = frame_type
    return launched
end

function AttackRuntime:enter_state(state)
    self.requested_state = state
    self.spinning = state == ActiveAttack.STATE_SPINNING
end

function AttackRuntime:player_direction()
    return ActiveAttack.FACING_DIRECTION_MASKS[self.player.facing + 1]
end

-- An object's raw Y/X; a boss's part keeps its own, which can lie outside the picture.
function AttackRuntime:_object_source(object)
    if object.boss then return { x = object.x, y = object.y } end
    local source = self.source_projector(object.position)
    return source and { x = math.floor(source.x), y = math.floor(source.y) } or nil
end

function AttackRuntime:seek_target()
    local objects = {}
    for _, target in ipairs(self.targets) do
        local source = Homing.is_target(target) and self:_object_source(target)
        if source then objects[#objects + 1] = { target = target, source = source } end
    end
    table.sort(objects, function(a, b) return a.target.object_id < b.target.object_id end)
    self.homing_target = Homing.pick(objects, self.player.source, self:player_direction())
    return self.homing_target ~= nil
end

-- Where the target is now, or nil once its object is gone.
function AttackRuntime:homing_source()
    local target = self.homing_target
    if not target or target.active == false then return nil end
    return self:_object_source(target)
end

function AttackRuntime:homing_steps(pattern)
    local curve = self.homing_patterns and self.homing_patterns[pattern + 1]
    return curve and curve.steps
end

-- The impact lies on its target, wherever that is, and stays where it last was when the target is gone.
function AttackRuntime:effect_anchor()
    self.homing_at = self:homing_source() or self.homing_at
    return self.homing_at
end

-- $5c78-$5c8d: the end of an impact spends the damage of the spell that made it, damageNpc 03:48D7 or
-- bossTakeDamage 04:45FA, whatever is left of the recoil.
function AttackRuntime:end_effect(slot)
    local target = self.homing_target
    if slot.runtime.collision_flags == AttackRuntime.EFFECT_DAMAGE_COLLISION_FLAGS and target then
        if target.boss then
            target.boss:spend_damage()
        else
            target.damage_due = true
        end
    end
    self:destroy_all()
    return { ok = true }
end

-- .remove_attack_object 01:54B4: a thrown weapon takes the harmless object two slots down with it.
function AttackRuntime:retire_companion_of(slot)
    local companion = self.slots[slot.slot - 1]
    if companion and companion.active and math.floor(companion.runtime.collision_flags / 0x10) == 4 then
        companion:retire_preserving_step()
    end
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
    self:_clear_slots()
    self.timeline, self.spell_attack = nil, nil
    self.special_timer, self.spinning = 0, false
end

function AttackRuntime:_clear_slots()
    for index = 1, AttackRuntime.SLOT_COUNT do
        local slot = self.slots[index]
        if slot and slot.active then
            slot:retire_preserving_step()
        end
    end
end

function AttackRuntime:_placement_verdict(slot, candidate)
    if type(self.collision_query) ~= "function" then
        return { allowed = false, error = "attack runtime placement is not configured" }
    end
    -- An impact that a script did not make lies in the player's room.
    local collision = self.collision_query(slot.runtime.collision_flags, candidate, self.player.position,
        { animation_type = self.attack_animation_frame, step = slot.current_step,
            special = self.stream_index >= ActiveAttack.SPECIAL_HOLDING_STREAM_BASE, facing = self.player.facing })
    if type(collision) ~= "table" or collision.ok ~= true or type(collision.allowed) ~= "boolean" then
        return { allowed = false, error = "attack record collision preflight returned an invalid result" }
    end
    if collision.pull and self.hooks.pull_player then
        self:_place_player(self.hooks.pull_player(collision.source_tile), self.player.facing)
    end
    if collision.script and self.hooks.run_script then self.hooks.run_script(collision.script) end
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
-- The overlap test runs in the room's voxel space, where an object's raw byte past the picture's right or
-- bottom edge is one before its left or top edge.
--
-- `direction` is the guest's register D, not the frame's launch facing: bank01
-- attackObjectFunctionNormal reloads D from the slot's own direction byte at $5509-$5511 before its
-- moveObject call, so a steered or re-entered slot keeps the direction it had. Only the facing code
-- travels: bank03 processHitNpc's checkObjectsCollisionDirection ($4a63) and every `and A,$0f` in the
-- caller's direction chain read the low nibble, and the diagonals carry bit 7 to say "flip the
-- diagonal", so $84 is facing $04 and not facing $84.
local WRAP_X, WRAP_Y = 208, 176

function AttackRuntime:position_of(source_x, source_y)
    local player = self.player
    local x = source_x > WRAP_X and source_x - 0x100 or source_x
    local y = source_y > WRAP_Y and source_y - 0x100 or source_y
    return { x = player.position.x + (x - player.source.x) * AttackPlacement.VOXEL_SCALE, y = player.position.y,
        z = player.position.z + (y - player.source.y) * AttackPlacement.VOXEL_SCALE }
end

function AttackRuntime:_scan(slot)
    slot.current_position = self:position_of(slot.runtime.source_x, slot.runtime.source_y)
    self:_strike({ object_id = slot.slot, collision_flags = slot.runtime.collision_flags,
        range_pixels = self.attack_range, position = slot.current_position, direction = slot.runtime.selector % 16,
        burning = slot.function_state == ActiveAttack.FUNCTION_EFFECT and self.homing_target or nil })
end

-- The player's new place, where the attack drew it; the records lie around it from here on.
function AttackRuntime:tick_player(position, facing)
    return self:_place_player(position, facing)
end

-- The player flies behind the thrown sword as an object of the sword's class (setPlayerCollisionFlags $40,
-- 01:4D0E) and strikes what it passes.
function AttackRuntime:strike_with_player(targets)
    self.targets = targets or self.targets
    self:_strike({ object_id = 4, collision_flags = 0x40, range_pixels = self.attack_range,
        position = self.player.position, direction = self:player_direction() })
end

local function object_class(flags)
    return flags - flags % 0x10
end

function AttackRuntime:_strike(attack)
    self.last_error = nil
    self.collision_scans = self.collision_scans + 1
    -- What heals or refreshes sparkles on the player and strikes nobody. FFA lets it strike whoever stands on the very same pixel,
    -- and then reads a frame past the end of its table.
    if object_class(attack.collision_flags) == AttackRuntime.SPELL_CLASS and not self.spell_attack then return end
    local ice = attack.collision_flags == AttackRuntime.ICE_CLASS
    local targets = self.targets
    if ice then
        -- pushableCollisionHandling 00:2D22: Ice leaves snowmen and chests alone.
        targets = {}
        for _, target in ipairs(self.targets) do
            local class = object_class(target.collision_flags or 0)
            if class ~= 0xA0 and class ~= 0xB0 then targets[#targets + 1] = target end
        end
    end
    if attack.burning then
        -- Fire outlasts a quick enemy's recoil: struck again by the same flames, it would lose the damage still to be spent.
        local others = {}
        for _, target in ipairs(targets) do if target ~= attack.burning then others[#others + 1] = target end end
        targets = others
    end
    local hit = Combat.first_player_attack_hit(attack, targets)
    if not hit.hit then
        -- projectileCollisionHandling's .test_hit 09:443C.
        if self.hooks.strike_projectile then self.hooks.strike_projectile(attack.position, attack.range_pixels) end
        return
    end
    self.last_hit_target, self.last_collision_direction = hit.target_id, hit.collision_direction
    local target
    for _, candidate in ipairs(targets) do
        if candidate.object_id == hit.target_id then target = candidate break end
    end
    assert(target, "attack collision resolved an absent target")
    local struck = AttackHit.strike(self.player_combat, self.random_state, self.spell_attack, target, hit,
        self.hooks.heal_player, self.sound_effect_request)
    self.last_hit_damage = struck.damage
    if not struck.passed and object_class(attack.collision_flags) == AttackRuntime.SPELL_CLASS then
        self:_impact(target, ice)
    end
end

-- playerOrFriendlyAttackCollisionHandling 01:5CC6: the spell is over and its impact begins on what it struck.
function AttackRuntime:_impact(target, ice)
    local struck = target
    if ice then struck = self.hooks.freeze and self.hooks.freeze(target) or nil end
    self:_clear_slots()
    if not struck then return end
    self.homing_target = struck
    if not self.frame_source then return end
    local launched = self:launch_follow_up(nil, ActiveAttack.FUNCTION_EFFECT)
    if not launched.ok then
        self.last_error = launched.error
        return
    end
    self.timeline = self.slots[launched.slot + 1]
    if ice and self.hooks.weigh_down then self.hooks.weigh_down(struck) end
end

return AttackRuntime
