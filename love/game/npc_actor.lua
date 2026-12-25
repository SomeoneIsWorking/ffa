local CollisionDirection = require("love.game.collision_direction")
local DeathChestPosition = require("love.game.death_chest_position")
local NpcAction = require("love.game.npc_action")
local NpcBehavior = require("love.game.npc_behavior")
local Npc = require("love.assets.npc")
local NpcObjectJumpHandler = require("love.game.npc_object_jump_handler")
local NpcSlide = require("love.game.npc_slide")
local Playfield = require("love.game.playfield")
local Target = require("love.game.target")
local Walkability = require("love.world.walkability")

local NpcActor = {}
NpcActor.__index = NpcActor

local POSE_DIRECTION = { [1] = 0, [2] = 1, [4] = 2, [8] = 3 }

local function failure(message)
    return { ok = false, error = message }
end

-- bank00 setFrameForObject ($085d-$0875) picks the metasprite row from the object's direction byte
-- with the same bit 0 / bit 1 / bit 2 / else order the guest's own axis tests use, so a byte that
-- holds two axis bits presents along the lower one.
function NpcActor.pose_direction(direction)
    if type(direction) ~= "number" or direction ~= math.floor(direction)
        or direction < 1 or direction > 0x0F then
        return failure("NPC presentation direction is not an FFA direction mask")
    end
    if direction % 2 == 1 then
        return { ok = true, value = POSE_DIRECTION[1] }
    elseif direction % 4 >= 2 then
        return { ok = true, value = POSE_DIRECTION[2] }
    elseif direction % 8 >= 4 then
        return { ok = true, value = POSE_DIRECTION[4] }
    end
    return { ok = true, value = POSE_DIRECTION[8] }
end

-- The step query for an NPC's own walk. The guest asks only at the start of a tile's 8 pixels (NpcMotion), so
-- the ground must reach their far end too: authored ground ends between two tiles, and an NPC left standing
-- on its edge could never step off it.
function NpcActor.stride_query(world, obstruction)
    local query = Walkability.step_query(world, obstruction)
    return function(from, destination)
        local floor = query(from, destination)
        if not floor or type(world.floor_at) ~= "function" then return floor end
        local function reach(a, b) return a == b and a or a + (b > a and 0.5 or -0.5) end
        local far = { x = reach(from.x, destination.x), y = floor, z = reach(from.z, destination.z) }
        return world:floor_at(far) and floor or nil
    end
end

function NpcActor.new(entry, world, random_state, behavior_table, obstruction)
    -- wNpcRuntimeData+6 is zeroed with the rest of the record when the guest spawns the NPC and is
    -- written only by a passing collision preflight; the object's direction byte is the facing
    -- mask it was created with.
    entry.runtime_direction_byte = entry.runtime_direction_byte or 0
    entry.object_direction_byte = entry.object_direction_byte or entry.direction
    return setmetatable({ entry = entry, world = world, random_state = random_state,
        behavior_table = behavior_table, current_action = -1, action_phase = 0,
        obstruction = obstruction, coordinate_high_bits_toggled = false,
        blocked_on_opaque_action = false, last_result = {} }, NpcActor)
end

function NpcActor:refresh_pose(direction)
    if not self.entry.definition or not self.entry.definition.metasprites then
        return { ok = true }
    end
    local selected = NpcActor.pose_direction(direction or self.entry.direction)
    if not selected.ok then
        return selected
    end
    local pose_direction = selected.value
    local animation = self.entry.pose_animation or 0
    if self.entry.pose and self.entry.pose_direction == pose_direction
        and self.entry.pose.animation == animation then
        return { ok = true, pose_direction = pose_direction, pose_animation = animation }
    end
    -- A walk goes back and forth between two pictures.
    local key = animation * 4 + pose_direction
    if self.posed ~= self.entry.definition then self.posed, self.poses = self.entry.definition, {} end
    if not self.poses[key] then
        local pose, pose_error = Npc.decode_pose(self.entry.definition, pose_direction, animation)
        if not pose then
            return failure("NPC presentation pose decode failed: " .. pose_error)
        end
        self.poses[key] = pose
    end
    self.entry.pose = self.poses[key]
    self.entry.pose_direction = pose_direction
    self.entry.pose_animation = animation
    return { ok = true, pose_direction = pose_direction, pose_animation = animation }
end

-- What the NPC moves over: ground, water or air.
function NpcActor:medium()
    return Walkability.medium(self.world, self.obstruction, self.entry.collision_flags or 0)
end

-- A gridless flight keeps the height it began at; its end puts the NPC on the ground there.
function NpcActor:land()
    local entry, world = self.entry, (self:medium())
    local floor = world and type(world.floor_at) == "function" and world:floor_at(entry.position)
    if floor then
        entry.position = { x = entry.position.x, y = floor, z = entry.position.z }
        entry.y = floor
    end
end

-- Whether a walk's second picture shows at this place, on FFA's screen (00:0C0C): the two change every four pixels of
-- Y + X, and an object at rest on the 8px grid has the first.
function NpcActor.mid_step(source)
    local along = (source.x + source.y) % 8
    return along >= 2 and along < 6
end

-- getNpcPose 03:425B for a tick that runs `action` with no picture asked for: a jump and a wait have their own.
function NpcActor:step_pose(action, source)
    local definition = self.entry.definition
    if not definition or not definition.unknown_bytes then return { ok = true } end
    local family = math.floor(action / 0x20)
    local selector = family == 3 and 2 or action == 2 and 4 or NpcActor.mid_step(source) and 1 or 0
    self.entry.pose_animation = definition.unknown_bytes:byte(selector + 1)
    return self:refresh_pose()
end

function NpcActor:consume_pose_override()
    local selector = self.entry.pending_pose_selector
    if selector == 0xFF then
        return { ok = true, consumed = false }
    end
    local selector_bytes = self.entry.definition and self.entry.definition.unknown_bytes
    if type(selector_bytes) ~= "string" or #selector_bytes ~= 6 then
        return failure("NPC presentation pose selector table must contain six NPC_DATA bytes")
    end
    if type(selector) ~= "number" or selector ~= math.floor(selector) or selector < 0 or selector >= 6 then
        return failure(string.format("NPC presentation pose selector %s is outside NPC_DATA", tostring(selector)))
    end
    local animation = selector_bytes:byte(selector + 1)
    if animation >= 3 then
        return failure(string.format("NPC_DATA presentation pose row %d is outside the decoded metasprite table",
            animation))
    end
    self.entry.pending_pose_selector = 0xFF
    self.entry.pose_animation = animation
    local refreshed = self:refresh_pose()
    if not refreshed.ok then
        return refreshed
    end
    refreshed.consumed = true
    refreshed.selector = selector
    return refreshed
end

-- processHitNpc 03:4A43: the running behaviour is over and the NPC stands on the grid. A diagonal blow pushes the way
-- the movement tests a direction byte's bits.
function NpcActor:_begin_recoil()
    local entry = self.entry
    entry.recoil_began = nil
    self.current_action, self.action_phase, entry.jump_height = -1, 0, nil
    entry.direction = CollisionDirection.leading(entry.direction)
    local snapped = DeathChestPosition.nearest_authored(self.world, entry.position)
    if snapped.ok and not snapped.floorless then entry.position, entry.y = snapped.position, snapped.position.y end
end

-- `due` when the caller has counted the behaviour delay down to this tick already (a recoil in progress).
function NpcActor:tick(player_position, player_hp, due)
    if self.entry.active == false or self.blocked_on_opaque_action then
        return self.last_result
    end
    if self.entry.recoil_began then self:_begin_recoil() end
    if self.entry.action_dropped then
        self.entry.action_dropped, self.entry.jump_height = nil, nil
        self.current_action, self.action_phase = -1, 0
    end
    -- npcDamageKnockback 03:4118: it steps back from the blow, again and again until the timer passes $2c.
    if due and self.current_action < 0 and self.entry.current_behavior == NpcAction.STEP_BACKWARD then
        self.current_action, self.action_phase = NpcAction.STEP_BACKWARD, 0
    end
    local actor_source = Playfield.source_of(self.world, self.entry.position)
    local player_source = self.world:source_pixel_position(player_position)
    if not actor_source or not player_source then
        self.blocked_on_opaque_action = true
        self.last_result = { ok = false, phase = "source_boundary",
            error = "NPC actor or player position has no source pixels" }
        return self.last_result
    end
    if self.current_action < 0 and self.entry.slide then
        NpcSlide.tick(self.entry, self.world, self.obstruction, self.word_at)
        self.last_result = { ok = true, phase = "sliding" }
        return self.last_result
    end
    -- npcRunBehavior ($404a-$404f) is the guest's first act: the behavior delay byte is decremented
    -- and the routine returns while it is non-zero, and the byte is reloaded from the movement speed
    -- on the tick the behavior runs. Nothing below the gate moves, so the pose override, the
    -- behavior choice and the running action are all behind it.
    local due_delay = due and 1 or self.entry.behavior_delay
    if not due and Target.tick_behavior_timer(self.entry).phase ~= "ready" then
        return { ok = true, phase = "waiting", behavior_delay = self.entry.behavior_delay }
    end
    local pose_result = self:consume_pose_override()
    if not pose_result.ok then
        self.blocked_on_opaque_action = true
        self.last_result = { ok = false, phase = "presentation_boundary", error = pose_result.error }
        return self.last_result
    end
    if self.current_action < 0 then
        local behavior_bytes = self.entry.definition.behavior_bytes
        local behavior = NpcBehavior.tick({
            delay_ticks = due_delay,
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
        -- call_03_418b: Slep and Mute turn the chosen action into standing; class $d0 knows neither.
        if self.status_effects and math.floor(self.entry.collision_flags / 0x10) ~= 0x0D then
            local filtered = self.status_effects:resolve_action(self.entry, self.current_action)
            assert(filtered.ok, filtered.error)
            if filtered.suppressed then self.current_action = 0 end
        end
        self.action_phase = 0
    end
    if not pose_result.consumed then
        local stepped = self:step_pose(self.current_action, actor_source)
        assert(stepped.ok, stepped.error)
    end
    local result = NpcAction.dispatch(self.current_action, self.entry.direction, self.action_phase,
        self.entry.position, NpcActor.stride_query(self:medium()), {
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
    local refreshed = self:refresh_pose(result.direction)
    if not refreshed.ok then
        self.blocked_on_opaque_action = true
        self.last_result = { ok = false, phase = "presentation_boundary", error = refreshed.error }
        return self.last_result
    end
    self.entry.position = result.position
    self.entry.jump_height = NpcObjectJumpHandler.height_after(self.entry.jump_height, result)
    self.entry.direction = result.direction
    self.entry.y = result.position.y
    self.entry.current_behavior = self.current_action
    -- The guest's object direction byte is its own store: the step owners emit the value the
    -- movement writes ($4f14 for the forward step, $4f3b/$4f47 for the backward one) and
    -- preserve_object_direction when the phase-two step returns before the write at all.
    if result.object_direction_byte ~= nil and not result.preserve_object_direction then
        self.entry.object_direction_byte = result.object_direction_byte
    end
    if result.collision_preflight and result.collision_preflight.allowed then
        -- $5511-$5528: the same passing preflight clears the collision flags' low nibble and
        -- stores wNpcRuntimeData+6.
        self.entry.collision_flags = self.entry.collision_flags - self.entry.collision_flags % 16
        if result.collision_preflight.runtime_direction_byte == nil then
            self.blocked_on_opaque_action = true
            self.last_result = { ok = false, phase = "collision_boundary",
                error = "a passing NPC collision preflight carried no runtime direction byte" }
            return self.last_result
        end
        self.entry.runtime_direction_byte = result.collision_preflight.runtime_direction_byte
    end
    if result.restore_collision_flags then
        self:land()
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
    -- $5341-$5354: a cadence owner that ran inside the action writes its own delay byte, which the
    -- completion path below then overwrites with 1 exactly as $40f3/$40f8 does.
    if result.behavior_delay ~= nil then
        self.entry.behavior_delay = result.behavior_delay
    end
    if result.coordinate_toggle_count and result.coordinate_toggle_count % 2 == 1 then
        self.coordinate_high_bits_toggled = not self.coordinate_high_bits_toggled
    end
    if result.complete then
        self.current_action = -1
        self.action_phase = 0
        self.entry.current_behavior = 0
        self.entry.behavior_delay = 1
        NpcSlide.settle(self.entry, self.world, self.word_at)
    else
        self.action_phase = result.action_result
    end
    return result
end

return NpcActor
