local PlayerShieldBlock = require("love.game.player_shield_block")
local PlayerShieldContactReaction = require("love.game.player_shield_contact_reaction")
local CollisionDirection = require("love.game.collision_direction")

-- The session's live shield-contact pass: the one guest dispatch chain that reaches the post-block
-- reaction, and the only thing in the product that calls love.game.player_shield_contact_reaction.
--
--   bank02 $4244 checkNpcsForCollisions -> $42a5 mainCollisionHandling `.npcDamageOnTouch`
--   -> bank03 $4641 enemyCollisionHandling `.player` -> $4661..$4699 the block decision
--   -> $469b..$46d0, the reaction owner's transition.
--
-- It is its own owner rather than part of the attack runtime because the guest's two consumers are
-- different objects. `hit.shielded` in love/game/attack_runtime.lua is the *target's* directional
-- shield refusing the player's attack object: the `.weapon` branch, which ends at `.immune`
-- ($47eb-$47fc) with the pending damage cleared, SFX $15 and return $40, and never pushes. This pass
-- is the player's *body* object touching a damage-on-touch NPC, and the reaction pushes that NPC.
--
-- Everything the reaction is handed -- the push direction, the target, the verdict, both direction
-- bytes, the collision class, both timers, the object speed and the displacement -- is the guest's
-- transition applied to the live roster entry and to the session's player object record. The push's
-- own boundary, source-tile and movement gates stay in love.game.npc_motion through the reaction.

local Contact = {}
Contact.__index = Contact

-- bank00 $02ab `getPlayerDirection` reads the player's object direction from slot 4, and bank03
-- $4641 dispatches on its class byte, which removeNpcObjects $037d and the retained guest fixture
-- both carry as $c9.
Contact.PLAYER_OBJECT_ID = 4
Contact.PLAYER_COLLISION_CLASS = 0xC9
-- bank02 $4244 `$4246: ld C,$07` .. `$429b: cp A,$14; jr C` -- the scan is object slots 7 through 19.
Contact.FIRST_NPC_OBJECT = 7
Contact.LAST_NPC_OBJECT = 20
-- bank02 $4261/$4273: `cp A,$10; jr NC,.next` rejects a pair whose source-pixel distance on either
-- axis reaches sixteen, so the overlap gate is strictly narrower than sixteen source pixels.
Contact.OVERLAP_PIXELS = 16
-- bank02 $42c3 `.npcDamageOnTouch`: the target's class high nibble must be $90 for the dispatch to
-- reach enemyCollisionHandling at all.
Contact.DAMAGE_ON_TOUCH_CLASS = 0x90

local function failure(message)
    return { ok = false, blocked = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

-- The player's object-direction byte is two independent things: the facing nibble the collision owners
-- compare (bank03 $4694 masks it with $0f) and bit $40, the pushed bit this module sets on the record at
-- $46c5-$46ce. bank00 $02ab `getPlayerDirection` reads the whole byte out of slot 4, so a facing change
-- must rewrite only the nibble -- clearing $40 would make the player stop reading as pushed the moment
-- they turned, which is the one way this can silently break.
Contact.PUSHED_BIT = 0x40

-- Rewrite the facing nibble of a body record's direction byte, keeping every other bit. `facing` is the
-- simulation's facing name; the nibble values are CollisionDirection's so the encoding has one owner.
function Contact.face(record, facing)
    if type(record) ~= "table" or not is_byte(record.direction) then
        return failure("facing the player body record needs its direction byte")
    end
    if type(facing) ~= "string" then
        return failure("facing the player body record needs a facing name")
    end
    local nibble = CollisionDirection[facing:upper()]
    if nibble == nil or nibble > 0x0F then
        return failure("facing " .. facing .. " has no collision direction nibble")
    end
    record.direction = record.direction - record.direction % 0x10 + nibble
    return { ok = true, direction = record.direction }
end

-- Build the session's player body record. `position` is the authored world position; the record carries
-- its own copy rather than aliasing the simulation's live table, because the roster entries this pass
-- compares against are authored coordinates in the same space and a shared reference would let one owner's
-- mutation reach another.
function Contact.new_player_object(position)
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.y) ~= "number"
        or type(position.z) ~= "number" then
        return failure("the player body record needs an authored position")
    end
    local record = { object_id = Contact.PLAYER_OBJECT_ID,
        collision_flags = Contact.PLAYER_COLLISION_CLASS, direction = 0,
        position = { x = position.x, y = position.y, z = position.z } }
    return { ok = true, record = record }
end

-- Follow the simulation: rewrite the facing nibble, keeping every other bit of the direction byte, and
-- refresh the authored position. One call per movement so the entry point restates neither the bit algebra
-- nor the position copy.
function Contact.follow(record, position, facing)
    local faced = Contact.face(record, facing)
    if not faced.ok then return faced end
    if type(position) ~= "table" or type(position.x) ~= "number" or type(position.y) ~= "number"
        or type(position.z) ~= "number" then
        return failure("following the player body record needs an authored position")
    end
    record.position.x, record.position.y, record.position.z = position.x, position.y, position.z
    return { ok = true, direction = record.direction }
end

function Contact.new(player, floor_query, source_projector)
    return setmetatable({
        player = player,
        floor_query = floor_query,
        source_projector = source_projector,
        last_pass_result = nil,
    }, Contact)
end

-- The authored map's step query; a room load to another map rebinds it.
function Contact:bind_floor_query(floor_query)
    self.floor_query = floor_query
end

-- The roster entry the reaction is handed: the guest reads the target's object bytes, so its own
-- object-direction byte is what the object table would hold, and the source-pixel pair is the
-- projection those bytes are authored from. Neither is recomputed here.
local function published(target, source)
    local entry = {}
    for key, value in pairs(target) do
        entry[key] = value
    end
    entry.direction = target.object_direction_byte or target.direction
    entry.source = source
    return entry
end

function Contact:_candidate(player_source, target)
    if type(target) ~= "table" or type(target.object_id) ~= "number" then return nil end
    if target.active == false or (target.current_hp or 1) <= 0 then return nil end
    local flags = target.collision_flags or 0
    if flags - flags % 0x10 ~= Contact.DAMAGE_ON_TOUCH_CLASS then return nil end
    local source = self.source_projector(target.position)
    if not source then return nil end
    if math.abs(source.x - player_source.x) >= Contact.OVERLAP_PIXELS
        or math.abs(source.y - player_source.y) >= Contact.OVERLAP_PIXELS then
        return nil
    end
    return { target = target, source = source }
end

-- bank02 $4244 walks the slots in order and stops at the first pair that overlaps, so the lowest
-- object ID in scan order is the one the guest dispatches.
function Contact:_first_overlap(targets, player_source)
    for object_id = Contact.FIRST_NPC_OBJECT, Contact.LAST_NPC_OBJECT - 1 do
        for _, target in ipairs(targets or {}) do
            if target.object_id == object_id then
                local candidate = self:_candidate(player_source, target)
                if candidate then return candidate end
            end
        end
    end
    return nil
end

-- $469b/$46a1 write both target timers, $46a9-$46b2 the collision byte, and a push that moved writes
-- the target's object-direction byte, source pixels and authored position. The roster keeps the
-- guest's `$91` object byte and the facing mask apart exactly as love/game/npc_actor.lua does.
local function publish_target(target, reaction)
    target.behavior_delay = reaction.target.behavior_delay
    target.damage_timer = reaction.target.damage_timer
    target.collision_flags = reaction.target.collision_flags
    if reaction.push.moved then
        target.object_direction_byte = reaction.target.direction
        target.direction = reaction.target.direction % 0x10
        target.source = reaction.target.source
        target.position = reaction.target.position
        target.y = reaction.target.position.y
    end
end

-- $4670, $4681 and $4699 each fall through to $46d4 `playerHit` and return $c9, which ends the scan.
-- None of the reaction's writes happens on any of those three paths; the caller hurts the player with the
-- answered target (love/app/player_contact.lua).
local function refusal_reason(block)
    if not block.directional then return "the player is not facing the contact" end
    if not block.behavior_below_limit then return "the target behaviour byte is not below $20" end
    return "the shield's elements do not match the contact"
end

function Contact:resolve(targets, shield_elements, main_game_state)
    if type(self.player) ~= "table" or not is_byte(self.player.direction)
        or not is_byte(self.player.collision_flags) then
        return failure("shield contact needs the session's player object record")
    end
    if self.player.collision_flags ~= Contact.PLAYER_COLLISION_CLASS then
        return failure("shield contact needs the player body object's $c9 collision class")
    end
    if type(self.floor_query) ~= "function" or type(self.source_projector) ~= "function" then
        return failure("shield contact needs the authored floor query and source projection")
    end
    if not is_byte(shield_elements) or not is_byte(main_game_state) then
        return failure("shield contact needs unsigned shield elements and main game state")
    end
    local player_source = self.source_projector(self.player.position)
    if not player_source then
        return failure("shield contact player has no authored source projection")
    end
    local overlap = self:_first_overlap(targets, player_source)
    if not overlap then
        self.last_pass_result = nil
        return { ok = true, blocked = false, reason = "no damage-on-touch object overlaps the player" }
    end
    local target = overlap.target
    local block = PlayerShieldBlock.contact(self.player.position, self.player.direction, target,
        shield_elements, main_game_state)
    if not block.ok then
        self.last_pass_result = nil
        return failure(block.error)
    end
    self.last_pass_result = { object_id = target.object_id, blocked = block.shielded, decision = block }
    if not block.shielded then
        return {
            ok = true, blocked = false, object_id = target.object_id, target = target, decision = block,
            reason = refusal_reason(block),
        }
    end
    local reaction = PlayerShieldContactReaction.apply({
        player = self.player, target = published(target, overlap.source), floor_query = self.floor_query,
    })
    if not reaction.ok then
        self.last_pass_result = nil
        return failure(reaction.error)
    end
    publish_target(target, reaction)
    -- $46c5-$46ce writes $40 onto the player's own object direction byte.
    self.player.direction = reaction.player.direction
    self.last_pass_result.object_direction_byte = reaction.target.direction
    self.last_pass_result.push = reaction.push
    return {
        ok = true,
        blocked = true,
        object_id = target.object_id,
        decision = block,
        reaction = reaction,
        push = reaction.push,
        object_direction_byte = reaction.target.direction,
        player_direction = reaction.player.direction,
        behavior_delay = reaction.target.behavior_delay,
        damage_timer = reaction.target.damage_timer,
        collision_flags = reaction.target.collision_flags,
    }
end

-- Published so a session reads back what it decided instead of asking the reaction owner directly.
function Contact:last_pass()
    return self.last_pass_result
end

return Contact