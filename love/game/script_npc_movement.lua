-- The guest's script-driven NPC movement, as one owner.
--
-- The room script reaches it through eighty opcode values, and every one of them lands in the same
-- three bank $00 routines and the bank $03 routines they dispatch to:
--
--   checkForFollower         00:28C2   which runtime record a script's NPC 1..7 addresses
--   scriptObjectBehaviorMove 00:2879   queues one action byte and decides whether the script may
--                                        advance; its `ret NZ` at $287E is the stall
--   scriptNpcDelete          00:2859   the delete row, gated on checkForMovingObjects ($289B)
--   objectBehaviorMove       03:4B70   writes the action byte and claims a moving-list slot
--   moveObjectsDuringScript  03:4B4F   the per-frame drain, one npcRunBehavior per listed object
--
-- What this owner holds is the mechanism, not the movement: which runtime record an operation
-- addresses, when the script is allowed to advance, and which action byte the record is left holding.
-- Every action byte is dispatched through love/game/npc_action.lua -- the port of npcActionJumptable
-- ($4C55-$4E54) -- which hands the step itself to love/game/npc_motion.lua. The source's movement
-- rules therefore stay implemented once and this owner adds no second copy of them.
--
-- scriptNpcSetPosition (00:123E), the tenth operation in each of the eight rows, places a record on a
-- tile through updateNpcPosition (03:4AF9) once nothing is moving; `place` and `remove` are the host's.

local NpcAction = require("love.game.npc_action")
local NpcObjectJumpHandler = require("love.game.npc_object_jump_handler")

local Movement = {}
Movement.__index = Movement

-- wObjectsMovingDuringScript ($C5A0) is eight object ids. getEmptyObjectsMovingDuringScriptSlot
-- ($4B62) scans it for the first entry EQUAL to the value it is handed -- the object id when the
-- script asks whether that object is already moving, zero when it asks for a free slot -- so one list
-- answers both questions, and eight is the guest's length rather than a bound this port chose.
Movement.SLOT_LIMIT = 8
-- getNpcRuntimeDataByID ($429B) rejects a record number of $FF and destroyNPC ($435F) reads the same
-- value as "this record holds no object". An empty runtime record is $FF.
Movement.EMPTY_RECORD = 0xFF
-- The action bytes the nine ported operations queue, each from the bank $00 handler that loads it: $04
-- and $05 for the two steps ($1262/$126E), $1C-$1F for the four facings ($127A/$1286/$1292/$129E),
-- $0E and $0F for the two walk speeds ($12BE/$12CA). npcActionJumptable holds all eight of them, so
-- love/game/npc_action.lua already owns what they do and this owner only chooses which one to queue.
Movement.STEP_FORWARD = NpcAction.STEP_FORWARD
Movement.STEP_BACKWARD = NpcAction.STEP_BACKWARD
Movement.FACE_EAST, Movement.FACE_WEST, Movement.FACE_NORTH, Movement.FACE_SOUTH = 0x1C, 0x1D, 0x1E, 0x1F

-- The nine operations, and what each does with the runtime record it addresses: `queue` writes the
-- action byte at wNpcRuntimeData+4, `delete` empties the record. The operation names are the decoded
-- names from love/assets/room_story_program.lua; the runner sends one back for every one of them.
Movement.OPERATIONS = {
    npc_step_forward = { action = Movement.STEP_FORWARD, kind = "queue" },
    npc_step_backward = { action = Movement.STEP_BACKWARD, kind = "queue" },
    npc_face_right = { action = Movement.FACE_EAST, kind = "queue" },
    npc_face_left = { action = Movement.FACE_WEST, kind = "queue" },
    npc_face_up = { action = Movement.FACE_NORTH, kind = "queue" },
    npc_face_down = { action = Movement.FACE_SOUTH, kind = "queue" },
    npc_walk_speed_4 = { action = NpcAction.WALK_SPEED_4, kind = "queue" },
    npc_walk_speed_default = { action = NpcAction.WALK_SPEED_DEFAULT, kind = "queue" },
    npc_delete = { kind = "delete" },
    npc_set_position = { kind = "place" },
}

local function failure(message)
    return { ok = false, error = message }
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

-- Whether an effect owner's command names one of this owner's operations. The shared effect owner
-- (love/game/room_story_events.lua) asks through this instead of repeating the list, so an operation
-- added here is routed here and nowhere else.
function Movement.is_operation(operation)
    return type(operation) == "string" and Movement.OPERATIONS[operation] ~= nil
end

-- `actors` returns the room's live NPC actors keyed by runtime record -- love/game/room_object_slots.lua
-- already keeps the guest's two tables apart (the object ids 7..19 and the eight runtime records), so
-- a record's object id is a property of a record rather than arithmetic this owner repeats.
-- `floor_query` answers the authored floor for one step, and `source_projection` maps an authored
-- position into the room-local source pixels the movement owners step in. All three are the host's:
-- this owner holds no NPC state of its own beyond the guest's two script-side structures.
-- `remove(actor)` takes a deleted record's object out of the room, and `place(actor, source)` puts one
-- on room-local source pixels; a caller that supplies neither gets the refusal, not a silent success.
function Movement.new(actors, follower_present, floor_query, source_projection, remove, place)
    if type(actors) ~= "function" or type(follower_present) ~= "function" then
        return nil, "script NPC movement requires a runtime-record actor lookup and the follower predicate"
    end
    if type(floor_query) ~= "function" or type(source_projection) ~= "function" then
        return nil, "script NPC movement requires the authored floor query and source projection"
    end
    -- wObjectsMovingDuringScript starts as eight zero bytes, and both of the guest's searches compare
    -- with `cp A, [HL]`, so a free slot is a zero and never a hole: the list is eight entries from the
    -- start rather than a table that grows.
    local moving = {}
    for slot = 1, Movement.SLOT_LIMIT do moving[slot] = 0 end
    return setmetatable({ actors = actors, follower_present = follower_present,
        floor_query = floor_query, source_projection = source_projection, moving = moving,
        remove = remove, place = place,
        queued = {}, state = {}, retired = {} }, Movement)
end

-- checkForFollower (00:28C2-$28D4): object 7's collision flags, masked to their high nibble, are $D0
-- while a follower is mounted. Object 7 is runtime record 0 -- the follower's own record while it is
-- mounted, and the room's first NPC otherwise -- which is why the test is the flags and not a slot
-- number, and why every NPC handler adds the returned value to its row number ($125F, $12D3, $1347
-- ...). The predicate is injected because the collision flags are the live NPC owner's: a movement
-- owner that read them itself would put the source's collision classes in a second place.
function Movement:follower_offset()
    if not self.follower_present() then return 0 end
    return 1
end

-- getEmptyObjectsMovingDuringScriptSlot ($4B62-$4B6F) for one value: the index of the first slot
-- equal to it. Zero finds a free slot, because a free slot holds zero.
function Movement:find_slot(value)
    for index = 1, Movement.SLOT_LIMIT do
        if (self.moving[index] or 0) == value then return index end
    end
    return nil
end

-- checkForMovingObjects ($289B): the OR of all eight moving-list bytes, non-zero unless every one of
-- them is clear.
-- checkForMovingObjects ($289B-$28A9): it ORs all eight wObjectsMovingDuringScript bytes into C and
-- returns zero only when every one of them is clear. So the answer is "is ANY object moving" -- not the
-- same question as "is there a free entry", which is what find_slot(0) asks, and one listed object is
-- already enough to hold up a delete.
function Movement:has_moving_objects()
    for slot = 1, Movement.SLOT_LIMIT do
        if self.moving[slot] ~= 0 then return true end
    end
    return false
end

function Movement:claim_slot(object_id)
    local free = self:find_slot(0)
    if free then
        self.moving[free] = object_id
        return free
    end
    return nil
end

function Movement:actor(index)
    if type(index) ~= "number" or index < 0 or index >= Movement.SLOT_LIMIT then return nil end
    local actor = self.actors(index)
    if actor == nil then return nil end
    if type(actor) ~= "table" or type(actor.entry) ~= "table" then
        return nil, string.format("script NPC runtime record %d has no NPC actor entry", index)
    end
    return actor, nil
end

-- The record's object id, which is what objectBehaviorMove ($4B87) puts into the moving list. A
-- record with no live actor holds $FF: the value destroyNPC ($435F) reads as empty, and the one
-- moveObjectDuringScript ($4B24) frees without ever running the object.
function Movement:object_id_at(index)
    local actor, actor_error = self:actor(index)
    if actor_error then return nil, actor_error end
    if actor == nil then return Movement.EMPTY_RECORD end
    local object_id = actor.entry.object_id
    if not is_byte(object_id) then
        return nil, string.format("script NPC runtime record %d carries no object id byte", index)
    end
    return object_id
end

-- getNpcRuntimeDataByID ($429B): the runtime record whose object id is this one.
function Movement:index_of_object(object_id)
    for index = 0, Movement.SLOT_LIMIT - 1 do
        local candidate, candidate_error = self:object_id_at(index)
        if candidate_error then return nil end
        if candidate == object_id then return index end
    end
    return nil
end

-- The queued action byte, the runtime record's +4. objectBehaviorMove ($4BAA) stores it and
-- moveObjectDuringScript ($4B4A) clears it, so a script is its only writer: love/game/npc_actor.lua
-- selects its own behaviour from a different byte and never reads this one.
function Movement:queued_action(index)
    return self.queued[index] or 0
end

-- One script operation, and the runner's advance decision. `queued` is the guest's Z flag out of
-- objectBehaviorMove: true means getNextScriptInstruction ran ($287F), false means the same opcode
-- runs again next frame exactly as it would in the guest. There is no third outcome -- an operation
-- this owner cannot perform fails by name instead of reporting a movement it did not make.
function Movement:execute(command)
    if type(command) ~= "table" then return failure("script NPC movement needs a command") end
    -- The shared effect owner routes on `op`, the same field every other script operation carries, so
    -- `command.op` is the decoded operation name and `command.npc` the row its handler names.
    local operation = Movement.OPERATIONS[command.op]
    local follower, row = self:follower_offset(), nil
    local function refused(message)
        local result = failure(message)
        result.operation, result.npc, result.follower = command.op, row, follower
        result.queued, result.applied = false, false
        return result
    end
    if operation == nil then
        return refused(string.format("script NPC movement has no operation '%s'", tostring(command.op)))
    end
    local name = command.op
    -- The decoded `follower` flag is what separates the two rows, because both name record 0: an NPC
    -- row's handler ADDS its row number to checkForFollower's answer, while the follower's handler
    -- loads C with $00 and branches to noFollower first.
    row = command.follower == true and 0 or command.npc
    if command.follower == true then
        -- scriptOpCodeFollowerStepForward ($1606) branches on `jr NZ, noFollower` before it loads C,
        -- and noFollower ($165F) is the fetch-the-next-instruction every opcode ends with.
        -- checkForFollower returning zero is a request the guest performs on nothing, and the script
        -- moves on -- the one movement outcome this owner reports rather than refuses.
        if follower == 0 then
            return { ok = true, operation = name, npc = 0, follower = 0, queued = true,
                applied = false, reason = "no_follower" }
        end
    elseif not is_byte(row) or row > 6 then
        -- NPC 1..7 are rows 0..6, and row 6 plus a mounted follower is record 7 -- the last of the
        -- guest's eight, so the guest's own arithmetic cannot run off the end. A larger row is not an
        -- opcode the guest dispatches at all.
        return refused("script NPC row must be the guest's NPC 1..7, or the follower row 0")
    end
    -- An NPC row's handler adds its row number to checkForFollower's answer, so a mounted follower
    -- shifts every NPC up one record ($125F and its six siblings). The follower's own handlers load C
    -- with $00 instead, so it is always record 0 -- which is where it lives while mounted, since it
    -- occupies object 7.
    local index = command.follower == true and 0 or (row + follower)
    if operation.kind == "delete" then return self:_delete(refused, name, index, row, follower) end
    if operation.kind == "place" then return self:_place(refused, command, index, row, follower) end
    return self:_queue_behavior(refused, name, operation, index, row, follower)
end

-- objectBehaviorMove ($4B8C-$4BB4). A record that already carries a queued action is moving, and the
-- guest then asks whether its object id is already in the moving list ($4B93). Already listed, it
-- returns with Z clear having stored nothing; not listed, it claims the first free slot and still
-- returns with Z clear ($4BA3-$4BA4). Either way the action byte the script asked for is DISCARDED and
-- scriptObjectBehaviorMove's `ret NZ` ($287E) leaves the script pointer where it was -- so the script
-- waits for the running move and only then issues its own, and an empty record ($FF, which is the
-- list's own free value) stalls on the same branch without ever running the object.
--
-- The idle branch is where the action byte is stored ($4BAA) and the object id claimed ($4BB3); it
-- returns from a matched search, so Z is set there and that is the path where the script advances.
function Movement:_queue_behavior(refused, name, operation, index, row, follower)
    local object_id, object_error = self:object_id_at(index)
    if object_error then return refused(object_error) end
    local listed = self:find_slot(object_id)
    if self:queued_action(index) ~= 0 or listed ~= nil then
        if listed == nil then
            local claimed = self:claim_slot(object_id)
            if claimed == nil then
                return refused(string.format("script NPC movement list is full: %s cannot move "
                    .. "object $%02x while it is already moving", name, object_id))
            end
            listed = claimed
        end
        return { ok = true, operation = name, action = operation.action, npc = row,
            follower = follower, runtime_record = index, object_id = object_id, queued = false,
            applied = false, reason = "already_moving", list_slot = listed }
    end
    local claimed = self:claim_slot(object_id)
    if claimed == nil then
        return refused(string.format("script NPC movement list is full: %s cannot queue object $%02x",
            name, object_id))
    end
    -- $4BAA writes the action byte at wNpcRuntimeData+4; the record's action state at +5 starts at
    -- zero, which is the phase the next frame's npcRunBehavior dispatch reads.
    self.queued[index], self.state[index], self.retired[index] = operation.action, 0, nil
    return { ok = true, operation = name, action = operation.action, npc = row,
        follower = follower, runtime_record = index, object_id = object_id, queued = true,
        applied = true, list_slot = claimed }
end

-- scriptNpcDelete ($12A4 for NPC 1) opens with checkForMovingObjects ($289B), which ORs all eight
-- moving-list bytes and returns non-zero for any that are set, so the delete waits until nothing at
-- all is moving; then destroyNPC ($2871) empties the record and getNextScriptInstruction runs, whether the
-- record held an object or not: nothing at $2874 looks at destroyNPC's answer.
--
-- The record is emptied here because this owner is the only writer of the guest's moving list, and an
-- object id left in it would keep a destroyed object walking. That is the outcome the guest reaches
-- one frame later through moveObjectDuringScript.
function Movement:_delete(refused, name, index, row, follower)
    if self:has_moving_objects() then
        return { ok = true, operation = name, npc = row, follower = follower,
            runtime_record = index, queued = false, applied = false, reason = "objects_moving" }
    end
    local object_id, object_error = self:object_id_at(index)
    if object_error then return refused(object_error) end
    if object_id == Movement.EMPTY_RECORD then
        return { ok = true, operation = name, npc = row, follower = follower,
            runtime_record = index, queued = true, applied = false, reason = "empty_record" }
    end
    if type(self.remove) == "function" then
        local removed = self.remove(assert(self:actor(index)))
        if not removed.ok then return refused(removed.error) end
    end
    self.queued[index], self.state[index], self.retired[index] = nil, nil, nil
    return { ok = true, operation = name, npc = row, follower = follower, runtime_record = index,
        object_id = object_id, queued = true, applied = true, deleted = true }
end

-- scriptNpcSetPosition ($123E): tile operands to the object's bytes, x*8+8 and y*8+16, once
-- checkForMovingObjects is clear; updateNpcPosition ($4AF9) keeps the direction.
function Movement:_place(refused, command, index, row, follower)
    local result = { ok = true, operation = command.op, npc = row, follower = follower, runtime_record = index }
    if self:has_moving_objects() then
        result.queued, result.applied, result.reason = false, false, "objects_moving"
        return result
    end
    local actor, actor_error = self:actor(index)
    if actor_error then return refused(actor_error) end
    if actor == nil then
        result.queued, result.applied, result.reason = true, false, "empty_record"
        return result
    end
    if type(self.place) ~= "function" then return refused("script NPC placement has no host") end
    local placed = self.place(actor, { x = (command.x * 8 + 8) % 0x100, y = (command.y * 8 + 16) % 0x100 })
    if not placed.ok then return refused(placed.error) end
    result.queued, result.applied = true, true
    return result
end

-- moveObjectsDuringScript ($4B4F): one frame of every listed object. A listed object whose record
-- still carries a queued action runs npcRunBehavior ($404A) once, and its slot is freed on the frame
-- after the action reports completion: npcRunBehavior clears the record's action byte on the retiring
-- tick ($40F3), and moveObjectDuringScript reads it back at $4B39 to release the slot.
function Movement:tick()
    local frame = { ok = true, moved = 0, retired = 0, dispatched = {} }
    for slot = 1, Movement.SLOT_LIMIT do
        local object_id = self.moving[slot]
        if object_id ~= 0 then
            local step = self:_pump(slot, object_id)
            if not step.ok then return step end
            if step.released then
                frame.retired = frame.retired + 1
            else
                frame.moved = frame.moved + 1
            end
            frame.dispatched[#frame.dispatched + 1] = step
        end
    end
    return frame
end

function Movement:_pump(slot, object_id)
    local index = self:index_of_object(object_id)
    if index == nil then
        self.moving[slot] = 0
        return { ok = true, released = true, reason = "no_runtime_record" }
    end
    local action = self:queued_action(index)
    if action == 0 or self.retired[index] then
        self.queued[index], self.state[index], self.retired[index] = nil, nil, nil
        self.moving[slot] = 0
        return { ok = true, released = true, runtime_record = index, object_id = object_id }
    end
    local actor, actor_error = self:actor(index)
    if actor_error then return failure(actor_error) end
    if actor == nil then
        self.queued[index], self.moving[slot] = nil, 0
        return { ok = true, released = true, reason = "empty_record", runtime_record = index }
    end
    local entry = actor.entry
    local direction = entry.direction
    if not is_byte(direction) or direction < 1 or direction > 0x0F then
        return failure(string.format("script NPC runtime record %d has no FFA direction mask", index))
    end
    local source = self.source_projection(entry.position)
    if type(source) ~= "table" or not is_byte(source.x) or not is_byte(source.y) then
        return failure(string.format("script NPC runtime record %d has no source-pixel position", index))
    end
    if actor.step_pose then
        local stepped = actor:step_pose(action, source)
        if not stepped.ok then return failure(stepped.error) end
    end
    local result = NpcAction.dispatch(action, direction, self.state[index] or 0, entry.position,
        function(from, destination) return self.floor_query(from, destination) end,
        { actor_source = source, object_speed = entry.object_speed,
            collision_flags = entry.collision_flags, action_counter = entry.action_counter,
            movement_speed = entry.movement_speed,
            default_movement_speed = entry.default_movement_speed })
    if not result.ok then
        return failure(string.format("script NPC runtime record %d could not run queued action $%02x: %s",
            index, action, result.error))
    end
    local applied = self:_apply(entry, actor, result)
    if not applied.ok then return applied end
    -- $40EF-$40F2: the action's return value becomes the record's next action byte and a zero retires
    -- the action, which is what clears the queued byte at $40F3 and frees this list entry next frame.
    local action_result = result.action_result
    local retiring = result.complete == true
        and (action_result == nil or action_result == 0)
    self.state[index] = retiring and 0 or (action_result or 0)
    self.retired[index] = retiring
    return { ok = true, runtime_record = index, object_id = object_id, action = action,
        action_result = action_result, retiring = retiring, movement = result.movement,
        direction = result.direction, position = result.position }
end

-- The same writes love/game/npc_actor.lua performs after its own dispatch, so an NPC a script moved
-- and an NPC its own behaviour moved are left in the same state: the direction byte the step owners
-- emit, the position and pose, the mutable speed, the action counter and the cadence byte.
function Movement:_apply(entry, actor, result)
    if result.object_direction_byte ~= nil and not result.preserve_object_direction then
        entry.object_direction_byte = result.object_direction_byte
    end
    if result.position ~= nil then
        entry.position = result.position
        entry.jump_height = NpcObjectJumpHandler.height_after(entry.jump_height, result)
        entry.y = result.position.y
        if type(actor.refresh_pose) == "function" then
            local refreshed = actor:refresh_pose(result.direction)
            if not refreshed.ok then
                return failure(string.format("script NPC movement could not refresh the pose: %s",
                    refreshed.error))
            end
        end
    end
    if result.restore_collision_flags and type(actor.land) == "function" then actor:land() end
    if result.direction ~= nil then entry.direction = result.direction end
    if result.movement_speed ~= nil then entry.movement_speed = result.movement_speed end
    if result.action_counter ~= nil then entry.action_counter = result.action_counter end
    if result.behavior_delay ~= nil then entry.behavior_delay = result.behavior_delay end
    return { ok = true }
end

return Movement
