class_name FfaNativeNpcActor
extends RefCounted

const RabiteBehavior = preload("res://godot/game/rabite_behavior.gd")
const NpcBehavior = preload("res://godot/game/npc_behavior.gd")
const NpcActionDispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const NpcObjectJump = preload("res://godot/game/npc_object_jump.gd")
const NpcObjectJumpHandler = preload("res://godot/game/npc_object_jump_handler.gd")
const NpcCollisionAdapter = preload("res://godot/game/npc_collision_adapter.gd")
const NpcCadencedMotion = preload("res://godot/game/npc_cadenced_motion.gd")
const NpcMeleeMotion = preload("res://godot/game/npc_melee_motion.gd")
const ShieldContactReaction = preload("res://godot/game/player_shield_contact_reaction.gd")
const DamageReaction = preload("res://godot/game/npc_damage_reaction.gd")
const RoomCollision = preload("res://godot/game/room_object_collision.gd")
const CollisionDirection = preload("res://godot/game/object_collision_direction.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

const DIRECTION_EAST: int = NpcActionDispatcher.DIRECTION_EAST
const DIRECTION_WEST: int = NpcActionDispatcher.DIRECTION_WEST
const DIRECTION_NORTH: int = NpcActionDispatcher.DIRECTION_NORTH
const DIRECTION_SOUTH: int = NpcActionDispatcher.DIRECTION_SOUTH

## Native owner for one authored NPC instance.  The target state owns WRAM-shaped HP, damage,
## and timing fields; this actor owns source position, direction, selected behavior, and the
## action state.  Unsupported action paths remain stopped and reported rather than guessed.

var target_state: RefCounted
var position: Vector3
var direction: int = NpcActionDispatcher.DIRECTION_SOUTH
var selected_behavior_index: int = 0
var current_action: int = -1
var action_phase: int = 0
var active: bool = true
var blocked_on_opaque_action: bool = false
var last_result: Dictionary = {}
var projectile_type: int = -1
## spawnNPC $42d8 passes two to createObject; this is not the NPC stats cadence byte.
var object_speed: int:
	get:
		return _object_speed
var presentation_position: Vector3
var presentation_pose_row: int = 0
var coordinate_high_bits_toggled: bool = false

var runtime_collision_flags: int:
	get:
		return _runtime_collision_flags

var runtime_direction_byte: int:
	get:
		return _runtime_direction_byte

var runtime_object_direction: int:
	get:
		return _object_direction_byte

var _floor_query: Callable
var _random_state: RefCounted
var _npc_source: Vector2i = Vector2i.ZERO
var _player_source: Vector2i = Vector2i.ZERO
var _behavior_bytes := PackedByteArray()
var _behavior_table: Dictionary = {}
var _collision_flags: int = 0
var _runtime_collision_flags: int = 0
var _runtime_direction_byte: int = 0
var _object_direction_byte: int = DIRECTION_SOUTH
var _object_speed: int = 2
var _pose_selector_bytes := PackedByteArray()

static func create(target: RefCounted, start_position: Vector3, start_direction: int,
		floor_query: Callable, random_state: RefCounted, start_projectile_type: int = -1,
		start_behavior_bytes: PackedByteArray = PackedByteArray(), start_behavior_table: Dictionary = {},
		start_collision_flags: int = 0,
		start_pose_selector_bytes: PackedByteArray = PackedByteArray(), start_object_speed: int = 2) -> Dictionary:
	if target == null or not target.has_method("tick_behavior_timer") or \
		not target.has_method("queue_damage") or not target.has_method("apply_pending_damage"):
		return _failure("native NPC actor requires a valid target state")
	if not target.is_valid:
		return _failure("native NPC actor cannot use an invalid target state")
	if start_direction < 1 or start_direction > 0x0F:
		return _failure("native NPC actor direction is not an FFA direction mask")
	if not floor_query.is_valid():
		return _failure("native NPC actor requires the authored floor query")
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("native NPC actor requires the native FFA random owner")
	if not start_position.is_finite():
		return _failure("native NPC actor position must be finite")
	if start_collision_flags < 0 or start_collision_flags > 0xFF:
		return _failure("native NPC actor collision flags must be an unsigned byte")
	if start_object_speed < 0 or start_object_speed > 255:
		return _failure("native NPC actor object speed must be an unsigned byte")
	if not start_pose_selector_bytes.is_empty() and start_pose_selector_bytes.size() != 6:
		return _failure("native NPC actor pose-selector table must contain six NPC_DATA bytes")
	var actor := new()
	actor.target_state = target
	actor.position = start_position
	actor.presentation_position = start_position
	actor.direction = start_direction
	actor._object_direction_byte = start_direction
	actor._object_speed = start_object_speed
	actor._floor_query = floor_query
	actor._random_state = random_state
	actor.projectile_type = start_projectile_type
	actor._collision_flags = start_collision_flags
	actor._runtime_collision_flags = start_collision_flags
	actor._pose_selector_bytes = start_pose_selector_bytes
	if not start_behavior_bytes.is_empty():
		if start_behavior_bytes.size() != 4 or start_behavior_table.is_empty():
			return _failure("native NPC actor requires four selector bytes and a decoded behavior table")
		actor._behavior_bytes = start_behavior_bytes
		actor._behavior_table = start_behavior_table
	return {"ok": true, "actor": actor}

## Apply the complete post-decision contact-shield reaction. The source mutates the target timers
## and collision class before trying pushObject; the authored floor owner supplies that push's
## shipping collision verdict, while the pure reaction owner supplies every resulting byte.
func apply_shield_contact_reaction(player_direction: int, player_object_direction: int) -> Dictionary:
	if player_direction not in ShieldContactReaction.CARDINAL_DIRECTIONS:
		return _failure("native shield contact reaction requires one cardinal player direction")
	var direction_vector := _direction_vector(player_direction)
	var destination := position + Vector3(float(direction_vector.x), 0.0,
		float(direction_vector.y)) * float(target_state.movement_speed) * VoxelScale.VOXEL_SIZE
	var destination_floor: Variant = _floor_query.call(position, destination)
	var push_succeeds := destination_floor != null
	var reaction := ShieldContactReaction.resolve(player_direction, player_object_direction,
		_object_direction_byte, _runtime_collision_flags, target_state.movement_speed, push_succeeds)
	if not reaction.ok:
		return reaction
	if not target_state.set_behavior_delay(int(reaction.behavior_delay)):
		return _failure("native shield contact behavior delay failed: %s" % target_state.validation_error)
	if not target_state.set_damage_timer(int(reaction.damage_timer)):
		return _failure("native shield contact damage timer failed: %s" % target_state.validation_error)
	_runtime_collision_flags = int(reaction.target_collision_flags)
	if push_succeeds:
		position = Vector3(destination.x, float(destination_floor), destination.z)
		direction = player_direction
		_object_direction_byte = int(reaction.target_direction)
	last_result = {"ok": true, "phase": "shield_contact_reaction", "shield_contact": reaction}
	return reaction

## Runtime +4 is the active action code, not the random behavior-table index retained for
## diagnostics. The pure reaction uses the source name current_behavior for that action byte.
func reaction_state() -> Dictionary:
	return {"collision_flags": _runtime_collision_flags, "default_collision_flags": _collision_flags,
		"current_behavior": 0 if current_action == -1 else current_action, "action_phase": action_phase,
		"movement_speed": target_state.movement_speed, "saved_speed": target_state.saved_speed,
		"damage_timer": target_state.damage_timer, "direction": _object_direction_byte,
		"pending_damage": target_state.pending_damage}

func begin_damage_reaction(collision_direction: int, source_pixels: Vector2i) -> Dictionary:
	var snapped := _snapped_damage_position(source_pixels)
	if not snapped.ok:
		return snapped
	var reaction := DamageReaction.begin(reaction_state(), collision_direction)
	if not reaction.ok:
		return reaction
	return _commit_damage_entry(reaction, snapped)

## The source snaps first and only then resolves direction toward the attacking object. Supplying
## the earlier broad-phase direction would misclassify near-diagonal contacts after snapping.
func begin_attack_damage_reaction(attack_position: Vector3, source_pixels: Vector2i) -> Dictionary:
	if not attack_position.is_finite():
		return _failure("native NPC damage source position must be finite")
	var snapped := _snapped_damage_position(source_pixels)
	if not snapped.ok:
		return snapped
	var collision_direction := _object_direction_byte
	if current_action < 0x20:
		collision_direction = CollisionDirection.between(snapped.position, attack_position,
			_object_direction_byte & 0x0F)
		if collision_direction == 0:
			return _failure("native NPC damage collision direction cannot be resolved")
	var reaction := DamageReaction.begin(reaction_state(), collision_direction)
	if not reaction.ok:
		return reaction
	return _commit_damage_entry(reaction, snapped)

## This is the production pre-action phase of npcRunBehavior. It consumes exactly one behavior
## delay tick; callers must not advance the target's timer separately before calling it.
func advance_damage_recovery() -> Dictionary:
	if not active:
		return {"ok": true, "due": false, "phase": "inactive"}
	var due: bool = target_state.behavior_delay == 1
	var reaction := DamageReaction.tick(reaction_state()) if due else {}
	if due and not reaction.ok:
		return reaction
	var timer: Dictionary = target_state.tick_behavior_timer()
	if not timer.ok:
		return _failure("native NPC timer failed: %s" % timer.error)
	var result := {"ok": true, "due": due, "phase": "ready" if due else "waiting", "timer": timer}
	if not due:
		return result
	var applied := _apply_damage_reaction_state(reaction.state)
	if not applied.ok:
		return applied
	result["damage_reaction"] = reaction
	if reaction.apply_pending_damage:
		var damage: Dictionary = target_state.apply_pending_damage()
		if not damage.ok:
			return damage
		result["damage_application"] = damage
		if damage.killed:
			active = false
			current_action = -1
			selected_behavior_index = 0
			action_phase = 0
			result.phase = "dead"
	return result

## Run one native NPC logic tick after the target's behavior delay expires. The world owner passes
## authoritative room-local source coordinates; this actor applies its private modulo-256 toggle so
## presentation crossing an authored room boundary cannot corrupt the runtime bytes.
func tick(npc_source: Vector2i, player_source: Vector2i, player_hp: int,
		selector_path_ready: bool = true, status_effects: RefCounted = null) -> Dictionary:
	if not active:
		return {"ok": true, "phase": "inactive"}
	if npc_source.x < 0 or npc_source.x > 0xFF or npc_source.y < 0 or npc_source.y > 0xFF:
		return _failure("native NPC authored source coordinates must be unsigned bytes")
	_npc_source = runtime_source_pixels(npc_source)
	_player_source = player_source
	last_result = advance_damage_recovery()
	if not last_result.ok or not active or not last_result.due:
		return last_result
	var pose_result := _consume_pose_override()
	if not pose_result.ok:
		return pose_result
	if blocked_on_opaque_action:
		last_result["phase"] = "opaque_action_boundary"
		return last_result

	if current_action >= 0:
		return _dispatch_current_action()
	var random_result: Dictionary = _random_state.next_byte()
	if not random_result.ok:
		return _failure("native NPC behavior random failed: %s" % random_result.error)
	var behavior_input := {
		"delay_ticks": 1,
		"movement_speed": target_state.movement_speed,
		"current_behavior": 0,
		"random_byte": int(random_result.value),
		"selector_path_ready": selector_path_ready,
		"npc_x": npc_source.x,
		"npc_y": npc_source.y,
		"player_x": player_source.x,
		"player_y": player_source.y,
		"player_hp": player_hp,
		"npc_hp": target_state.current_hp,
	}
	var behavior_result: Dictionary
	if _behavior_bytes.is_empty():
		behavior_result = RabiteBehavior.tick(behavior_input)
	else:
		behavior_result = NpcBehavior.tick(behavior_input, _behavior_bytes, _behavior_table)
	if not behavior_result.ok:
		return _failure("native NPC behavior selection failed: %s" % behavior_result.error)
	last_result["behavior"] = behavior_result
	if behavior_result.phase != "behavior_candidate":
		last_result["phase"] = behavior_result.phase
		return last_result
	var selected_action := int(behavior_result.candidate_action)
	if status_effects != null:
		if not status_effects.has_method("resolve_action"):
			return _failure("native NPC actor received an invalid status-effect owner")
		var status_gate: Dictionary = status_effects.resolve_action(target_state, selected_action)
		if not status_gate.ok:
			return _failure("native NPC status gate failed: %s" % status_gate.error)
		if bool(status_gate.suppressed):
			last_result["status_suppression"] = status_gate
			selected_action = 0
	selected_behavior_index = int(behavior_result.behavior_index)
	current_action = selected_action
	action_phase = 0
	return _dispatch_current_action()

func _dispatch_current_action() -> Dictionary:
	var action_result: Dictionary
	if NpcCadencedMotion.is_action(current_action):
		action_result = NpcCadencedMotion.dispatch(current_action, action_phase,
			target_state.action_counter, target_state.movement_speed, _runtime_collision_flags,
			direction, position, _npc_source, _floor_query)
	elif NpcMeleeMotion.is_action(current_action):
		action_result = NpcMeleeMotion.dispatch(current_action, action_phase,
			_runtime_collision_flags, direction, position, _npc_source, _floor_query)
	elif NpcCollisionAdapter.is_alternate_action(current_action):
		action_result = NpcCollisionAdapter.dispatch_alternate(current_action, action_phase,
			_runtime_collision_flags, position, _npc_source, direction, _floor_query)
	elif NpcObjectJumpHandler.is_handler_action(current_action):
		action_result = NpcObjectJumpHandler.dispatch(current_action, action_phase, direction, position,
			_floor_query)
	elif NpcObjectJump.is_object_jump_action(current_action):
		action_result = NpcObjectJump.dispatch(current_action, action_phase, direction, position, _floor_query)
	else:
		action_result = NpcActionDispatcher.dispatch(current_action, direction, action_phase,
			position, _floor_query, {"actor_source": _npc_source, "player_source": _player_source,
				"object_speed": _object_speed, "collision_flags": _runtime_collision_flags,
				"movement_speed": target_state.movement_speed,
				"default_movement_speed": target_state.default_movement_speed, "projectile_type": projectile_type})
	last_result["action"] = action_result
	if action_result.has("tile_collision"):
		last_result["tile_collision"] = action_result.tile_collision
	if action_result.get("collision_preflight", null) != null:
		last_result["collision_preflight"] = action_result.collision_preflight
	if not action_result.ok:
		blocked_on_opaque_action = true
		last_result["phase"] = "opaque_action_boundary"
		last_result["opaque_action"] = current_action
		return last_result
	position = action_result.position
	direction = int(action_result.direction)
	if not action_result.get("preserve_object_direction", false):
		_object_direction_byte = int(action_result.get("object_direction_byte", direction))
	if action_result.has("collision_preflight") and bool(action_result.collision_preflight.allowed):
		_runtime_collision_flags &= 0xF0
		_runtime_direction_byte = int(action_result.collision_preflight.runtime_direction_byte)
	# $554c is explicitly reached by profile terminals, not ordinary action completion.
	if action_result.get("restore_collision_flags", false):
		_runtime_collision_flags = _collision_flags
	if action_result.get("movement_speed", null) != null:
		target_state.set_movement_speed(int(action_result.movement_speed))
	if action_result.get("behavior_delay", null) != null:
		target_state.set_behavior_delay(int(action_result.behavior_delay))
	if action_result.get("pending_pose_selector", null) != null:
		if not target_state.set_pending_pose_selector(int(action_result.pending_pose_selector)):
			return _failure("native NPC action produced an invalid pending pose selector")
	if action_result.get("action_counter", null) != null:
		if not target_state.set_action_counter(int(action_result.action_counter)):
			return _failure("native NPC action produced an invalid cadence counter")
	var toggle_count := int(action_result.get("coordinate_toggle_count", 0))
	if (toggle_count & 1) != 0:
		coordinate_high_bits_toggled = not coordinate_high_bits_toggled
	if action_result.complete:
		target_state.set_behavior_delay(1)
		selected_behavior_index = 0
		current_action = -1
		action_phase = 0
	else:
		action_phase = int(action_result.action_result)
	last_result["phase"] = "action"
	return last_result

## Convert the source's separate modulo-256 object-coordinate effect into a presentation
## position within the actor's current authored room. Gameplay position remains authoritative;
## adding $80 to each local byte flips its high bit without crossing room ownership.
func sync_presentation_source(source_pixels: Vector2i) -> Dictionary:
	if source_pixels.x < 0 or source_pixels.x > 0xFF or source_pixels.y < 0 or source_pixels.y > 0xFF:
		return _failure("native NPC presentation source coordinates must be unsigned bytes")
	if not coordinate_high_bits_toggled:
		presentation_position = position
		return {"ok": true, "position": presentation_position}
	var toggled := runtime_source_pixels(source_pixels)
	var delta := toggled - source_pixels
	presentation_position = position + Vector3(float(delta.x) / 16.0, 0.0,
		float(delta.y) / 16.0)
	return {"ok": true, "position": presentation_position, "source_pixels": toggled}

func runtime_source_pixels(authored_source: Vector2i) -> Vector2i:
	if not coordinate_high_bits_toggled:
		return authored_source
	return Vector2i((authored_source.x + 0x80) & 0xFF,
		(authored_source.y + 0x80) & 0xFF)

func _apply_damage_reaction_state(state: Dictionary) -> Dictionary:
	if not target_state.set_movement_speed(int(state.movement_speed)) or \
			not target_state.set_saved_speed(int(state.saved_speed)) or \
			not target_state.set_damage_timer(int(state.damage_timer)):
		return _failure("native NPC recovery target mutation failed: %s" % target_state.validation_error)
	_runtime_collision_flags = int(state.collision_flags)
	_object_direction_byte = int(state.direction)
	direction = _object_direction_byte & 0x0F
	var action := int(state.current_behavior)
	current_action = -1 if action == 0 else action
	action_phase = int(state.action_phase)
	if current_action == -1:
		selected_behavior_index = 0
		blocked_on_opaque_action = false
	return {"ok": true}

func _snapped_damage_position(source_pixels: Vector2i) -> Dictionary:
	var snapped := RoomCollision.snap_position_to_nearest_tile_8px(source_pixels)
	if not snapped.ok:
		return snapped
	var delta: Vector2i = snapped.position - source_pixels
	return {"ok": true, "source_pixels": snapped.position,
		"position": position + Vector3(float(delta.x), 0.0, float(delta.y)) * VoxelScale.VOXEL_SIZE}

func _commit_damage_entry(reaction: Dictionary, snapped: Dictionary) -> Dictionary:
	var applied := _apply_damage_reaction_state(reaction.state)
	if not applied.ok:
		return applied
	if reaction.snap_to_grid:
		position = snapped.position
		presentation_position = position
		_npc_source = snapped.source_pixels
	return reaction

static func _direction_vector(direction_value: int) -> Vector2i:
	match direction_value:
		DIRECTION_EAST:
			return Vector2i.RIGHT
		DIRECTION_WEST:
			return Vector2i.LEFT
		DIRECTION_NORTH:
			return Vector2i.UP
		_:
			return Vector2i.DOWN

func _consume_pose_override() -> Dictionary:
	var selector: int = target_state.consume_pending_pose_selector()
	if selector == 0xFF:
		return {"ok": true}
	if selector < 0 or selector >= _pose_selector_bytes.size():
		return _failure("NPC melee pose selector %d has no decoded NPC_DATA byte" % selector)
	var row := int(_pose_selector_bytes[selector])
	if row < 0 or row >= 3:
		return _failure("NPC_DATA melee pose row %d is outside the decoded metasprite table" % row)
	presentation_pose_row = row
	return {"ok": true, "selector": selector, "pose_row": row}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
