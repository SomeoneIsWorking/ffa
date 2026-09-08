local NpcCollisionAdapter = require("love.game.npc_collision_adapter")
local NpcObjectJump = require("love.game.npc_object_jump")

local CadencedMotion = {}
CadencedMotion.FIRST = 0x90
CadencedMotion.LAST = 0x9F

local DELAYS = {} -- taken out of the history: it was the ROM's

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

local function delay(counter, speed, phase)
    local adjusted_counter = counter
    local parity
    if counter % 2 == 1 then
        parity = (counter - 1) % 2
    else
        local doubled = (counter * 2) % 256
        if doubled >= speed then
            adjusted_counter = 0
        end
        parity = (math.floor(doubled / 2) - 1) % 2
    end
    local base = phase == 0 and 0x42 or (phase - 1) * 2
    local index = base + parity
    local value = DELAYS[index + 1]
    if value == nil then
        return failure(string.format("cadence phase %d indexes past source delay table", phase))
    end
    return { ok = true, value = value, action_counter = adjusted_counter, table_index = index }
end

local function advance(action, phase, counter, speed, direction, position)
    local profile = NpcObjectJump.profile_for_action(action - 0x20)
    if not profile then
        return failure(string.format("cadenced action $%02x has no shared profile", action))
    end
    local current_phase = phase
    local current_counter = counter
    local current_position = position
    local last_profile
    local toggle_count = 0
    local visited = {}
    for _ = 1, #profile * 256 do
        local key = current_phase .. ":" .. current_counter
        if visited[key] then
            return failure("cadence recursion repeated phase/counter state")
        end
        visited[key] = true
        if current_counter == 0 then
            local step = NpcObjectJump.dispatch_unobstructed_profile(action - 0x20, action,
                current_phase, direction, current_position)
            if not step.ok then
                return step
            end
            current_phase = step.action_result
            current_position = step.position
            last_profile = step
        end
        current_counter = (current_counter + 1) % 256
        toggle_count = toggle_count + 1
        local next_delay = delay(current_counter, speed, current_phase)
        if not next_delay.ok then
            return next_delay
        end
        current_counter = next_delay.action_counter
        if next_delay.value ~= 0 then
            local result = {
                ok = true, action_result = current_phase, position = current_position,
                action_counter = current_counter, coordinate_toggle_count = toggle_count,
                behavior_delay = next_delay.value,
            }
            if last_profile then
                result.profile_step = last_profile
            end
            return result
        end
    end
    return failure("cadence recursion exhausted its scheduling state space")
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
    result.movement = "cadenced_gridless"
    if result.profile_step and result.profile_step.complete then
        result.restore_collision_flags = true
    end
    return result
end

return CadencedMotion
