extends SceneTree

const Actor = preload("res://godot/game/native_npc_actor.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const ObjectJump = preload("res://godot/game/npc_object_jump.gd")
const ObjectJumpHandler = preload("res://godot/game/npc_object_jump_handler.gd")
const NpcStatus = preload("res://godot/game/npc_status_effects.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_direct_action_actor()
	_test_speed_action_sequence()
	_test_status_suppression()
	_test_object_jump_actor()
	_test_alternate_action()
	_test_shield_contact_reaction()
	_test_damage_recovery()
	_test_unported_action_boundary()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_direct_action_actor() -> void:
	var target := _target(1, 6, 50)
	var table := PackedByteArray()
	for _index in 256:
		table.append(12)
	var random := RandomState.new(table, 0, 0)
	var actor_result := Actor.create(target, Vector3.ZERO, Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), random)
	_check(actor_result.ok, "native NPC actor accepts a valid target and authored floor query")
	if not actor_result.ok:
		return
	var actor: RefCounted = actor_result.actor
	var tick_result: Dictionary = actor.tick(Vector2i(0, 0), Vector2i(40, 40), 1)
	_check(tick_result.ok and tick_result.phase == "action" and actor.current_action == 0x04 and
		actor.selected_behavior_index == 0x10,
		"native actor selects and begins the direct Rabite step action")
	_check(is_equal_approx(actor.position.x, 2.0 / 16.0) and actor.action_phase == 1 and
		actor.object_speed == 2 and target.movement_speed == 6,
		"source-spawn object stride two remains independent of the NPC cadence six")

func _test_speed_action_sequence() -> void:
	for default_speed in [0, 1, 6, 255]:
		var stats := PackedByteArray()
		stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
		stats[TargetState.STATS_MOVEMENT_SPEED_OFFSET] = default_speed
		var target: RefCounted = TargetState.from_native_values(0, 7, 50, 1, 9, 0,
			0x5B24, 0x60F2, stats).state
		var table := PackedByteArray()
		table.resize(RandomState.TABLE_SIZE)
		var created := Actor.create(target, Vector3.ZERO, Dispatcher.DIRECTION_EAST,
			Callable(self, "_floor_query"), RandomState.new(table, 0, 0))
		_check(created.ok, "speed-action sequence fixture initializes")
		if not created.ok:
			continue
		var actor: RefCounted = created.actor
		for action in [0x0E, 0x0F]:
			actor.selected_behavior_index = 1
			actor.current_action = action
			var result: Dictionary = actor.tick(Vector2i.ZERO, Vector2i(40, 40), 1)
			_check(result.ok and actor.current_action == -1 and actor.selected_behavior_index == 0 and
				target.behavior_delay == 1 and actor.position == Vector3.ZERO,
				"speed action completes through the actor lifecycle without movement")
			_check(target.movement_speed == (4 if action == 0x0E else default_speed),
				"action $%02x applies speed from its own source (default %d)" % [action, default_speed])
		_check(target.tick_behavior_timer().ok and target.behavior_delay == default_speed,
			"next ready tick reloads the restored stat-record speed")

func _test_status_suppression() -> void:
	var target := _target(1, 6, 50)
	var table := PackedByteArray()
	for _index in 256:
		table.append(12)
	var random := RandomState.new(table, 0, 0)
	var actor_result := Actor.create(target, Vector3.ZERO, Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), random)
	var status: RefCounted = NpcStatus.new()
	var applied: Dictionary = status.apply(NpcStatus.STATUS_SLEEP, 0x80, 0x80, 0, [target])
	_check(actor_result.ok and applied.ok, "sleep-suppression actor fixture initializes")
	if not actor_result.ok or not applied.ok:
		return
	var actor: RefCounted = actor_result.actor
	var tick_result: Dictionary = actor.tick(Vector2i.ZERO, Vector2i(40, 40), 1, true, status)
	_check(tick_result.ok and tick_result.phase == "action" and
		tick_result.status_suppression.sleep and int(tick_result.status_suppression.action) == 0x04 and
		actor.position == Vector3.ZERO and actor.current_action == -1 and actor.selected_behavior_index == 0,
		"active Sleep replaces selected action $04 with FFA's completing action-zero path")

func _test_object_jump_actor() -> void:
	var target := _target(1, 6, 50)
	var table := PackedByteArray()
	for _index in 256:
		table.append(0)
	var random := RandomState.new(table, 0, 0)
	var actor_result := Actor.create(target, Vector3.ZERO, Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), random)
	_check(actor_result.ok, "native object-jump actor fixture initializes")
	if not actor_result.ok:
		return
	var actor: RefCounted = actor_result.actor
	var tick_result: Dictionary = actor.tick(Vector2i(0, 0), Vector2i(40, 40), 50)
	_check(tick_result.ok and tick_result.phase == "action" and actor.current_action == 0x6C,
		"native actor selects and begins FFA action $6c through objectJumpHandler")
	_check(is_equal_approx(actor.position.x, 1.0 / 16.0) and
		is_equal_approx(actor.position.z, -4.0 / 16.0) and actor.action_phase == 1 and
		tick_result.action.movement == "object_jump_handler",
		"objectJumpHandler applies the Rabite arc on the shared voxel lattice")
	var complete_result := ObjectJumpHandler.dispatch(0x6C, 24, Dispatcher.DIRECTION_EAST, actor.position,
		Callable(self, "_floor_query"))
	_check(complete_result.ok and complete_result.complete and complete_result.action_result == 0,
		"objectJumpHandler consumes its base profile terminal $80 marker")
	for action in range(ObjectJump.OBJECT_JUMP_FIRST, ObjectJump.OBJECT_JUMP_LAST + 1):
		_check_object_jump_action(action)
	for action in range(ObjectJump.CALL_ACTION_FIRST, ObjectJump.CALL_ACTION_LAST + 1):
		_check_object_jump_action(action)
	for action in range(ObjectJumpHandler.HANDLER_FIRST, ObjectJumpHandler.HANDLER_LAST + 1):
		var handler_profile_result := ObjectJumpHandler.dispatch(action, 0, Dispatcher.DIRECTION_EAST,
			Vector3.ZERO, Callable(self, "_floor_query"))
		_check(handler_profile_result.ok and handler_profile_result.movement == "object_jump_handler",
			"objectJumpHandler action $%02x selects its base and secondary profiles" % action)
	var handler_result := ObjectJumpHandler.dispatch(0x64, 0, Dispatcher.DIRECTION_EAST, Vector3.ZERO,
		Callable(self, "_floor_query"))
	_check(handler_result.ok and handler_result.movement == "object_jump_handler" and
		is_equal_approx(handler_result.position.x, 1.0 / 16.0) and
		is_equal_approx(handler_result.position.z, -4.0 / 16.0),
		"objectJumpHandler applies its secondary arc profile after orientation")
	var axis_result := ObjectJump.dispatch(0x20, 0, Dispatcher.DIRECTION_EAST, Vector3.ZERO,
		Callable(self, "_floor_query"))
	_check(axis_result.ok and axis_result.source_delta == Vector2i(2, 0) and
		axis_result.position == Vector3(2.0 / 16.0, 0.0, 0.0),
		"call_01_7647 treats the first raw profile byte as source X without swapping axes")

func _check_object_jump_action(action: int) -> void:
	var profile_result := ObjectJump.dispatch(action, 0, Dispatcher.DIRECTION_EAST, Vector3.ZERO,
		Callable(self, "_floor_query"))
	_check(profile_result.ok and profile_result.movement == "object_jump",
		"object-jump profile $%02x is wired to the common FFA wrapper" % action)

func _test_unported_action_boundary() -> void:
	var wrapper_gap := Dispatcher.dispatch(0x40, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO,
		Callable(self, "_floor_query"))
	_check(wrapper_gap.ok and wrapper_gap.complete and wrapper_gap.action_result == 0,
		"native dispatcher completes the disassembly's no-op action gap $40-$43")
	var target := _target(1, 6, 50)
	var random := RandomState.new(PackedByteArray([0]), 0, 0)
	var actor_result := Actor.create(target, Vector3.ZERO, Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), random)
	_check(actor_result.ok, "unported action actor fixture initializes")
	if not actor_result.ok:
		return
	var actor: RefCounted = actor_result.actor
	actor.selected_behavior_index = 1
	actor.current_action = 0x02
	var tick_result: Dictionary = actor.tick(Vector2i(0, 0), Vector2i(40, 40), 50)
	_check(tick_result.ok and tick_result.phase == "opaque_action_boundary" and
		actor.blocked_on_opaque_action and actor.current_action == 0x02,
		"native actor keeps unsupported projectile action behavior explicit")
	_check(actor.position == Vector3.ZERO, "unported NPC action leaves the actor position unchanged")
	actor.blocked_on_opaque_action = false
	actor.selected_behavior_index = 1
	actor.current_action = 0x1B
	_check(actor.target_state.set_behavior_delay(1), "action $1b fixture restores the ready behavior delay")
	var physics_idle_result: Dictionary = actor.tick(Vector2i.ZERO, Vector2i(40, 40), 50)
	_check(physics_idle_result.ok and physics_idle_result.phase == "action" and
		physics_idle_result.action.movement == "physics_idle" and actor.current_action == -1 and
		actor.target_state.behavior_delay == 1,
		"native actor ports action $1b delay refresh and zero-movement physics completion")
	var tail_noop := Dispatcher.dispatch(0x80, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO,
		Callable(self, "_floor_query"))
	_check(tail_noop.ok and tail_noop.complete, "native dispatcher completes FFA tail no-op actions")
	var live_high := Dispatcher.dispatch(0x90, Dispatcher.DIRECTION_EAST, 0, Vector3.ZERO,
		Callable(self, "_floor_query"))
	_check(not live_high.ok and "unported" in live_high.error,
		"native dispatcher does not collapse live FFA high actions into no-ops")

func _test_alternate_action() -> void:
	var target := _target(1, 6, 50)
	var random := RandomState.new(PackedByteArray([0]), 0, 0)
	var actor_result := Actor.create(target, Vector3(4.0, 3.0, 4.0), Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), random, -1, PackedByteArray(), {}, 0x01)
	_check(actor_result.ok, "alternate-action fixture accepts the decoded collision byte")
	if not actor_result.ok:
		return
	var actor: RefCounted = actor_result.actor
	actor.selected_behavior_index = 1
	actor.current_action = 0xC4
	var tick_result: Dictionary = actor.tick(Vector2i(64, 64), Vector2i(45, 40), 50)
	_check(tick_result.ok and tick_result.phase == "action" and not actor.blocked_on_opaque_action and
		tick_result.collision_preflight.allowed and tick_result.collision_preflight.probe_8px == Vector2i(9, 6),
		"native actor executes and records $5499 preflight before alternate movement")
	_check(actor.position == Vector3(5.0, 3.0, 4.0) and actor.action_phase == 1 and
		tick_result.action.profile_address == 0x7FAC,
		"native actor applies the exact $c4 one-step profile on the shared voxel lattice")
	_check(actor.target_state.set_behavior_delay(1), "alternate-action fixture restores the ready delay")
	var terminal_result: Dictionary = actor.tick(Vector2i(64, 64), Vector2i(45, 40), 50)
	_check(terminal_result.ok and terminal_result.phase == "action" and actor.current_action == -1 and
		actor.selected_behavior_index == 0 and actor.action_phase == 0 and
		terminal_result.action.movement == "profile_complete" and
		not terminal_result.has("collision_preflight"),
		"native actor consumes the profile terminal on the next action tick")
	var blocked_result := Actor.create(_target(1, 6, 50), Vector3(4.0, 3.0, 4.0),
		Dispatcher.DIRECTION_EAST, Callable(self, "_rejecting_floor_query"), random, -1,
		PackedByteArray(), {}, 0x01)
	_check(blocked_result.ok, "blocked alternate-action fixture initializes")
	if blocked_result.ok:
		var blocked_actor: RefCounted = blocked_result.actor
		blocked_actor.selected_behavior_index = 1
		blocked_actor.current_action = 0xC4
		var blocked_tick: Dictionary = blocked_actor.tick(Vector2i(64, 64), Vector2i(45, 40), 50)
		_check(blocked_tick.ok and blocked_tick.phase == "action" and
			blocked_tick.action.movement == "preflight_blocked" and
			blocked_actor.current_action == -1 and not blocked_actor.blocked_on_opaque_action and
			blocked_actor.position == Vector3(4.0, 3.0, 4.0),
			"native actor completes a blocked alternate action without moving")

func _test_shield_contact_reaction() -> void:
	var random := RandomState.new(PackedByteArray([0]), 0, 0)
	var pushed_result := Actor.create(_target(1, 6, 50), Vector3(4.0, 2.0, 4.0),
		Dispatcher.DIRECTION_WEST, Callable(self, "_floor_query"), random, -1,
		PackedByteArray(), {}, 0x91)
	_check(pushed_result.ok, "shield-contact actor fixture initializes")
	if pushed_result.ok:
		var pushed: RefCounted = pushed_result.actor
		var reaction: Dictionary = pushed.apply_shield_contact_reaction(Dispatcher.DIRECTION_EAST,
			Dispatcher.DIRECTION_EAST)
		_check(reaction.ok and reaction.push_succeeds and pushed.position == Vector3(4.375, 2.0, 4.0) and
			pushed.direction == Dispatcher.DIRECTION_EAST and pushed.runtime_object_direction == 0x91,
			"successful contact shield reaction pushes the actor by its six-pixel speed and records $91")
		_check(pushed.runtime_collision_flags == 0xB1 and pushed.target_state.behavior_delay == 1 and
			pushed.target_state.damage_timer == 1 and reaction.player_direction == 0x41,
			"successful contact shield reaction applies both timers, collision class, and player bit $40")
	var blocked_result := Actor.create(_target(9, 6, 50), Vector3(4.0, 2.0, 4.0),
		Dispatcher.DIRECTION_WEST, Callable(self, "_rejecting_floor_query"), random, -1,
		PackedByteArray(), {}, 0x91)
	_check(blocked_result.ok, "blocked shield-contact actor fixture initializes")
	if blocked_result.ok:
		var blocked: RefCounted = blocked_result.actor
		var reaction: Dictionary = blocked.apply_shield_contact_reaction(Dispatcher.DIRECTION_EAST,
			Dispatcher.DIRECTION_EAST)
		_check(reaction.ok and not reaction.push_succeeds and blocked.position == Vector3(4.0, 2.0, 4.0) and
			blocked.direction == Dispatcher.DIRECTION_WEST and blocked.runtime_object_direction == 0x02,
			"blocked contact shield push preserves target position and direction")
		_check(blocked.runtime_collision_flags == 0xB1 and blocked.target_state.behavior_delay == 1 and
			blocked.target_state.damage_timer == 1 and reaction.player_direction == 0x01,
			"blocked contact shield push still applies the source timers and collision class")

func _test_damage_recovery() -> void:
	var target := _target(1, 6, 50)
	var created := Actor.create(target, Vector3(4.0, 2.0, 4.0), Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), RandomState.new(PackedByteArray([0]), 0, 0), -1,
		PackedByteArray(), {}, 0x97)
	var actor: RefCounted = created.actor
	actor.selected_behavior_index = 0x20
	actor.current_action = 4
	actor.action_phase = 1
	_check(target.queue_damage(10), "damage-recovery fixture queues marked damage")
	var result: Dictionary = actor.begin_damage_reaction(5, Vector2i(67, 68))
	_check(result.ok and result.snap_to_grid and actor.position == Vector3(3.8125, 2.0, 4.25) and
		actor.runtime_object_direction == 5 and actor.runtime_collision_flags == 0x17 and
		actor.current_action == -1 and actor.selected_behavior_index == 0 and target.saved_speed == 6 and
		target.movement_speed == 1 and target.damage_timer == 60 and target.current_hp == 50,
		"hit entry uses actual action rather than table index, snaps source bytes, and defers HP")
	for _tick_index in 16:
		result = actor.advance_damage_recovery()
	_check(result.ok and result.due and actor.current_action == 5 and target.damage_timer == 44 and
		target.current_hp == 50 and target.pending_damage == 0x800A,
		"due recovery ticks select backward action but retain HP through exact threshold arrival")
	result = actor.advance_damage_recovery()
	_check(result.ok and result.damage_application.applied == 10 and target.current_hp == 40 and
		target.pending_damage == 0 and target.movement_speed == 6 and target.saved_speed == 0 and
		target.damage_timer == 43 and target.behavior_delay == 1 and actor.runtime_object_direction == 10,
		"threshold phase applies marked HP, restores speed, reverses mask, and retains captured delay")
	var recovery_ticks := 0
	while target.damage_timer != 0 and recovery_ticks < 100:
		result = actor.advance_damage_recovery()
		recovery_ticks += 1
	_check(result.ok and target.damage_timer == 0 and actor.runtime_collision_flags == 0x97 and
		target.current_hp == 40 and recovery_ticks > 1,
		"expiry restores original collision class without reapplying consumed damage")
	var before: Dictionary = actor.reaction_state()
	_check(not actor.begin_damage_reaction(1, Vector2i(-1, 0)).ok and actor.reaction_state() == before,
		"invalid snap source fails before reaction mutation")
	_check(target.set_behavior_delay(1) and target.set_damage_timer(44) and target.queue_damage(45),
		"lethal threshold fixture initializes")
	result = actor.advance_damage_recovery()
	_check(result.ok and result.phase == "dead" and not actor.active and actor.current_action == -1 and
		actor.action_phase == 0 and target.current_hp == 0,
		"lethal pending damage clears actual action and stops the native actor")
	var moving: RefCounted = Actor.create(_target(1, 6, 50), Vector3(4, 2, 4), Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), RandomState.new(PackedByteArray([0]), 0, 0), -1,
		PackedByteArray(), {}, 0x91).actor
	moving.current_action = 0xC4
	moving.selected_behavior_index = 1
	result = moving.begin_damage_reaction(2, Vector2i(64, 64))
	_check(result.ok and not result.snap_to_grid and moving.current_action == 0xC4 and
		moving.target_state.movement_speed == 6,
		"high actual action is retained even when its behavior-table index is small")
	result = moving.tick(Vector2i(64, 64), Vector2i(100, 100), 50)
	_check(result.ok and result.collision_preflight.allowed and moving.runtime_collision_flags == 0x10,
		"accepted action preflight preserves recovering live high bits")
	moving.target_state.set_behavior_delay(1)
	result = moving.tick(Vector2i(64, 64), Vector2i(100, 100), 50)
	_check(result.ok and moving.current_action == -1 and moving.runtime_collision_flags == 0x91 and
		moving.target_state.damage_timer > 0,
		"profile terminal explicitly restores complete NPC_DATA flags even during damage recovery")
	var ordinary: RefCounted = Actor.create(_target(1, 6, 50), Vector3(4, 0, 4), 1,
		Callable(self, "_floor_query"), RandomState.new(PackedByteArray([0]), 0, 0), -1,
		PackedByteArray(), {}, 0x91).actor
	ordinary.begin_damage_reaction(1, Vector2i(64, 64))
	for _step in 5:
		result = ordinary.tick(Vector2i(roundi(ordinary.position.x * 16), roundi(ordinary.position.z * 16)),
			Vector2i(100, 100), 50)
	_check(result.ok and ordinary.current_action == -1 and ordinary.runtime_collision_flags == 0x11 and
		ordinary.target_state.damage_timer == 55,
		"ordinary backward action completes naturally without restoring its recovering class")
	var shielded: RefCounted = Actor.create(_target(1, 6, 50), Vector3.ZERO, Dispatcher.DIRECTION_WEST,
		Callable(self, "_floor_query"), RandomState.new(PackedByteArray([0]), 0, 0), -1,
		PackedByteArray(), {}, 0x91).actor
	shielded.apply_shield_contact_reaction(1, 1)
	result = shielded.advance_damage_recovery()
	_check(result.ok and shielded.runtime_collision_flags == 0x91 and shielded.target_state.damage_timer == 0 and
		shielded.target_state.current_hp == 50,
		"existing one-tick shield reaction restores its original class without damage")
	var near_diagonal: RefCounted = Actor.create(_target(1, 6, 50), Vector3(67, 0, 68) / 16.0,
		Dispatcher.DIRECTION_EAST, Callable(self, "_floor_query"),
		RandomState.new(PackedByteArray([0]), 0, 0), -1, PackedByteArray(), {}, 0x91).actor
	result = near_diagonal.begin_attack_damage_reaction(Vector3(69, 0, 70) / 16.0, Vector2i(67, 68))
	_check(result.ok and near_diagonal.position == Vector3(64, 0, 72) / 16.0 and
		near_diagonal.runtime_object_direction == 1,
		"production damage entry resolves east from snapped target instead of presnap southeast")

func _target(delay: int, speed: int, hp: int) -> RefCounted:
	var stats := PackedByteArray()
	stats.resize(14)
	var result := TargetState.from_native_values(0, 7, hp, delay, speed, 0, 0x5B24, 0x60F2, stats)
	return result.state

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _rejecting_floor_query(_from: Vector3, _destination: Vector3) -> Variant:
	return null

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
