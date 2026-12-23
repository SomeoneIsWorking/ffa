local MotionTables = require("love.assets.npc_motion_tables")
local NpcCollisionAdapter = require("love.game.npc_collision_adapter")
local NpcObjectJump = require("love.game.npc_object_jump")

local CadencedMotion = {}
CadencedMotion.FIRST = 0x90
CadencedMotion.LAST = 0x9F

-- The delays are bank03 data_03_52b4, 68 bytes $52b4-$52f7. call_03_52f8 ($5341-$534b) adds its computed
-- index to this window's low byte, so the index is measured from the window base rather than from
-- the table's own zero. The window is 256 bytes wide ($52b4-$53b3) and a reachable (phase, counter)
-- pair never leaves the 68 named bytes: phase 1..34 decodes to bases 0..66 and the terminal phase
-- 0 saturates to $42 = 66, so the largest index read is 67.
--
-- bank03 $533a-$533f: `dec C / sla C / jr NC / ld C, $42`. The carry `sla C` takes comes from bit 7
-- of C-1, so phase 0 (C-1 = $ff) and every phase from $81 up saturate to $42 = 66, and phases 1-34
-- decode to 2*(phase-1). This is the base the delay index is added to, and it is the PHASE the
-- routine currently holds in C, never the counter.
local function delay_base(phase)
    if phase == 0 then
        return 0x42
    end
    local shifted = phase - 1
    if shifted >= 0x80 then
        return 0x42
    end
    return (shifted * 2) % 256
end

local function failure(message)
    return { ok = false, error = message }
end

function CadencedMotion.is_action(action)
    return type(action) == "number" and action == math.floor(action)
        and action >= CadencedMotion.FIRST and action <= CadencedMotion.LAST
end

local function validate(action, phase, counter, speed, collision_flags, direction, position, source,
    floor_query)
    if not CadencedMotion.is_action(action) then
        return "cadenced motion requires an action in $90-$9f"
    end
    for _, value in ipairs({ phase, counter, speed, collision_flags }) do
        if type(value) ~= "number" or value ~= math.floor(value) or value < 0 or value > 0xFF then
            return "cadenced phase, counter, speed, and collision flags must be unsigned bytes"
        end
    end
    if speed == 0 then
        return "cadenced motion requires a positive movement speed"
    end
    if direction ~= 1 and direction ~= 2 and direction ~= 4 and direction ~= 8 then
        return "cadenced motion direction must be one of the FFA direction masks"
    end
    if type(position) ~= "table" or type(source) ~= "table" then
        return "cadenced motion requires finite position and source coordinates"
    end
    if type(floor_query) ~= "function" then
        return "cadenced motion requires the authored floor query"
    end
    return nil
end

-- One pass of call_03_52f8 ($531e-$534e). $5325 branches on bit 0 of the INCREMENTED counter, so
-- the speed reset below only ever sees an even counter+1, and $5337-$5338 reduce that accumulator
-- back to the parity of the counter the level started with. The byte $5354 stores is the same value
-- this returns, and $5350 is the behaviour-delay write the caller composes with.
local function cadence_level(counter, speed, phase)
    local parity = counter % 2
    local following = (counter + 1) % 256
    if following % 2 == 0 and (following * 2) % 256 >= speed then
        following = 0
    end
    local index = (delay_base(phase) + parity) % 256
    local value = MotionTables.current().delays[index + 1]
    if value == nil then
        return failure(string.format(
            "cadence phase %d at counter parity %d indexes delay byte %d, past the 68 bytes the "
                .. "source names at $52b4", phase, parity, index))
    end
    return { ok = true, value = value, counter = following, index = index }
end

-- call_03_52f8 recurses at $534e while the delay byte it read is zero, and each pass moves the
-- object gridless with the $8080 vector before it decodes its own index. call_03_5369 replaces C
-- with the profile step's result when the level starts on counter zero, and $5341 then adds the
-- parity to that C, so the advanced phase is what every later level indexes with and what $5356
-- returns as the action's phase byte.
local function advance(action, phase, counter, speed, direction, position)
    local argument = action - 0x20
    if not NpcObjectJump.profile_for_action(argument) then
        return failure(string.format("cadenced action $%02x has no shared profile", action))
    end
    local current_phase = phase
    local current_counter = counter
    local current_position = position
    local last_profile
    local toggle_count = 0
    local visited = {}
    while true do
        local key = current_phase .. ":" .. current_counter
        if visited[key] then
            return failure("cadence recursion repeated phase/counter state")
        end
        visited[key] = true
        if current_counter == 0 then
            local step = NpcObjectJump.dispatch_unobstructed_profile(argument, action,
                current_phase, direction, current_position)
            if not step.ok then
                return step
            end
            current_phase = step.action_result
            current_position = step.position
            last_profile = step
        end
        toggle_count = toggle_count + 1
        local level = cadence_level(current_counter, speed, current_phase)
        if not level.ok then
            return level
        end
        current_counter = level.counter
        if level.value ~= 0 then
            return {
                ok = true,
                action_result = current_phase,
                position = current_position,
                action_counter = current_counter,
                coordinate_toggle_count = toggle_count,
                behavior_delay = level.value,
                table_index = level.index,
                profile_step = last_profile,
                movement = "cadenced_gridless",
            }
        end
    end
end

function CadencedMotion.dispatch(action, phase, counter, speed, collision_flags, direction, position,
    source, floor_query)
    local error_message = validate(action, phase, counter, speed, collision_flags, direction,
        position, source, floor_query)
    if error_message then
        return failure(error_message)
    end
    local result = { ok = true, action = action, direction = direction, position = position }
    if phase == 0 then
        local collision = NpcCollisionAdapter.preflight(action, collision_flags, source, position,
            direction, floor_query)
        if not collision.ok then
            return collision
        end
        result.collision_preflight = collision
        if not collision.allowed then
            result.action_result = 0
            result.complete = true
            result.action_counter = counter
            result.coordinate_toggle_count = 0
            result.movement = "preflight_blocked"
            return result
        end
        -- call_03_535e clears wNpcRuntimeData+7 when the phase-zero preflight passes, so the cadence
        -- always starts its own counter from zero.
        counter = 0
    end
    local advanced = advance(action, phase, counter, speed, direction, position)
    if not advanced.ok then
        return advanced
    end
    for key, value in pairs(advanced) do
        result[key] = value
    end
    result.complete = result.action_result == 0
    if result.profile_step and result.profile_step.complete then
        result.restore_collision_flags = true
    end
    return result
end

return CadencedMotion
