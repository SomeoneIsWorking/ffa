local NpcAction = require("love.game.npc_action")
local NpcBehavior = require("love.game.npc_behavior")
local Target = require("love.game.target")

local NpcActor = {}
NpcActor.__index = NpcActor

local function source_pixels(position)
    local room_x = math.floor(position.x / 10)
    local room_z = math.floor(position.z / 8)
    return {
        x = math.floor((position.x - room_x * 10) * 16 + 0.5) % 256,
        y = math.floor((position.z - room_z * 8) * 16 + 0.5) % 256,
    }
end

function NpcActor.new(entry, world, random_state, behavior_table, obstruction)
    return setmetatable({ entry = entry, world = world, random_state = random_state,
        behavior_table = behavior_table, current_action = -1, action_phase = 0,
        obstruction = obstruction, coordinate_high_bits_toggled = false,
        blocked_on_opaque_action = false, last_result = {} }, NpcActor)
end

function NpcActor:tick(player_position, player_hp)
    if self.entry.active == false or self.blocked_on_opaque_action then
        return self.last_result
    end
    if self.entry.damage_timer > 0 then
        self.current_action = -1
        self.action_phase = 0
        return { ok = true, phase = "damage_recovery" }
    end
    local actor_source = source_pixels(self.entry.position)
    local player_source = source_pixels(player_position)
    if self.current_action < 0 then
        if self.entry.behavior_delay ~= 1 then
            Target.tick_behavior_timer(self.entry)
            return { ok = true, phase = "waiting", behavior_delay = self.entry.behavior_delay }
        end
        local behavior_bytes = self.entry.definition.behavior_bytes
        local behavior = NpcBehavior.tick({
            delay_ticks = self.entry.behavior_delay,
            movement_speed = self.entry.movement_speed,
            current_behavior = 0,
            random_byte = self.random_state:next_byte(),
            npc_x = actor_source.x,
            npc_z = actor_source.y,
            player_x = player_source.x,
            player_z = player_source.y,
            player_hp = player_hp,
            npc_hp = self.entry.current_hp,
        }, behavior_bytes, self.behavior_table)
        if not behavior.ok then
            self.blocked_on_opaque_action = true
            self.last_result = { ok = false, phase = "behavior_boundary", error = behavior.error }
            return self.last_result
        end
        self.entry.behavior_delay = behavior.next_delay_ticks
        if behavior.phase ~= "behavior_candidate" then
            self.last_result = behavior
            return behavior
        end
        self.current_action = behavior.candidate_action
        self.action_phase = 0
    end
    local result = NpcAction.dispatch(self.current_action, self.entry.direction, self.action_phase,
        self.entry.position, function(from, destination)
            local floor = self.world:floor_for_step(from, destination)
            if floor ~= nil and self.obstruction and self.obstruction:blocks_step(destination, floor) then
                return nil
            end
            return floor
        end, {
            actor_source = actor_source,
            player_source = player_source,
            object_speed = self.entry.object_speed,
            collision_flags = self.entry.collision_flags,
            action_counter = self.entry.action_counter,
            movement_speed = self.entry.movement_speed,
            default_movement_speed = self.entry.default_movement_speed,
            projectile_type = self.entry.stats and self.entry.stats.projectile_type,
            owner_object_id = self.entry.object_id,
        })
    self.last_result = result
    if not result.ok then
        self.blocked_on_opaque_action = true
        self.last_result.phase = "opaque_action_boundary"
        return self.last_result
    end
    self.entry.position = result.position
    self.entry.direction = result.direction
    self.entry.y = result.position.y
    self.entry.current_behavior = self.current_action
    if result.collision_preflight and result.collision_preflight.allowed then
        self.entry.collision_flags = self.entry.collision_flags - self.entry.collision_flags % 16
    end
    if result.restore_collision_flags then
        self.entry.collision_flags = self.entry.default_collision_flags
    end
    if result.movement_speed ~= nil then
        self.entry.movement_speed = result.movement_speed
    end
    if result.pending_pose_selector ~= nil then
        self.entry.pending_pose_selector = result.pending_pose_selector
    end
    if result.action_counter ~= nil then
        self.entry.action_counter = result.action_counter
    end
    if result.coordinate_toggle_count and result.coordinate_toggle_count % 2 == 1 then
        self.coordinate_high_bits_toggled = not self.coordinate_high_bits_toggled
    end
    if result.complete then
        self.current_action = -1
        self.action_phase = 0
        self.entry.current_behavior = 0
        self.entry.behavior_delay = 1
    else
        self.action_phase = result.action_result
    end
    return result
end

return NpcActor
