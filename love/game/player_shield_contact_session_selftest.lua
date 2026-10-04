local Contact = require("love.game.player_shield_contact_session")
local PlayerShieldContactReaction = require("love.game.player_shield_contact_reaction")

-- Asserts that the *composed* session pass reaches the post-block reaction, not that the reaction
-- owner works in isolation. Every case drives love.game.player_shield_contact_session -- the guest
-- dispatch chain bank02 $4244 -> $42a5 -> bank03 $4641 -> $469b..$46d0 -- and each resulting field
-- is compared against PlayerShieldContactReaction.apply's own output for the very same input, so the
-- session cannot drift from the owner it composes.

local Selftest = {}

-- The Rabite ($11) npcStatsTable row, whose byte 6 carries the $80 contact element bank03 $4697
-- requires: 06 01 02 04 00 80 0a 01 ff 00 00 00 01 02.
local RABITE_STATS = { touch_damage_elements = 0x80 }
local PLAYER_DIRECTION = 0x01

local function source_projection(position)
    return { x = math.floor(position.x * 16 + 0.5) % 256, y = math.floor(position.z * 16 + 0.5) % 256 }
end

local function floor_everywhere()
    return 0
end

local function player_body(direction, position)
    return { object_id = Contact.PLAYER_OBJECT_ID, collision_flags = Contact.PLAYER_COLLISION_CLASS,
        direction = direction, position = { x = position.x, y = position.y or 0, z = position.z } }
end

-- The composed session pass. `floor_query` defaults to an unobstructed world; the malformed-record
-- cases below build `Contact` directly so a missing query stays missing.
local function pass(player, floor_query)
    return Contact.new(player, floor_query or floor_everywhere, source_projection)
end

local function target(overrides)
    local entry = {
        object_id = 7, active = true, current_hp = 12, pending_damage = 0,
        stats = RABITE_STATS, collision_flags = 0x91, default_collision_flags = 0x91,
        behavior_delay = 3, damage_timer = 0, current_behavior = 0, action_phase = 2,
        object_speed = 6, movement_speed = 2, default_movement_speed = 2, saved_speed = 0,
        object_direction_byte = 0x02, direction = 0x02,
        position = { x = 4.5, y = 0, z = 4.0 },
    }
    for key, value in pairs(overrides or {}) do
        if key == "position" then
            entry.position = { x = value.x, y = value.y or 0, z = value.z }
        else
            entry[key] = value
        end
    end
    return entry
end

-- Every field the guest's transition produces, read from one resolved contact.
local function observed(resolved)
    return {
        push_direction = resolved.push.direction,
        push_object = resolved.push.object_id,
        verdict = resolved.push.moved,
        movement = resolved.push.movement,
        target_direction = resolved.object_direction_byte,
        player_direction = resolved.player_direction,
        collision_flags = resolved.collision_flags,
        behavior_delay = resolved.behavior_delay,
        damage_timer = resolved.damage_timer,
        object_speed = resolved.reaction.target.object_speed,
        source = resolved.reaction.target.source,
        position = resolved.reaction.target.position,
    }
end

-- The same transition taken by the owner alone, from the same input the session composed.
local function expected(entry, player_direction, floor_query)
    local published = {}
    for key, value in pairs(entry) do published[key] = value end
    published.direction = entry.object_direction_byte or entry.direction
    published.source = source_projection(entry.position)
    local reaction = PlayerShieldContactReaction.apply({
        player = { direction = player_direction }, target = published,
        floor_query = floor_query or floor_everywhere,
    })
    assert(reaction.ok, reaction.error)
    return {
        push_direction = reaction.push.direction,
        push_object = reaction.push.object_id,
        verdict = reaction.push.moved,
        movement = reaction.push.movement,
        target_direction = reaction.target.direction,
        player_direction = reaction.player.direction,
        collision_flags = reaction.target.collision_flags,
        behavior_delay = reaction.target.behavior_delay,
        damage_timer = reaction.target.damage_timer,
        object_speed = reaction.target.object_speed,
        source = reaction.target.source,
        position = reaction.target.position,
    }
end

local function assert_matches(expected_fields, actual_fields, where)
    for _, field in ipairs({ "push_direction", "push_object", "verdict", "movement",
        "target_direction", "player_direction", "collision_flags", "behavior_delay", "damage_timer",
        "object_speed" }) do
        assert(expected_fields[field] == actual_fields[field],
            string.format("%s: composed %s=%s but the reaction owner produced %s", where, field,
                tostring(actual_fields[field]), tostring(expected_fields[field])))
    end
    assert(expected_fields.source.x == actual_fields.source.x
        and expected_fields.source.y == actual_fields.source.y
        and expected_fields.position.x == actual_fields.position.x
        and expected_fields.position.z == actual_fields.position.z,
        where .. ": composed displacement differs from the reaction owner's")
end

-- An unshielded contact must not reach the reaction, in any of the ways bank03 refuses before
-- $469b, and must leave every target byte exactly as it found it.
local function assert_no_reaction(where, shield_elements, main_game_state, overrides, player_direction)
    overrides = overrides or {}
    player_direction = player_direction or PLAYER_DIRECTION
    local entry = target(overrides)
    local player = player_body(player_direction, { x = 4.0, z = 4.0 })
    local contact = pass(player)
    local resolved = contact:resolve({ entry }, shield_elements, main_game_state or 0)
    assert(resolved.ok and not resolved.blocked, where .. ": the session blocked an unshielded contact")
    assert(entry.behavior_delay == (overrides.behavior_delay or 3) and entry.damage_timer == 0
        and entry.collision_flags == 0x91 and entry.direction == 0x02
        and entry.object_direction_byte == 0x02 and entry.position.x == 4.5,
        where .. ": the reaction's target bytes were written for an unshielded contact")
    assert(player.direction == player_direction,
        where .. ": the player's object direction byte was written for an unshielded contact")
    assert(contact:last_pass() and not contact:last_pass().blocked,
        where .. ": the published decision claimed a block")
    assert(resolved.reason, where .. ": the composed pass reported no reason for the refusal")
    return resolved
end

function Selftest.run()
    assert(Contact.PLAYER_OBJECT_ID == 4 and Contact.PLAYER_COLLISION_CLASS == 0xC9
        and Contact.OVERLAP_PIXELS == 16 and Contact.FIRST_NPC_OBJECT == 7
        and Contact.LAST_NPC_OBJECT == 20 and Contact.DAMAGE_ON_TOUCH_CLASS == 0x90)

    -- A shielded contact reaches the reaction, and every field the session publishes is the owner's.
    local entry = target()
    local player = player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 })
    -- Taken before the composed pass runs, because that pass writes the reaction onto the entry.
    local owner_alone = expected(entry, PLAYER_DIRECTION)
    local resolved = pass(player):resolve({ entry }, 0x80, 0)
    assert(resolved.ok and resolved.blocked and resolved.object_id == 7,
        "a shielded contact did not reach the reaction")
    assert_matches(owner_alone, observed(resolved), "shielded contact")
    assert(resolved.push.direction == 0x81 and resolved.push.moved
        and resolved.object_direction_byte == 0x91 and resolved.player_direction == 0x41,
        "the composed shielded contact did not report the guest's push and direction bytes")
    -- ... and the roster entry now holds them, so the rest of the session sees the transition.
    assert(entry.behavior_delay == 1 and entry.damage_timer == 1 and entry.collision_flags == 0xB1
        and entry.object_direction_byte == 0x91 and entry.direction == 0x01
        and entry.source.x == 78 and entry.source.y == 64 and entry.position.x == 4.5 + 6 / 16,
        "the composed shielded contact did not publish the transition onto the roster entry")

    -- A boundary-blocked push still runs the reaction: both timers, the collision class, no
    -- displacement, no direction writes and no $40 bit. The target's source pixels sit on the
    -- class-$b0 playfield edge with the player the contact distance west of it, so the contact still
    -- dispatches and the push is the guest's blocked outcome.
    local blocked = target()
    blocked.position = { x = 9.5, y = 0, z = 4.0 }
    local blocked_contact = pass(player_body(PLAYER_DIRECTION, { x = 9.0, z = 4.0 }))
    local blocked_alone = expected(blocked, PLAYER_DIRECTION)
    local blocked_resolved = blocked_contact:resolve({ blocked }, 0x80, 0)
    assert(blocked_resolved.ok and blocked_resolved.blocked and not blocked_resolved.push.moved
        and blocked_resolved.push.movement == "playfield_boundary",
        "a boundary-blocked contact did not run the reaction's blocked branch")
    assert_matches(blocked_alone, observed(blocked_resolved), "boundary-blocked contact")
    assert(blocked.behavior_delay == 1 and blocked.damage_timer == 1
        and blocked.collision_flags == 0xB1 and blocked.object_direction_byte == 0x02
        and blocked.direction == 0x02 and blocked.position.x == 9.5
        and blocked_contact.player.direction == PLAYER_DIRECTION,
        "the blocked push wrote a direction byte or a displacement")

    -- Every way bank03 refuses before $469b leaves the world untouched.
    assert_no_reaction("the player is not facing the contact", 0x80, 0, {}, 0x02)
    assert_no_reaction("the shield's elements do not match", 0x01, 0)
    assert_no_reaction("main game state is past the contact window", 0x80, 2)
    assert_no_reaction("the target behaviour byte is at $20", 0x80, 0, { current_behavior = 0x20 })
    -- $4697 `and A,$80`: an overlap that carries no $80 bit is not a block, even though the shield
    -- and the target's stat row agree on an element.
    assert_no_reaction("the element overlap carries no $80 contact element", 0x01, 0,
        { stats = { touch_damage_elements = 0x01 } })

    -- bank02 $4261/$4273 stop the scan at a source-pixel distance of sixteen on either axis, and
    -- bank02 $4244 reports only the first object ID in slot order.
    local far = target()
    far.position = { x = 5.0, y = 0, z = 4.0 }
    local far_resolved = pass(player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 }))
        :resolve({ far }, 0x80, 0)
    assert(far_resolved.ok and not far_resolved.blocked and far_resolved.reason
        and far.behavior_delay == 3, "a contact beyond the sixteen source-pixel gate still reacted")
    local near_entry, far_entry = target(), target({ object_id = 9 })
    far_entry.position = { x = 4.25, y = 0, z = 4.0 }
    local ordered_resolved = pass(player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 }))
        :resolve({ far_entry, near_entry }, 0x80, 0)
    assert(ordered_resolved.ok and ordered_resolved.blocked and ordered_resolved.object_id == 7,
        "the contact scan did not report the lowest object ID first")
    assert(far_entry.behavior_delay == 3, "the scan reported an object past the first overlap")
    for _, skipped in ipairs({ { active = false }, { current_hp = 0 }, { collision_flags = 0x20 },
        { object_id = 6 } }) do
        local skipped_resolved = pass(player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 }))
            :resolve({ target(skipped) }, 0x80, 0)
        assert(skipped_resolved.ok and not skipped_resolved.blocked and skipped_resolved.reason,
            "the contact scan reacted to an object the guest would not dispatch")
    end

    -- Without the session's player object record and floor query the pass refuses rather than
    -- reaching the reaction with values it would have to invent.
    for _, malformed in ipairs({
        { player = nil, floor_query = floor_everywhere },
        { player = player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 }), floor_query = nil },
        { player = player_body(0x100, { x = 4.0, z = 4.0 }), floor_query = floor_everywhere },
        { player = { collision_flags = Contact.PLAYER_COLLISION_CLASS }, floor_query = floor_everywhere },
        { player = player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 }), floor_query = "floor" },
    }) do
        local refused = Contact.new(malformed.player, malformed.floor_query, source_projection)
            :resolve({ target() }, 0x80, 0)
        assert(not refused.ok and not refused.blocked and type(refused.error) == "string",
            "the contact pass reached the reaction without the session's player record")
    end
    local wrong_class = player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 })
    wrong_class.collision_flags = 0x40
    local refused_class = pass(wrong_class):resolve({ target() }, 0x80, 0)
    assert(not refused_class.ok and refused_class.error:find("$c9", 1, true),
        "the contact pass accepted an object that is not the player's $c9 body")

    -- The authored obstruction reaches the session only through the reaction's own floor gate.
    local obstructed = target()
    local obstructed_contact = pass(player_body(PLAYER_DIRECTION, { x = 4.0, z = 4.0 }),
        function() return nil end)
    local obstructed_resolved = obstructed_contact:resolve({ obstructed }, 0x80, 0)
    assert(obstructed_resolved.ok and obstructed_resolved.blocked
        and obstructed_resolved.push.movement == "authored_obstruction"
        and obstructed.position.x == 4.5,
        "an obstructed push wrote a displacement")
    assert(obstructed_contact.player.direction == PLAYER_DIRECTION
        and obstructed.object_direction_byte == 0x02 and obstructed.behavior_delay == 1,
        "an obstructed push wrote a direction byte")

    -- A second contact on an already-pushed player body: bank03 $46cb ORs $40 onto the byte it
    -- already holds, so the session must take the push direction from the player's own byte.
    local repushed = target()
    local repushed_player = player_body(0x41, { x = 4.0, z = 4.0 })
    local repushed_alone = expected(repushed, 0x41)
    local repushed_resolved = pass(repushed_player):resolve({ repushed }, 0x80, 0)
    assert(repushed_resolved.ok and repushed_resolved.blocked, "a second contact did not react")
    assert_matches(repushed_alone, observed(repushed_resolved), "already-pushed contact")
    assert(repushed_resolved.push.direction == 0xC1 and repushed_resolved.player_direction == 0x41
        and repushed_resolved.collision_flags == 0xB1 and repushed_resolved.behavior_delay == 1
        and repushed_resolved.damage_timer == 1,
        "the composed pass re-derived the push direction from the facing instead of the player's byte")
    return true
end

return Selftest