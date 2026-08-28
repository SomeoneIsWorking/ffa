extends SceneTree

const Actor = preload("res://godot/game/native_npc_actor.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_direct_action_actor()
	_test_opaque_action_boundary()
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
		actor.current_behavior == 0x10,
		"native actor selects and begins the direct Rabite step action")
	_check(is_equal_approx(actor.position.x, 1.0 / 16.0) and actor.action_phase == 1,
		"direct NPC step advances exactly one shared voxel and preserves its moving result")

func _test_opaque_action_boundary() -> void:
	var target := _target(1, 6, 50)
	var table := PackedByteArray()
	for _index in 256:
		table.append(0)
	var random := RandomState.new(table, 0, 0)
	var actor_result := Actor.create(target, Vector3.ZERO, Dispatcher.DIRECTION_EAST,
		Callable(self, "_floor_query"), random)
	if not actor_result.ok:
		_check(false, "opaque actor fixture initializes")
		return
	var actor: RefCounted = actor_result.actor
	var tick_result: Dictionary = actor.tick(Vector2i(0, 0), Vector2i(40, 40), 50)
	_check(tick_result.ok and tick_result.phase == "opaque_action_boundary" and
		actor.blocked_on_opaque_action and actor.current_action == 0x6C,
		"native actor reports the object-jump action boundary without inventing movement")
	_check(actor.position == Vector3.ZERO, "opaque NPC action leaves the actor position unchanged")

func _target(delay: int, speed: int, hp: int) -> RefCounted:
	var stats := PackedByteArray()
	stats.resize(14)
	var result := TargetState.from_native_values(0, 7, hp, delay, speed, 0, 0x5B24, 0x60F2, stats)
	return result.state

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
