extends SceneTree

const Actor = preload("res://godot/game/native_npc_actor.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const Topology = preload("res://godot/world/authored_world_topology.gd")

var _allow_floor := true
var _output: FileAccess
var _topology: RefCounted = Topology.new()

func _init() -> void:
	var options := _parse_args(OS.get_cmdline_user_args())
	if not options.ok:
		_fail(options.error)
		return
	var loaded := _load_cases(options.guest)
	if not loaded.ok:
		_fail(loaded.error)
		return
	_output = FileAccess.open(options.out, FileAccess.WRITE)
	if _output == null:
		_fail("cannot write native NPC action trace %s" % options.out)
		return
	_write({"record": "metadata", "schema": "ffa.npc-action-oracle/v1",
		"producer": "godot-native-actor", "declared_cases": loaded.cases.size()})
	var ticks := 0
	for test_case: Dictionary in loaded.cases:
		var result := _run_case(test_case)
		if not result.ok:
			_fail("%s: %s" % [test_case.case_id, result.error])
			return
		ticks += int(result.ticks)
	_output.close()
	print("native NPC action oracle: %d cases, %d tick transitions" % [loaded.cases.size(), ticks])
	quit(0)

func _run_case(test_case: Dictionary) -> Dictionary:
	_allow_floor = test_case.collision == "allowed"
	var stats := PackedByteArray()
	stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
	stats[TargetState.STATS_MOVEMENT_SPEED_OFFSET] = int(test_case.default_movement_speed)
	var initial: Dictionary = test_case.initial
	var target_result := TargetState.from_native_values(0, 7, 20,
		int(initial.behavior_delay), int(initial.movement_speed), 0, 0, 0, stats, 0,
		int(initial.pending_pose_selector), int(initial.action_counter))
	if not target_result.ok:
		return target_result
	var random_table := PackedByteArray()
	random_table.resize(RandomState.TABLE_SIZE)
	var random := RandomState.new(random_table, 0, 1)
	var pose_bytes := PackedByteArray(test_case.pose_selector_bytes)
	var start_position := Vector3(float(test_case.source_x) / 16.0, 0.0,
		float(test_case.source_y) / 16.0)
	var actor_result := Actor.create(target_result.state, start_position, int(test_case.direction),
		Callable(self, "_floor_query"), random, -1, PackedByteArray(), {},
		int(test_case.collision_flags), pose_bytes)
	if not actor_result.ok:
		return actor_result
	var actor: RefCounted = actor_result.actor
	actor.current_behavior = 1
	actor.current_action = int(test_case.action)
	actor.action_phase = int(initial.phase)

	for tick_index in 1024:
		var before := _sample(actor)
		if not before.ok:
			return before
		var authored_source: Variant = _topology.source_pixel_position(actor.position)
		if authored_source == null:
			return {"ok": false, "error": "actor position left the source-pixel domain"}
		var tick_result: Dictionary = actor.tick(authored_source, Vector2i.ZERO, 19)
		if not tick_result.ok:
			return tick_result
		var after := _sample(actor)
		if not after.ok:
			return after
		var preflight_present := tick_result.has("collision_preflight")
		_write({"record": "tick", "case_id": test_case.case_id, "tick": tick_index,
			"collision_calls": 1 if preflight_present else 0,
			"preflight_present": preflight_present,
			"before": before.state, "after": after.state})
		if actor.current_action == -1:
			return {"ok": true, "ticks": tick_index + 1}
	return {"ok": false, "error": "native action did not complete within 1024 behavior ticks"}

func _sample(actor: RefCounted) -> Dictionary:
	var authored_source: Variant = _topology.source_pixel_position(actor.position)
	if authored_source == null:
		return {"ok": false, "error": "cannot project native actor position to source pixels"}
	var source: Vector2i = actor.runtime_source_pixels(authored_source)
	return {"ok": true, "state": {
		"action": 0 if actor.current_action == -1 else int(actor.current_action),
		"phase": int(actor.action_phase),
		"behavior_delay": int(actor.target_state.behavior_delay),
		"movement_speed": int(actor.target_state.movement_speed),
		"pending_pose_selector": int(actor.target_state.pending_pose_selector),
		"runtime_06": int(actor.runtime_direction_byte),
		"action_counter": int(actor.target_state.action_counter),
		"direction": int(actor.direction),
		"collision_flags": int(actor.runtime_collision_flags),
		"source_x": source.x,
		"source_y": source.y,
		"coordinate_high_bits_toggled": bool(actor.coordinate_high_bits_toggled),
	}}

func _load_cases(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "cannot read guest NPC action trace %s" % path}
	var cases: Array[Dictionary] = []
	var ids: Dictionary = {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var record: Variant = JSON.parse_string(line)
		if not record is Dictionary:
			return {"ok": false, "error": "guest trace contains malformed JSON"}
		if record.get("record", "") != "case":
			continue
		var case_id := str(record.get("case_id", ""))
		if case_id.is_empty() or ids.has(case_id):
			return {"ok": false, "error": "guest trace has a missing or duplicate case ID"}
		ids[case_id] = true
		cases.append(record)
	if cases.size() != 496:
		return {"ok": false, "error": "guest trace declares %d/496 cases" % cases.size()}
	return {"ok": true, "cases": cases}

func _parse_args(arguments: PackedStringArray) -> Dictionary:
	var guest := ""
	var out := ""
	var index := 0
	while index < arguments.size():
		var argument := arguments[index]
		if argument not in ["--guest", "--out"] or index + 1 >= arguments.size():
			return {"ok": false, "error": "usage: --guest <jsonl> --out <jsonl>"}
		if argument == "--guest":
			guest = arguments[index + 1]
		else:
			out = arguments[index + 1]
		index += 2
	if guest.is_empty() or out.is_empty():
		return {"ok": false, "error": "usage: --guest <jsonl> --out <jsonl>"}
	return {"ok": true, "guest": guest, "out": out}

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y if _allow_floor else null

func _write(record: Dictionary) -> void:
	_output.store_line(JSON.stringify(record))

func _fail(message: String) -> void:
	push_error(message)
	if _output != null:
		_output.close()
	quit(1)
