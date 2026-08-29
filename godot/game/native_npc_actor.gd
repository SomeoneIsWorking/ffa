class_name FfaNativeNpcActor
extends RefCounted

const RabiteBehavior = preload("res://godot/game/rabite_behavior.gd")
const NpcBehavior = preload("res://godot/game/npc_behavior.gd")
const NpcActionDispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const NpcObjectJump = preload("res://godot/game/npc_object_jump.gd")
const NpcObjectJumpHandler = preload("res://godot/game/npc_object_jump_handler.gd")
const NpcCollisionAdapter = preload("res://godot/game/npc_collision_adapter.gd")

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
var current_behavior: int = 0
var current_action: int = -1
var action_phase: int = 0
var active: bool = true
var blocked_on_opaque_action: bool = false
var last_result: Dictionary = {}
var projectile_type: int = -1

var _floor_query: Callable
var _random_state: RefCounted
var _npc_source: Vector2i = Vector2i.ZERO
var _player_source: Vector2i = Vector2i.ZERO
var _behavior_bytes := PackedByteArray()
var _behavior_table: Dictionary = {}
var _collision_flags: int = 0

static func create(target: RefCounted, start_position: Vector3, start_direction: int,
		floor_query: Callable, random_state: RefCounted, start_projectile_type: int = -1,
		start_behavior_bytes: PackedByteArray = PackedByteArray(), start_behavior_table: Dictionary = {},
		start_collision_flags: int = 0) -> Dictionary:
	if target == null or not target.has_method("tick_behavior_timer") or \
		not target.has_method("queue_damage") or not target.has_method("apply_pending_damage"):
		return _failure("native NPC actor requires a valid target state")
	if start_direction not in [NpcActionDispatcher.DIRECTION_EAST, NpcActionDispatcher.DIRECTION_WEST,
		NpcActionDispatcher.DIRECTION_NORTH, NpcActionDispatcher.DIRECTION_SOUTH]:
		return _failure("native NPC actor direction is not an FFA direction mask")
	if not floor_query.is_valid():
		return _failure("native NPC actor requires the authored floor query")
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("native NPC actor requires the native FFA random owner")
	if not start_position.is_finite():
		return _failure("native NPC actor position must be finite")
	if start_collision_flags < 0 or start_collision_flags > 0xFF:
		return _failure("native NPC actor collision flags must be an unsigned byte")
	var actor := new()
	actor.target_state = target
	actor.position = start_position
	actor.direction = start_direction
	actor._floor_query = floor_query
	actor._random_state = random_state
	actor.projectile_type = start_projectile_type
	actor._collision_flags = start_collision_flags
	if not start_behavior_bytes.is_empty():
		if start_behavior_bytes.size() != 4 or start_behavior_table.is_empty():
			return _failure("native NPC actor requires four selector bytes and a decoded behavior table")
		actor._behavior_bytes = start_behavior_bytes
		actor._behavior_table = start_behavior_table
	return {"ok": true, "actor": actor}

## Run one native NPC logic tick after the target's behavior delay expires. Source coordinates are
## passed in explicitly because their conversion from the hand-authored world belongs to the world
## owner, not this actor.
func tick(npc_source: Vector2i, player_source: Vector2i, player_hp: int,
		selector_path_ready: bool = true) -> Dictionary:
	if not active:
		return {"ok": true, "phase": "inactive"}
	_npc_source = npc_source
	_player_source = player_source
	var delay_before: int = target_state.behavior_delay
	var timer_result: Dictionary = target_state.tick_behavior_timer()
	if not timer_result.ok:
		return _failure("native NPC timer failed: %s" % timer_result.error)
	last_result = {"ok": true, "timer": timer_result}
	if timer_result.get("damage_applied", false):
		last_result["damage_application"] = timer_result
		if target_state.current_hp == 0:
			active = false
			return _finish("dead")
	if delay_before != 1:
		last_result["phase"] = "waiting"
		return last_result
	if blocked_on_opaque_action:
		last_result["phase"] = "opaque_action_boundary"
		return last_result

	if current_behavior != 0:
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
	current_behavior = int(behavior_result.behavior_index)
	current_action = int(behavior_result.candidate_action)
	action_phase = 0
	return _dispatch_current_action()

func _dispatch_current_action() -> Dictionary:
	var action_result: Dictionary
	if NpcCollisionAdapter.is_alternate_action(current_action):
		var preflight := NpcCollisionAdapter.preflight(current_action, _collision_flags, position, direction,
			_floor_query)
		last_result["collision_preflight"] = preflight
		var boundary_error := "alternate NPC movement remains outside the ported action boundary after $5499 preflight"
		last_result["action"] = {"ok": false, "error": boundary_error}
		blocked_on_opaque_action = true
		last_result["phase"] = "opaque_action_boundary"
		last_result["opaque_action"] = current_action
		return last_result
	elif NpcObjectJumpHandler.is_handler_action(current_action):
		action_result = NpcObjectJumpHandler.dispatch(current_action, action_phase, direction, position,
			_floor_query)
	elif NpcObjectJump.is_object_jump_action(current_action):
		action_result = NpcObjectJump.dispatch(current_action, action_phase, direction, position, _floor_query)
	else:
		action_result = NpcActionDispatcher.dispatch(current_action, direction, action_phase,
			position, _floor_query, {"actor_source": _npc_source, "player_source": _player_source,
				"movement_speed": target_state.movement_speed, "projectile_type": projectile_type})
	last_result["action"] = action_result
	if not action_result.ok:
		blocked_on_opaque_action = true
		last_result["phase"] = "opaque_action_boundary"
		last_result["opaque_action"] = current_action
		return last_result
	position = action_result.position
	direction = int(action_result.direction)
	if action_result.get("movement_speed", null) != null:
		target_state.set_movement_speed(int(action_result.movement_speed))
	if action_result.get("behavior_delay", null) != null:
		target_state.set_behavior_delay(int(action_result.behavior_delay))
	if action_result.complete:
		current_behavior = 0
		current_action = -1
		action_phase = 0
	else:
		action_phase = int(action_result.action_result)
	last_result["phase"] = "action"
	return last_result

func _finish(phase: String) -> Dictionary:
	last_result["ok"] = true
	last_result["phase"] = phase
	return last_result

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
