extends SceneTree

const AttackRuntime = preload("res://godot/game/native_player_attack_runtime.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const NpcActor = preload("res://godot/game/native_npc_actor.gd")
const SpellDispatch = preload("res://godot/game/spell_attack_dispatch.gd")

class TestPlayer extends RefCounted:
	var position := Vector3.ZERO
	var facing := 0
	var last_input: RefCounted = InputFrame.new()

class TestRoster extends RefCounted:
	var records: Array[Dictionary]

	func _init(target: RefCounted) -> void:
		var table := PackedByteArray()
		table.resize(RandomState.TABLE_SIZE)
		var actor := NpcActor.create(target, Vector3.ZERO, 1,
			func(_from: Vector3, to: Vector3): return to.y,
			RandomState.new(table, 0, 0x80), -1, PackedByteArray(), {}, 0x20)
		records = [{"target": target, "actor": actor.actor}]

	func target_index(object_id: int) -> int:
		return 0 if object_id == 7 else -1

class PreparedSpell extends RefCounted:
	func cast_equipped_spell(_stats: Dictionary, _targets: Array) -> Dictionary:
		return {"ok": true, "attack_spell": true, "spell_id": 7,
			"will_used": 0, "attack_elements": 0x20, "magic_power": 12}

var _checks := 0
var _failures := 0
var _fire_targets: Array[Dictionary] = []

func _init() -> void:
	_test_damage_is_queued_before_terminal_animation()
	_test_elemental_immunity_skips_random_damage_roll()
	_test_non_fire_offensive_spell_uses_shared_magic_hit()
	_test_spell_launch_publishes_placement()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_damage_is_queued_before_terminal_animation() -> void:
	var target: RefCounted = _target(3, 0)
	var runtime := _runtime(target)
	runtime.last_hit_target = 9
	var started: Dictionary = runtime.start_spell(5, 0x1c, _frames(), TestPlayer.new(),
		{"will_used": 0, "attack_elements": 0x02, "magic_power": 12})
	_check(started.ok and runtime.last_hit_target == -1,
		"Fire runtime starts from the equipped spell inputs with no stale first-hit target: %s" % String(started.get("error", "")))
	if not started.ok:
		return
	var random := _random()
	var target_snapshot := _fire_targets[0]
	var targets: Array[Dictionary] = [target_snapshot]
	var hit: Dictionary = runtime.resolve_hit(started.probes[0], targets, TestRoster.new(target),
		{"weapon_bonus_elements": 0, "main_game_state": 0}, random)
	var terminal_slots: Array[Dictionary] = runtime.attack_objects.active_slots()
	_check(hit.ok and hit.hit and hit.fire and runtime.last_hit_damage == 9 and
		target.pending_damage == 0x8009 and target_snapshot.pending_damage == 0x8009 and
		random.state0 == 1 and terminal_slots.size() == 1 and terminal_slots[0].function_state == 7,
		"Fire contact queues magic damage, consumes one random byte, and starts the target-relative terminal state")

func _test_elemental_immunity_skips_random_damage_roll() -> void:
	var target: RefCounted = _target(3, 0x02)
	var runtime := _runtime(target)
	var started: Dictionary = runtime.start_spell(5, 0x1c, _frames(), TestPlayer.new(),
		{"will_used": 0, "attack_elements": 0x02, "magic_power": 12})
	_check(started.ok, "immune Fire fixture starts the native spell runtime: %s" % String(started.get("error", "")))
	if not started.ok:
		return
	var random := _random()
	var target_snapshot := _fire_targets[0]
	var targets: Array[Dictionary] = [target_snapshot]
	var hit: Dictionary = runtime.resolve_hit(started.probes[0], targets, TestRoster.new(target),
		{"weapon_bonus_elements": 0, "main_game_state": 0}, random)
	_check(hit.ok and hit.hit and hit.fire and runtime.last_hit_damage == 0 and target.pending_damage == 0 and
		target_snapshot.pending_damage == 0 and runtime.last_random_byte == -1 and random.state0 == 0 and
		runtime.attack_objects.active_slots().size() == 1 and runtime.attack_objects.active_slots()[0].function_state == 7,
		"elementally immune Fire still enters state 7 but clears deferred damage without consuming RNG")

func _test_non_fire_offensive_spell_uses_shared_magic_hit() -> void:
	var target: RefCounted = _target(3, 0)
	var runtime := _runtime(target)
	var started: Dictionary = runtime.start_spell(7, 0x1e, _frames(), TestPlayer.new(),
		{"will_used": 0, "attack_elements": 0x20, "magic_power": 12})
	_check(started.ok, "non-Fire offensive spell starts its decoded attack frame: %s" %
		String(started.get("error", "")))
	if not started.ok:
		return
	var random := _random()
	var target_snapshot := _fire_targets[0]
	var targets: Array[Dictionary] = [target_snapshot]
	var hit: Dictionary = runtime.resolve_hit(started.probes[0], targets,
		TestRoster.new(target), {"weapon_bonus_elements": 0, "main_game_state": 0}, random)
	_check(hit.ok and hit.hit and not hit.has("fire") and runtime.last_hit_damage == 9 and
			target.pending_damage == 0x8009 and runtime.attack_objects.active_slots().size() == 1 and
			runtime.attack_objects.active_slots()[0].function_state == 1,
		"non-Fire offensive spell queues shared magic damage without Fire terminal state")

func _runtime(target: RefCounted) -> RefCounted:
	_fire_targets = [{"object_id": 7, "position": Vector3.ZERO, "runtime_position": Vector2i.ZERO,
		"collision_flags": 0x20, "direction": 0x01, "active": true, "current_hp": target.current_hp}]
	var runtime: RefCounted = AttackRuntime.new()
	runtime.configure_attack_object_seams(Callable(self, "_project"), Callable(self, "_allow_tile_collision"),
		{}, Callable(self, "_query_fire_targets"))
	return runtime

func _test_spell_launch_publishes_placement() -> void:
	var target := _target(3, 0)
	var runtime := _runtime(target)
	var roster := TestRoster.new(target)
	var random := _random()
	var frames := _frames()
	frames[0x1e].speed_ticks = 4
	var calls: Array[Dictionary] = []
	var resolve := func(probe: Dictionary):
		calls.append(runtime.resolve_hit(probe, _fire_targets, roster,
			{"weapon_bonus_elements": 0}, random))
	var result := SpellDispatch.dispatch_spell(PreparedSpell.new(), runtime, {7: 0x1e},
		frames, TestPlayer.new(), {}, [target], resolve)
	_check(result.ok and result.attack_started and calls.size() == 1 and calls[0].ok and
		target.pending_damage == 0x8009 and target.damage_timer == 60,
		"equipped offensive launch publishes its collision before any continuation tick")
	var waiting: Dictionary = runtime.tick(frames, TestPlayer.new(),
		func(_from: Vector3, to: Vector3): return to.y)
	_check(waiting.ok and waiting.collision_probes.is_empty() and waiting.probes.size() == 1,
		"the retained spell graphic does not create another collision on its timer-wait frame")

func _target(magic_defense: int, immunity_mask: int) -> RefCounted:
	var stats := PackedByteArray()
	stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
	stats[TargetState.STATS_MAGICAL_DEFENSE_OFFSET] = magic_defense
	stats[TargetState.STATS_IMMUNITY_MASK_OFFSET] = immunity_mask
	return TargetState.from_native_values(0, 7, 20, 1, 1, 0, 0x59FE, 0x6000, stats).state

func _frames() -> Dictionary:
	var programs: Array[Dictionary] = []
	for _stream in 16:
		programs.append(_program(0x50))
	return {
		0x1c: {"ok": true, "object_id": 5, "speed_ticks": 1, "collision_flags": 0x58,
			"range_pixels": 16, "programs": programs},
		0x1e: {"ok": true, "object_id": 5, "speed_ticks": 1, "collision_flags": 0x58,
			"range_pixels": 16, "programs": programs},
		0x2c: {"ok": true, "object_id": 6, "speed_ticks": 1, "collision_flags": 0x50,
			"range_pixels": 16, "programs": programs},
	}

func _program(control: int) -> Dictionary:
	return {"ok": true, "sprite_offset": 1, "terminator_offset": 1,
		"records": [{"control": control, "sprite_selector": 1, "source_y_offset": 0, "source_x_offset": 0}]}

func _random() -> RefCounted:
	var table := PackedByteArray()
	table.resize(RandomState.TABLE_SIZE)
	return RandomState.new(table, 0, 0x80)

func _project(position: Vector3) -> Vector2i:
	return Vector2i(roundi(position.x * 16.0), roundi(position.z * 16.0))

func _allow_tile_collision(_flags: int, _position: Vector2i, _anchor: Vector3) -> Dictionary:
	return {"ok": true, "allowed": true}

func _query_fire_targets() -> Array[Dictionary]:
	return _fire_targets

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
