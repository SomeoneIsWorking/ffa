local PlayerStatus = require("love.game.player_status")

local Attack = {}
Attack.__index = Attack

Attack.NORMAL = 0
Attack.NORMAL_ALTERNATE = 1
Attack.ATTACK = 2
-- The special attacks' own states: the sword out and back again, the spin, and the fire that looks for its
-- target (01:4D8F, 01:4C5D, 01:4DCB, 01:4C3E). love/app/player_attack.lua runs them.
Attack.FLYING_SWORD, Attack.SWORD_RETURN, Attack.SPINNING, Attack.HOMING_FIRE = 3, 4, 5, 6
Attack.A_BUTTON = 16
Attack.B_BUTTON = 32
-- wPlayerSpecialFlags bit 1 is the Dark graphic effect, which setDarkGraphicEffect/removeDarkGraphicEffect
-- set and clear alongside OBP1; it is named here so the palette and the input gate read one owner.
Attack.DARK_FLAG = 2
Attack.STONE_FLAG = PlayerStatus.STONE
Attack.MOOGLE_FLAG = PlayerStatus.MOOGLE

function Attack.new()
    return setmetatable({ state = Attack.NORMAL, dispatch_requested = false }, Attack)
end

local function is_normal(state)
    return state == Attack.NORMAL or state == Attack.NORMAL_ALTERNATE
end

local function has_flag(special_flags, flag)
    return math.floor(special_flags / flag) % 2 == 1
end

-- The complete bank01 gameStateNormal $4a29-$4a38 gate as one answer. The routine reads
-- wPlayerSpecialFlags bit 3 and branches straight to the d-pad test when it is set, so the A/B
-- action is skipped and the frame continues into d-pad movement. No other status bit is tested
-- there, so Stone reaches the A/B action exactly as a clear player does, and a buttonless frame
-- always takes the d-pad branch whatever the status. $4982's Stone `res 4, C` is not part of this
-- decision: it is masked away by $48d0 before the animation is formed.
function Attack:route_status(newly_pressed_buttons, special_flags)
    local action_pressed = newly_pressed_buttons % (Attack.B_BUTTON * 2) >= Attack.A_BUTTON
    local moogle = has_flag(special_flags, Attack.MOOGLE_FLAG)
    return {
        action_pressed = action_pressed,
        moogle = moogle,
        action_route = not moogle and action_pressed,
        dpad_route = moogle or not action_pressed,
    }
end

function Attack:route_input(newly_pressed_buttons, attack_objects_active, special_flags)
    self.dispatch_requested = false
    if not is_normal(self.state) then
        return false
    end
    if attack_objects_active then
        return false
    end
    local route = Attack:route_status(newly_pressed_buttons, special_flags or 0)
    if not route.action_route then
        return false
    end
    self:enter_attack_state()
    return true
end

-- The dispatch lifecycle: the three writes bank01 makes to wMainGameState around the attack-object
-- table, in the order the guest makes them. Nothing else decides when the player leaves attack state
-- $02, which is what issue 142 was: the session scheduled a completion out of object lifetime and a
-- refused launch had no writer at all.
--
-- bank01 gameStateNormal .a_or_b_button $4a57-$4a59 writes $02 into wMainGameState BEFORE calling the
-- equipped dispatch at $4a5c, so the state is entered even when the dispatch has nothing to leave
-- behind.
function Attack:enter_attack_state()
    self.state = Attack.ATTACK
    self.dispatch_requested = true
    return self.state
end

-- The one place a nonzero survivor count is honoured and the one place $00 is restored.
--
-- bank01 $4a5f is `ret NZ` on the equipped dispatch's own flag, so a dispatch that left an attack
-- object keeps the player in $02; on Z the routine re-reads wMainGameState at $4a60 and, only if it
-- is still $02, restores $00 at $4a68. The re-read is why a dispatch that claimed the byte itself is
-- not overwritten. gameStateAttack reaches the same two writes at $4ecd / $4edc-$4ede.
--
-- $40 is not special: bank01 gameStateAttack restores $00 on its zero-survivor pass and
-- gameStateFireAutoTarget ($4c4c-$4c4f) restores $00 on a live one. Only "still attack state" and
-- "nonzero" matter here.
function Attack:finish_dispatch(dispatcher_returned_nonzero)
    self.dispatch_requested = false
    if self.state ~= Attack.ATTACK then
        return self.state
    end
    self.state = dispatcher_returned_nonzero and Attack.ATTACK or Attack.NORMAL
    return self.state
end

-- The launch frame. bank01 .a_or_b_button enters $02, calls the equipped dispatch, and settles the
-- state from that dispatch's flag before it returns -- so a collision-refused launch has restored
-- $00 by the time the input routine returns, and the very next input frame reads normal movement.
--
-- `run_dispatch` is the equipped dispatch. It returns what the guest's `$5b30-$5b42` leaves behind:
-- a result whose `survivors` is the launched slot's C. Zero means the launch frame retired that slot,
-- which is what sends .a_or_b_button down the $4a5f-Z path to $4a68.
function Attack:launch_dispatch(run_dispatch)
    self:enter_attack_state()
    return self:finish_dispatch(run_dispatch().survivors > 0), true
end

-- The continuing frame. bank01 gameStateAttack $4ea9-$4ee1:
--
--   $4eae  ld A,[wMainGameState]
--   $4eb1  cp A,$02 / $4eb3 ret NZ     -- the gate: another state never runs the pass
--   $4eca  call runPlayerAttackObjectFunctions
--   $4ecd  ret NZ                       -- a survivor keeps $02
--   $4edc  ld A,$00 / $4ede ld [wMainGameState],A
--
-- The pass at $4eca is unconditional once the gate passes. A table with no live slot is not "nothing
-- to do": the zero-survivor pass is exactly what ends the state, and it is why a dispatch entered
-- with an empty table still completes. `run_pass` returns the same shape as launch_dispatch's, with
-- `survivors` the count bank01 $52c9 assembled in C.
--
-- The second return says whether the pass ran at all, which is the difference between $4eb3's early
-- return and $4eca's call. It is what tells a scheduler not to treat a skipped frame as a completion.
function Attack:advance_attack_state(run_pass)
    if self.state ~= Attack.ATTACK then
        return self.state, false
    end
    return self:finish_dispatch(run_pass().survivors > 0), true
end

return Attack
