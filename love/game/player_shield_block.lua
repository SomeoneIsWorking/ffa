local CollisionDirection = require("love.game.collision_direction")

-- The two decisions FFA takes before it spends a reaction on a blocked contact, both over the
-- player's equipped shield. They are separate guest transitions with different gates, so they are
-- separate entry points here:
--
--   * `projectile` is bank09 `projectileCollisionHandling` `.player` ($4399-$4409): a directional
--     hit whose elements the equipped shield blocks destroys the projectile. It has no behaviour
--     byte gate and no contact-element test.
--   * `contact` is bank03 `enemyCollisionHandling` `.player` ($465d-$4699): the player's *body*
--     object touching a damage-on-touch NPC. It additionally requires the target's behaviour byte
--     to be below $20 and the element overlap to carry bit $80, and what follows it is
--     love.game.player_shield_contact_reaction's post-block transition, never damage.
local ShieldBlock = {}
ShieldBlock.CONTACT_ELEMENT = 0x80
-- bank03 $467e: `cp A,$20` on wNpcRuntimeData+4, the NPC's behaviour byte.
ShieldBlock.CONTACT_BEHAVIOR_LIMIT = 0x20

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function is_position(value)
    return type(value) == "table" and type(value.x) == "number" and type(value.y) == "number"
        and type(value.z) == "number"
end

function ShieldBlock.mask_overlap(first, second)
    if not is_byte(first) or not is_byte(second) then
        return 0
    end
    local overlap = 0
    local bit = 1
    while bit <= 0x80 do
        if math.floor(first / bit) % 2 == 1 and math.floor(second / bit) % 2 == 1 then
            overlap = overlap + bit
        end
        bit = bit * 2
    end
    return overlap
end

-- bank00 $039a `checkObjectsCollisionDirection` returns the direction its second argument travels to
-- reach the first. Both bank09 $43d3-$43d7 and bank03 $4661-$4664 take that direction and reverse it
-- before comparing it with the object's own direction byte, so the player-facing direction below is
-- the reversal of target-to-player in both entry points.
local function player_approach(player_position, target_position, target_direction)
    local target_to_player = CollisionDirection.between(target_position, player_position,
        target_direction % 16)
    return CollisionDirection.reverse(target_to_player), target_to_player
end

local function common(player_position, player_facing, attacker_position, attacker_direction,
    shield_elements, attack_elements, main_game_state)
    if not is_position(player_position) or not is_position(attacker_position) then
        return failure("shield positions must be finite position tables")
    end
    if type(player_facing) ~= "number" or player_facing ~= math.floor(player_facing)
        or player_facing < 0 or player_facing > 3 then
        return failure("player facing must be an FFA cardinal index")
    end
    if attacker_direction ~= 1 and attacker_direction ~= 2
        and attacker_direction ~= 4 and attacker_direction ~= 8 then
        return failure("attacker direction must be an FFA cardinal mask")
    end
    for _, value in ipairs({ shield_elements, attack_elements, main_game_state }) do
        if not is_byte(value) then
            return failure("shield elements, attack elements, and main game state must be unsigned bytes")
        end
    end
    local player_to_attacker = player_approach(player_position, attacker_position, attacker_direction)
    local player_direction = 2 ^ player_facing
    local directional = main_game_state < 2
        and ShieldBlock.mask_overlap(player_direction, player_to_attacker) ~= 0
    return {
        ok = true,
        directional = directional,
        collision_direction = player_to_attacker,
        player_direction = player_direction,
        element_overlap = ShieldBlock.mask_overlap(shield_elements, attack_elements),
    }
end

function ShieldBlock.projectile(player_position, player_facing, attacker_position, attacker_direction,
    shield_elements, projectile_elements, main_game_state)
    local result = common(player_position, player_facing, attacker_position, attacker_direction,
        shield_elements, projectile_elements, main_game_state)
    if not result.ok then
        return result
    end
    result.shielded = result.directional and shield_elements ~= 0 and result.element_overlap ~= 0
    result.kind = "projectile"
    return result
end

-- The mask bank03 $4694 ANDs with the equipped shield's block elements is npcStatsTable byte 6
-- ($4690: `ld BC,$05 / add HL,BC / ld B,[HL]` over the `$10` stats pointer), which love.assets.npc
-- publishes as `touch_damage_elements`: the elements this NPC's own attacks carry, and so the ones
-- the player's shield is asked to match.
function ShieldBlock.contact_block_elements(stats)
    if type(stats) ~= "table" or not is_byte(stats.touch_damage_elements) then
        return nil
    end
    return stats.touch_damage_elements
end

-- The pre-decision the contact reaction waits on. `target` is the contacted NPC roster entry: the
-- guest reads its position and direction byte from the object table and its behaviour byte and
-- stat-row element mask from wNpcRuntimeData. `player_object_direction` is the player's own object
-- direction byte (wObjectRuntimeData slot 4), which the guest masks to $0f before comparing.
function ShieldBlock.contact(player_position, player_object_direction, target, shield_elements,
    main_game_state)
    if not is_position(player_position) then
        return failure("shield contact needs the player position")
    end
    if not is_byte(player_object_direction) then
        return failure("shield contact needs the player object direction byte")
    end
    if type(target) ~= "table" or not is_position(target.position) then
        return failure("shield contact needs the contacted target's position")
    end
    if not is_byte(target.direction) then
        return failure("shield contact needs the contacted target's object direction byte")
    end
    if not is_byte(target.current_behavior) then
        return failure("shield contact needs the contacted target's behaviour byte")
    end
    for _, value in ipairs({ shield_elements, main_game_state }) do
        if not is_byte(value) then
            return failure("shield contact shield elements and main game state must be unsigned bytes")
        end
    end
    local block_elements = ShieldBlock.contact_block_elements(target.stats)
    if block_elements == nil then
        return failure("shield contact needs the contacted target's decoded npcStats element mask")
    end
    local player_to_target = player_approach(player_position, target.position, target.direction)
    local element_overlap = ShieldBlock.mask_overlap(shield_elements, block_elements)
    local directional = main_game_state < 2
        and ShieldBlock.mask_overlap(player_object_direction % 16, player_to_target) ~= 0
    local behavior_below_limit = target.current_behavior < ShieldBlock.CONTACT_BEHAVIOR_LIMIT
    local contact_element = ShieldBlock.mask_overlap(element_overlap, ShieldBlock.CONTACT_ELEMENT) ~= 0
    return {
        ok = true,
        kind = "contact",
        shielded = directional and behavior_below_limit and contact_element,
        directional = directional,
        behavior_below_limit = behavior_below_limit,
        contact_element = contact_element,
        collision_direction = player_to_target,
        player_object_direction = player_object_direction,
        target_object_direction = target.direction,
        target_behavior = target.current_behavior,
        target_block_elements = block_elements,
        shield_elements = shield_elements,
        element_overlap = element_overlap,
        main_game_state = main_game_state,
    }
end

return ShieldBlock