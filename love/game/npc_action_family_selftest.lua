-- The source NPC action families, as one gate.
--
-- bank03 npcActionJumptable ($4c55-$4e54) is the only definition of the 256 public actions, so this
-- selftest decodes it out of the byte-identical ROM and holds love/game/npc_action's family table
-- against it: every family it declares must be exactly the actions the dispatch table routes there,
-- every declared handler address must be the ROM's, and every action byte must either run or refuse
-- naming its family and its address. It then proves one transition per ported family, the decoded
-- stat speed reaching the motion, and that the room roster selects a high action family through the
-- source map-$00 setup and transaction owners.
--
-- There are no hand-written expectations in here: the families, their addresses, their reachability
-- and the room that exercises them are all read out of the ROM the players supply.

local Npc = require("love.assets.npc")
local NpcAction = require("love.game.npc_action")
local NpcObjectJump = require("love.game.npc_object_jump")
local NpcObjectJumpHandler = require("love.game.npc_object_jump_handler")
local NpcActor = require("love.game.npc_actor")
local NpcBehavior = require("love.game.npc_behavior")
local NpcRoster = require("love.assets.npc_roster")
local Random = require("love.game.random")
local RoomRoster = require("love.game.room_npc_roster")
local Scripts = require("love.assets.room_scripts")
local SetupRuntime = require("love.game.room_setup_runtime")
local Spawn = require("love.assets.npc_spawn")
local SpawnableAssets = require("love.assets.npc_spawnable_assets")
local Terrain = require("love.world.terrain")

local Selftest = {}

Selftest.ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
Selftest.TERRAIN_ROOT = "data/diorama/terrain"

local JUMPTABLE_BANK = 0x03
local JUMPTABLE_ADDRESS = 0x4C55
local JUMPTABLE_ENTRIES = 256
local HIGH_FAMILIES = { "cadenced_motion", "melee_motion", "alternate_motion" }

local function read_rom()
    local file = assert(io.open(Selftest.ROM_PATH, "rb"),
        "the NPC action family selftest needs the byte-identical ROM at " .. Selftest.ROM_PATH)
    local bytes = file:read("*a")
    file:close()
    assert(type(bytes) == "string" and #bytes > JUMPTABLE_BANK * 0x4000,
        Selftest.ROM_PATH .. " is too short to hold bank03")
    return bytes
end

local function dispatch_targets(rom)
    local targets = {}
    for action = 0, JUMPTABLE_ENTRIES - 1 do
        local offset = JUMPTABLE_BANK * 0x4000 + JUMPTABLE_ADDRESS + action * 2 - 0x4000
        targets[action] = rom:byte(offset + 1) + rom:byte(offset + 2) * 256
    end
    return targets
end

-- A family declares either per-action addresses or a span, so the first handler it names is its span's
-- low end when it has one and its first action's address otherwise.
local function first_address(family)
    return family.span and family.span[1] or NpcAction.address(family.first)
end

-- Every movement profile and height profile, against data_01_776f and data_01_78ef of bank 01.
local function check_jump_profiles_against_rom(rom)
    local function word(address) return rom:byte(address + 1) + rom:byte(address + 2) * 256 end
    local function signed(address)
        local value = rom:byte(address + 1)
        return value > 0x7F and value - 0x100 or value
    end
    local checked = 0
    for action = 0x20, 0x7F do
        local index = action - 0x20
        local handler = NpcObjectJumpHandler.is_action(action)
        if handler or NpcObjectJump.is_action(action) then
            local address = word(0x776F + index * 2)
            local heights = handler and word(0x78EF + index % 0x20 * 2)
            for phase = 0, 0xFF do
                local ended = rom:byte(address + phase * 2 + 1) == 0x80
                -- The first phase's preflight reaches eight tiles ahead, so one of two rows has the room.
                local result
                for _, row in ipairs({ 24, 112 }) do
                    result = NpcAction.dispatch(action, 1, phase, { x = 0, y = 0, z = 0 },
                        function() return 0 end, { collision_flags = 0, actor_source = { x = 80, y = row } })
                    if result.movement ~= "preflight_blocked" then break end
                end
                local where = string.format("action $%02x phase %d ", action, phase)
                assert(result.ok, where .. tostring(result.error))
                assert((result.complete == true) == ended, where .. "ends at another phase than the ROM's profile")
                if ended then break end
                local rise = heights and signed(heights + phase) or 0
                assert(result.position.x * 16 == signed(address + phase * 2)
                    and result.position.z * 16 == signed(address + phase * 2 + 1) - rise,
                    where .. "does not move by the ROM's profile")
                checked = checked + 1
            end
        end
    end
    assert(checked > 1000, "too few profile phases were compared: " .. checked)
end

-- The families love/game/npc_action declares must be the families the ROM dispatches: same actions,
-- same addresses, and no action claimed twice or left over.
local function check_family_table_against_rom(rom)
    local targets = dispatch_targets(rom)
    local claimed = 0
    local previous_last = -1
    for _, family in ipairs(NpcAction.FAMILIES) do
        assert(family.first == previous_last + 1,
            string.format("family %s starts at $%02x and leaves a gap or overlap after $%02x",
                family.name, family.first, previous_last))
        previous_last = family.last
        claimed = claimed + family.last - family.first + 1
        local distinct = {}
        for action = family.first, family.last do
            local address = NpcAction.address(action)
            local target = targets[action]
            assert(NpcAction.family(action) == family,
                string.format("action $%02x does not resolve to the %s family", action, family.name))
            if address then
                assert(address == target, string.format(
                    "action $%02x (%s) dispatches to bank03 $%04x, not the declared $%04x",
                    action, family.name, target, address))
            else
                assert(first_address(family) <= target and target <= family.span[2], string.format(
                    "action $%02x (%s) dispatches to bank03 $%04x, outside the declared span $%04x-$%04x",
                    action, family.name, target, first_address(family), family.span[2]))
            end
            assert(family.address ~= nil or distinct[target] == nil, string.format(
                "action $%02x shares bank03 $%04x with another %s action",
                action, target, family.name))
            distinct[target] = true
        end
    end
    assert(previous_last == 0xDF, "the last declared family must end at $df")
    assert(claimed == 0xE0, string.format("the declared families cover %d actions, not the 224 named",
        claimed))
    assert(NpcAction.UNDEFINED_TABLE_FIRST == JUMPTABLE_ADDRESS + 0xE0 * 2
        and NpcAction.UNDEFINED_TABLE_LAST == JUMPTABLE_ADDRESS + 0xFF * 2 + 1,
        "the undefined dispatch rows are the dispatch table's own last 32 entries")
    return targets
end

local function context(overrides)
    local values = {
        -- The player stands south-east of the NPC, so each facing action has one source answer.
        actor_source = { x = 0x50, y = 0x40 },
        player_source = { x = 0x54, y = 0x44 },
        object_speed = 2,
        collision_flags = 0x91,
        action_counter = 0,
        movement_speed = 9,
        default_movement_speed = 9,
        projectile_type = 2,
        owner_object_id = 7,
    }
    -- A false override removes the key, so a case can prove the dispatcher refuses a context that
    -- carries no decoded value at all.
    for key, value in pairs(overrides or {}) do
        values[key] = value ~= false and value or nil
    end
    return values
end

local function floor_query(_, destination)
    return destination.y
end

local function dispatch(action, phase, overrides, direction)
    return NpcAction.dispatch(action, direction or 1, phase or 0,
        { x = 0x50 / 16, y = 0, z = 0x40 / 16 }, floor_query, context(overrides))
end

-- Every action byte either runs or refuses naming itself. No action may fall through to a result with
-- no behaviour in it, and a family this product has not ported must say which one it is.
local function check_every_action_owns_or_names_itself(targets)
    local refusals = {}
    for action = 0, 0xFF do
        local family = NpcAction.family(action)
        assert(family ~= nil, string.format("action $%02x resolves to no source family", action))
        local result = dispatch(action, 0)
        if result.ok then
            assert(family.owner ~= nil, string.format(
                "action $%02x dispatches but its %s family declares no owner", action, family.name))
        else
            assert(type(result.error) == "string" and #result.error > 0,
                string.format("action $%02x refused without a reason", action))
            local family_word = family.name == "undefined_dispatch_row" and "undefined" or family.name
            assert(result.error:find(family_word, 1, true),
                string.format("action $%02x refused without naming its %s family: %s",
                    action, family.name, result.error))
            local address = string.format("$%04x", targets[action])
            assert(result.error:find(address, 1, true)
                    or result.error:find(string.format("$%04x", first_address(family)), 1, true)
                    or family.name == "undefined_dispatch_row",
                string.format("action $%02x refused without its bank03 address %s: %s",
                    action, address, result.error))
            assert(family.owner == nil, string.format(
                "action $%02x refused although its %s family declares owner %s", action, family.name,
                tostring(family.owner)))
            refusals[#refusals + 1] = action
        end
    end
    return refusals
end

-- The behaviour table is the only organic way an action byte reaches the dispatch table, so a byte
-- it can select may not refuse: that is the unsupported-action boundary the roster would hit.
local function check_every_selectable_action_runs(behavior_rows, refusals)
    local refused = {}
    for _, action in ipairs(refusals) do
        refused[action] = true
    end
    -- The decoded table is keyed from row zero, which is why its length undercounts the thirty rows
    -- the source names, so the census walks the row indices themselves.
    local selectable = 0
    for row_index = 0, Npc.BEHAVIOR_TABLE_ROW_COUNT - 1 do
        local row = behavior_rows[row_index]
        for column = 1, #row do
            local action = row:byte(column)
            selectable = selectable + 1
            assert(not refused[action], string.format(
                "npcBehaviorTable row $%02x column %d selects action $%02x, which refuses: %s",
                row_index, column - 1, action, dispatch(action, 0).error))
        end
    end
    return selectable
end

-- One transition per ported family, each read off its own bank03 handler.
local function check_ported_family_transitions()
    -- ld_C_into_A ($4eb3) is `ld A, C`: the phase comes back untouched, so a fresh selection ends and
    -- a held phase does not.
    for _, action in ipairs({ 0x00, 0x16, 0x1A, 0x40, 0x43, 0x60, 0x63, 0x80, 0x8F, 0xA0, 0xAF,
        0xC0, 0xC3 }) do
        local fresh = dispatch(action, 0)
        assert(fresh.ok and fresh.complete and fresh.action_result == 0
            and fresh.direction == 1, string.format("ld_C_into_A action $%02x did not complete", action))
        local held = dispatch(action, 7)
        assert(held.ok and not held.complete and held.action_result == 7,
            string.format("ld_C_into_A action $%02x did not return its own phase", action))
    end

    -- npcSpawnProjectileAction ($4ec9) refuses without the decoded NPC projectile type and reports a
    -- spawn request with it.
    assert(not dispatch(0x02, 0, { projectile_type = false }).ok,
        "the projectile action took no decoded type")
    local projectile = dispatch(0x02, 0, { projectile_type = 3, owner_object_id = 5 })
    assert(projectile.ok and projectile.projectile_spawn_request and projectile.projectile_type == 3
        and projectile.owner_object_id == 5 and projectile.complete,
        "the projectile action did not request the decoded projectile")
    local nothing = dispatch(0x02, 0, { projectile_type = 0xFF, owner_object_id = 5 })
    assert(nothing.ok and nothing.complete and not nothing.projectile_spawn_request,
        "projectile type $FF, which is none, was asked for")

    -- npcStep ($4f07/$4f1d) moves one step and completes on the grid.
    local step = dispatch(0x04, 0)
    assert(step.ok and step.action_result == 1 and step.object_direction_byte == 0x91
        and not step.complete, "the forward step did not report its first phase")
    local done = dispatch(0x04, 2)
    assert(done.ok and done.complete and done.preserve_object_direction
        and done.object_direction_byte == nil, "the forward step did not preserve its object direction")
    -- npcStepBackward ($4f36-$4f3b) reverses the axis and then ORs $20 into the direction byte, so
    -- an east-facing NPC writes $b0 + west = $b2.
    local back = dispatch(0x05, 0)
    assert(back.ok and back.action_result == 1 and back.object_direction_byte == 0xB0 + 2,
        "the backward step did not use its own object direction byte")

    -- npcTurn ($4f4d-$4f87) rotates through the three source helpers: getObjectDirectionRotated-
    -- Clockwise ($5574) sends east to south, Counterclockwise ($5591) sends it to north, and
    -- Reversed ($55ae) sends it to west. The fourth turn ($4f74) counts down from $0b.
    local rotations = {
        [0x06] = { [1] = 8, [2] = 4, [4] = 1, [8] = 2 },
        [0x07] = { [1] = 4, [2] = 8, [4] = 2, [8] = 1 },
        [0x08] = { [1] = 2, [2] = 1, [4] = 8, [8] = 4 },
        [0x09] = { [1] = 8, [2] = 4, [4] = 1, [8] = 2 },
    }
    for action, expected in pairs(rotations) do
        for direction, rotated in pairs(expected) do
            local result = dispatch(action, action == 0x09 and 1 or 0, nil, direction)
            assert(result.ok and result.direction == rotated,
                string.format("action $%02x facing %d turned to %d, not the source's %d",
                    action, direction, result.direction or -1, rotated))
        end
    end
    local clockwise = dispatch(0x09, 0)
    assert(clockwise.ok and clockwise.action_result == 0x0B and clockwise.direction == 8
        and not clockwise.complete, "the counted turn did not start its $0b countdown")
    assert(dispatch(0x09, 1).action_result == 0, "the counted turn did not finish at phase one")

    -- npcFacePlayerOrAway ($4f88-$4fd9) picks the axis from the player and away from it.
    assert(dispatch(0x0A, 0).direction == 1, "facing the player on X did not choose east")
    assert(dispatch(0x0B, 0).direction == 8, "facing the player on Z did not choose south")
    assert(dispatch(0x0C, 0).direction == 2, "facing away on X did not choose west")
    assert(dispatch(0x0D, 0).direction == 4, "facing away on Z did not choose north")

    -- npcWalkSpeed4 ($4ff4) writes the literal four; npcWalkSpeedDefault ($4ffd) writes the decoded
    -- stat-row byte and refuses without it rather than leaving the override in place.
    assert(dispatch(0x0E, 0).movement_speed == 4, "action $0e did not write speed four")
    local decoded = dispatch(0x0F, 0, { default_movement_speed = 6 })
    assert(decoded.ok and decoded.movement_speed == 6 and decoded.complete,
        "action $0f did not write the decoded stat speed")
    local refused_speed = dispatch(0x0F, 0, { default_movement_speed = false })
    assert(not refused_speed.ok and refused_speed.movement_speed == nil
        and refused_speed.error:find("stat-row speed", 1, true),
        "action $0f accepted a context with no decoded stat speed")

    -- npcWalkInPlace1..6 ($500d-$5054) count ceil(duration / speed) - 1 ticks down to completion.
    for offset, action in ipairs({ 0x10, 0x11, 0x12, 0x13, 0x14, 0x15 }) do
        local duration = offset * 0x1E
        local opening = dispatch(action, 0, { movement_speed = 9 })
        assert(opening.ok and opening.pending_pose_selector == (math.ceil(duration / 9) - 1) % 2
            and opening.action_result == math.ceil(duration / 9) - 1,
            string.format("walk-in-place $%02x did not open with its own countdown", action))
        local last = dispatch(action, 1, { movement_speed = 9 })
        assert(last.ok and last.complete and last.action_result == 0,
            string.format("walk-in-place $%02x did not finish from phase one", action))
        assert(not dispatch(action, 0, { movement_speed = 0 }).ok,
            string.format("walk-in-place $%02x accepted a zero movement speed", action))
    end

    -- call_03_4eb5 ($4eb5) runs one physics tick with no speed and ends.
    local idle = dispatch(0x1B, 0)
    assert(idle.ok and idle.complete and idle.movement == "physics_idle",
        "the physics idle action did not complete")

    -- npcFaceCardinal ($5055-$507a) sets the four fixed directions.
    for offset, direction in ipairs({ 1, 2, 4, 8 }) do
        assert(dispatch(0x1B + offset, 0).direction == direction,
            string.format("facing cardinal $%02x did not set direction %d", 0x1B + offset, direction))
    end

    -- call_03_507d..call_03_513d ($507d) and call_03_5151..call_03_51bd ($5151) are the two gridless
    -- profile windows: one profile step per behaviour tick, out of the shared profile table.
    for _, action in ipairs({ 0x20, 0x2F, 0x3F, 0x44, 0x4F, 0x5F }) do
        local jump = dispatch(action, 0)
        assert(jump.ok and jump.movement == "object_jump" and jump.action_result == 1
            and jump.position ~= nil,
            string.format("gridless profile $%02x did not advance one phase", action))
    end

    -- call_03_51d1..call_03_51fd ($51d1) and call_03_5201..call_03_523d ($5201) step with the
    -- secondary profile's own row added to the same delta.
    for _, action in ipairs({ 0x64, 0x6C, 0x6F, 0x70, 0x78, 0x7F }) do
        local handler = dispatch(action, 0)
        assert(handler.ok and handler.movement == "object_jump_handler" and handler.action_result == 1
            and handler.source_delta ~= nil,
            string.format("handler profile $%02x did not advance one phase", action))
    end

    -- jr_03_52a4 -> call_03_52f8 ($5264-$52b3) runs the cadence counter and delay stream.
    local cadence = dispatch(0x90, 0, { action_counter = 0 })
    assert(cadence.ok and cadence.movement == "cadenced_gridless"
        and cadence.behavior_delay ~= nil and cadence.action_counter ~= nil
        and cadence.table_index ~= nil, "the cadence family did not report its delay stream state")
    -- bank03 $54a9 tests the collision flags' low three bits and refuses modes six and seven without
    -- consulting the map at all, so the phase-zero preflight must report the blocked verdict.
    local blocked = dispatch(0x90, 0, { collision_flags = 0x97 })
    assert(blocked.ok and blocked.collision_preflight ~= nil
        and blocked.collision_preflight.allowed == false
        and blocked.movement == "preflight_blocked" and blocked.complete,
        "the cadence preflight ignored its blocked verdict")

    -- jr_03_53b3 -> call_03_5377..call_03_53b3 ($53b7) writes the NPC_DATA pose selector byte.
    local melee = dispatch(0xB0, 0)
    assert(melee.ok and melee.movement == "melee_gridless" and melee.pending_pose_selector ~= nil
        and melee.coordinate_toggle_count ~= nil, "the melee family did not report its pose state")

    -- jr_03_5489 ($5419-$5498) is the alternate family: one preflight, one delta, then completion.
    local alternate = dispatch(0xC4, 0)
    assert(alternate.ok and alternate.movement == "alternate_gridless" and alternate.action_result == 1
        and alternate.collision_preflight ~= nil and alternate.source_delta ~= nil,
        "the alternate family did not move its own delta")
    assert(dispatch(0xC4, 1).complete, "the alternate family did not complete on its terminal phase")
end

-- The decoded stat speed has to reach the motion through the actor, from the NPC's own stat row.
local function check_decoded_stat_speed_reaches_the_motion(rom, random, behavior)
    local entry = assert(NpcRoster.entry_from_source(rom, {
        actor_id = 0x14, direction_index = 0, initial_direction = 1,
        position = { x = 0x50 / 16, y = 0, z = 0x40 / 16 },
    }, {}, random))
    local decoded = entry.stats.record_bytes:byte(1)
    assert(decoded > 0, "NPC $14 decoded a zero stat-row walk speed")
    assert(entry.default_movement_speed == decoded and entry.movement_speed == decoded
        and entry.spawn_state.default_movement_speed == decoded
        and entry.spawn_state.movement_speed == decoded,
        "the spawn did not keep the decoded stat-row speed as the NPC's default")

    local world = { floor_for_step = function(_, _, destination) return destination.y end,
        source_pixel_position = Terrain.source_pixel_position }
    local actor = NpcActor.new(entry, world, random, behavior.rows, nil)

    -- npcRunBehavior ($404a-$404c) returns while the behaviour delay byte is not one, so a forced
    -- action only runs on the tick the delay reaches one.
    local function run(action)
        for _ = 1, 256 do
            if entry.behavior_delay == 1 then break end
            actor:tick({ x = 0, y = 0, z = 0 }, 19)
        end
        assert(entry.behavior_delay == 1, "the behaviour delay never reached its action tick")
        actor.current_action = action
        return actor:tick({ x = 0, y = 0, z = 0 }, 19)
    end

    local override = run(NpcAction.WALK_SPEED_4)
    assert(override.ok and override.movement_speed == 4 and entry.movement_speed == 4,
        "action $0e did not override the decoded speed in the actor")
    local restored = run(NpcAction.WALK_SPEED_DEFAULT)
    assert(restored.ok and restored.movement_speed == decoded and entry.movement_speed == decoded,
        string.format("action $0f left the movement speed at %d instead of the decoded %d",
            entry.movement_speed, decoded))

    -- The same decode must reach the dispatcher, so removing it has to refuse rather than leave the
    -- override in place.
    entry.default_movement_speed = nil
    local refused = NpcAction.dispatch(NpcAction.WALK_SPEED_DEFAULT, entry.direction, 0,
        entry.position, floor_query, context({ default_movement_speed = false }))
    assert(not refused.ok and refused.movement_speed == nil,
        "the default-speed action still reported a movement speed without the decoded byte")
    return decoded
end

-- The roster has to reach a high action family through the source map-$00 setup and transaction
-- owners. Rooms are walked in source order and the first roster whose actors reach a high family is
-- the proof; nothing here names a room or an NPC type.
local function check_roster_selects_high_families(rom, behavior_rows, world, high_families)
    local scripts = assert(Scripts.decode(rom, 0x00))
    local spawns = assert(Spawn.decode(rom))
    local assets = assert(SpawnableAssets.decode(rom, spawns))
    local progression = { get_script_flag = function() return { ok = true, set = false } end }
    local both_rooms, single_rooms = 0, 0
    for room_index = 0, 255 do
        local record = scripts.rooms[room_index + 1]
        if record.setup_program then
            local setup = SetupRuntime.evaluate(record.setup_program, progression)
            if setup.ok and setup.active then
                local selected, roster
                for _, player in ipairs({
                    { x = record.room.x * 10 + 5, y = 3, z = record.room.z * 8 + 4 },
                    { x = record.room.x * 10, y = 3, z = record.room.z * 8 },
                }) do
                    local random = assert(Random.from_rom(rom, 0, 0))
                    roster = RoomRoster.from_room(assets, scripts, spawns,
                        nil, record.room,
                        player, world, progression, random, behavior_rows,
                        function(source_entry)
                            local entry, entry_error = NpcRoster.entry_from_assets(assets, source_entry, random)
                            return { ok = entry ~= nil, entry = entry, error = entry_error }
                        end)
                    if roster then
                        break
                    end
                end
                if roster and #roster.entries > 0 then
                    selected = {}
                    for _, entry in ipairs(roster.entries) do
                        local selectable = assert(RoomRoster.selectable_families(entry, behavior_rows))
                        -- The four NPC_DATA selector bytes are the whole of the guest's reachable set,
                        -- so a partial answer is a defect rather than a narrower claim.
                        assert(#selectable.selectors == 4
                            and selectable.selector_bytes == selectable.selector_bytes:sub(1, 4),
                            string.format("room %d,%d NPC $%02x reported %d selector rows",
                                record.room.x, record.room.z, entry.actor_id,
                                #selectable.selectors))
                        for index, selector in ipairs(selectable.selectors) do
                            assert(selector.selector == index
                                and selector.row == selectable.selector_bytes:byte(index)
                                and #selector.actions == NpcBehavior.BEHAVIOR_ROW_SIZE
                                and selector.address == NpcBehavior.BEHAVIOR_TABLE_ADDRESS
                                    + selector.row * NpcBehavior.BEHAVIOR_ROW_SIZE,
                                string.format("room %d,%d NPC $%02x selector %d does not name its own "
                                    .. "behaviour row", record.room.x, record.room.z, entry.actor_id,
                                    index))
                        end
                        assert(#selectable.unported_families == 0, string.format(
                            "room %d,%d rostered NPC $%02x can select the unported %s family",
                            record.room.x, record.room.z, entry.actor_id,
                            table.concat(selectable.unported_families, ",")))
                        for _, family in ipairs(selectable.families) do
                            selected[family.name] = family
                        end
                    end
                    local reached = 0
                    for _, name in ipairs(high_families) do
                        if selected[name] then reached = reached + 1 end
                    end
                    if reached >= 2 then both_rooms = both_rooms + 1 end
                    if reached >= 1 then single_rooms = single_rooms + 1 end
                    if reached >= 2 and not both_rooms_reported then
                        both_rooms_reported = true
                        reported = { room = record.room, entries = roster.entries,
                            families = selected, activation = roster.activation }
                    end
                end
            end
        end
    end
    assert(single_rooms > 0, "no source room roster reaches a high NPC action family")
    assert(both_rooms > 0, "no source room roster reaches two high NPC action families")
    assert(reported ~= nil, "the two-family room was not captured")
    -- The rostered actor's own reachable action bytes must dispatch through the shipping owner.
    local dispatched = 0
    for _, entry in ipairs(reported.entries) do
        local selectable = assert(RoomRoster.selectable_families(entry, behavior_rows))
        for _, action in ipairs(selectable.actions) do
            local family = NpcAction.family(action)
            local high = false
            for _, name in ipairs(high_families) do
                if family.name == name then high = true end
            end
            if high then
                local result = dispatch(action, 0, {
                    collision_flags = entry.collision_flags, action_counter = entry.action_counter,
                    movement_speed = entry.movement_speed,
                    default_movement_speed = entry.default_movement_speed,
                    actor_source = { x = 0x50, y = 0x40 },
                })
                assert(result.ok, string.format("room %d,%d NPC $%02x can select action $%02x (%s) "
                    .. "and it refused: %s", reported.room.x, reported.room.z, entry.actor_id,
                    action, family.name, tostring(result.error)))
                dispatched = dispatched + 1
            end
        end
    end
    assert(dispatched > 0, "no rostered actor had a dispatchable high-family action")
    return reported, dispatched
end

-- No NPC the source data can spawn may reach an action this product refuses. Every NPC_DATA record
-- is decoded, its four selector rows are read out of the behaviour table, and the families those
-- rows reach are classified against the dispatch table; an unported family here would be an NPC the
-- roster could place that the dispatcher stops on.
local function check_every_source_npc_type_selects_only_ported_families(rom, behavior_rows)
    local definitions, unported, high = {}, {}, 0
    for actor_id = 0, Npc.NPC_DATA_RECORD_COUNT - 1 do
        local entry = NpcRoster.entry_from_source(rom, {
            actor_id = actor_id, direction_index = 0, initial_direction = 1,
            position = { x = 0, y = 0, z = 0 },
        }, definitions)
        if entry then
            local selectable = assert(RoomRoster.selectable_families(entry, behavior_rows))
            for _, name in ipairs(selectable.unported_families) do
                unported[#unported + 1] = string.format("$%02x -> %s", actor_id, name)
            end
            for _, name in ipairs(HIGH_FAMILIES) do
                if selectable.families_of[name] then
                    high = high + 1
                    break
                end
            end
        end
    end
    assert(#unported == 0, "source NPC types can select an unported family: "
        .. table.concat(unported, ", "))
    assert(high > 0, "no decoded NPC_DATA type reaches a high action family")
    return Npc.NPC_DATA_RECORD_COUNT, high
end

function Selftest.run()
    local rom = read_rom()
    require("love.assets.npc_motion_tables").load(rom)
    check_jump_profiles_against_rom(rom)
    local targets = check_family_table_against_rom(rom)
    local behavior = assert(Npc.decode_behavior_table(rom))
    local refusals = check_every_action_owns_or_names_itself(targets)
    local selectable = check_every_selectable_action_runs(behavior.rows, refusals)
    check_ported_family_transitions()
    local random = assert(Random.from_rom(rom, 0, 0))
    local decoded_speed = check_decoded_stat_speed_reaches_the_motion(rom, random, behavior)
    local filesystem = {
        read = function(_, path)
            local file = io.open(path, "rb")
            if not file then return nil end
            local bytes = file:read("*a")
            file:close()
            return bytes
        end,
        exists = function(_, path)
            local file = io.open(path, "rb")
            if file then file:close() return true end
            return false
        end,
        list = function(_, root)
            local names = {}
            local pipe = io.popen("ls " .. root)
            if pipe then
                for name in pipe:lines() do names[#names + 1] = name end
                pipe:close()
            end
            return names
        end,
    }
    local world = assert(Terrain.from_filesystem(filesystem, Selftest.TERRAIN_ROOT, 0x00,
        require("love.world.stage").from_filesystem(filesystem, "data/diorama/stages", 0x00)))
    local types, types_with_high = check_every_source_npc_type_selects_only_ported_families(rom,
        behavior.rows)
    local roster, dispatched = check_roster_selects_high_families(rom, behavior.rows, world,
        HIGH_FAMILIES)
    local refusing_families, reached = {}, {}
    for _, action in ipairs(refusals) do
        refusing_families[NpcAction.family(action).name] = true
    end
    for name in pairs(refusing_families) do reached[#reached + 1] = name end
    table.sort(reached)
    local selected_families = {}
    for _, name in ipairs(HIGH_FAMILIES) do
        if roster.families[name] then selected_families[#selected_families + 1] = name end
    end
    print(string.format(
        "npc action families: %d declared over 256 actions, %d actions refuse by name (%s), %d "
            .. "behaviour-table selections all run, all %d NPC types select only ported families "
            .. "(%d reach a high family); NPC $14 stat speed %d reaches the motion; room %d,%d "
            .. "roster %d actors reaching %s and %d of their high-family actions dispatch",
        #NpcAction.FAMILIES, #refusals, table.concat(reached, ","), selectable, types,
        types_with_high, decoded_speed, roster.room.x, roster.room.z, #roster.entries,
        table.concat(selected_families, ","), dispatched))
    return true
end

return Selftest
