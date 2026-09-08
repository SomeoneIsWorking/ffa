extends SceneTree

## Drive the production NPC actor through the processHitNpc/npcDamageKnockback seam.
## The guest trace supplies the complete state matrix; this runner only constructs the
## corresponding target/actor state and records the production result.

const Actor = preload("res://godot/game/native_npc_actor.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")

const SCHEMA := "ffa.npc-damage-recovery/v1"
const STATE_FIELDS := ["behavior", "action", "speed", "saved_speed", "delay", "timer",
	"pending_damage", "hp", "direction", "collision_flags", "source_collision_flags", "x", "y"]
const METADATA_FIELDS := ["record", "schema", "rom_sha1", "declared_cases", "entry_address",
	"tick_address", "tick_sample_address", "npc_object_slot"]
const CASE_FIELDS := ["record", "case_id", "kind", "collision_direction", "initial", "sample", "due",
	"recovery_calls", "damage_calls", "boundary_count", "sfx_calls", "last_sfx"]

var _output: FileAccess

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
		_fail("cannot write native NPC damage recovery trace %s" % options.out)
		return
	var metadata: Dictionary = loaded.metadata.duplicate(true)
	metadata["producer"] = "godot-native-npc-damage-recovery"
	_write(metadata)
	for test_case: Dictionary in loaded.cases:
		var result := _run_case(test_case)
		if not result.ok:
			_fail("%s: %s" % [test_case.case_id, result.error])
			return
		_write(result.record)
	_output.close()
	print("native NPC damage recovery oracle: %d/%d cases" % [loaded.cases.size(), int(loaded.metadata.declared_cases)])
	quit(0)

func _run_case(test_case: Dictionary) -> Dictionary:
	var initial: Dictionary = test_case.initial
	var stats := PackedByteArray()
	stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
	stats[TargetState.STATS_MOVEMENT_SPEED_OFFSET] = int(initial.speed)
	var target_result := TargetState.from_native_values(0, 7, int(initial.hp), int(initial.delay),
		int(initial.speed), 0, 0xD020, 0xD000, stats, int(initial.timer), 0xFF, 0,
		int(initial.saved_speed))
	if not target_result.ok:
		return _failure("target construction failed: %s" % target_result.error)
	var target: RefCounted = target_result.state
	if not target.set_pending_damage(int(initial.pending_damage)):
		return _failure("target pending damage setup failed: %s" % target.validation_error)
	var start := Vector3(float(initial.x) / 16.0, 0.0, float(initial.y) / 16.0)
	var random_table := PackedByteArray()
	random_table.resize(RandomState.TABLE_SIZE)
	var random_state := RandomState.new(random_table, 0, 1)
	var actor_result := Actor.create(target, start, int(initial.direction) & 0x0F,
		Callable(self, "_floor_query"), random_state, -1, PackedByteArray(), {}, int(initial.source_collision_flags))
	if not actor_result.ok:
		return _failure("actor construction failed: %s" % actor_result.error)
	var actor: RefCounted = actor_result.actor
	# C++ source fields are +4 behavior (the active action byte) and +5 action (the phase byte).
	# These are initial runtime-record values, not a second implementation of the transition.
	# The actor owns all subsequent mutation through begin_damage_reaction/advance_damage_recovery.
	actor.selected_behavior_index = 0
	actor.current_action = int(initial.behavior)
	actor.action_phase = int(initial.action)
	actor.direction = int(initial.direction) & 0x0F
	actor._object_direction_byte = int(initial.direction)
	actor._runtime_collision_flags = int(initial.collision_flags)
	var transition: Dictionary
	if test_case.kind == "entry":
		transition = actor.begin_damage_reaction(int(test_case.collision_direction),
			Vector2i(int(initial.x), int(initial.y)))
	else:
		transition = actor.advance_damage_recovery()
	if not transition.ok:
		return _failure("production transition failed: %s" % transition.error)
	var sample := _sample(actor)
	var due := bool(transition.get("due", false))
	var damage_called := transition.has("damage_application")
	var play_sfx := int(transition.get("play_sfx", -1))
	return {"ok": true, "record": {
		"record": "case", "case_id": str(test_case.case_id), "kind": str(test_case.kind),
		"collision_direction": int(test_case.collision_direction), "initial": initial,
		"sample": sample, "due": due,
		"recovery_calls": 1 if due and int(initial.timer) != 0 else 0,
		"damage_calls": 1 if damage_called else 0,
		"boundary_count": 1 if due else 0,
		"sfx_calls": 1 if play_sfx >= 0 else 0,
		"last_sfx": play_sfx}}

func _sample(actor: RefCounted) -> Dictionary:
	var source_x := roundi(float(actor.position.x) * 16.0)
	var source_y := roundi(float(actor.position.z) * 16.0)
	# The source collision byte is read from the actor's initialized default owner, not copied
	# from the fixture after the transition.
	var reaction_state: Dictionary = actor.reaction_state()
	return {"behavior": 0 if actor.current_action == -1 else int(actor.current_action),
		"action": int(actor.action_phase),
		"speed": int(actor.target_state.movement_speed), "saved_speed": int(actor.target_state.saved_speed),
		"delay": int(actor.target_state.behavior_delay), "timer": int(actor.target_state.damage_timer),
		"pending_damage": int(actor.target_state.pending_damage), "hp": int(actor.target_state.current_hp),
		"direction": int(actor.runtime_object_direction), "collision_flags": int(actor.runtime_collision_flags),
		"source_collision_flags": int(reaction_state.default_collision_flags), "x": source_x, "y": source_y}

func _load_cases(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("missing guest trace: %s; compared zero cases" % path)
	var metadata: Dictionary = {}
	var cases: Array[Dictionary] = []
	var ids: Dictionary = {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty() and file.eof_reached():
			break
		if line.strip_edges().is_empty():
			continue
		var parsed: Variant = JSON.parse_string(line)
		if not parsed is Dictionary:
			return _failure("guest trace contains malformed JSON")
		var record: Dictionary = parsed
		var error := _validate_record(record)
		if not error.is_empty():
			return _failure(error)
		match str(record.record):
			"metadata":
				if not metadata.is_empty():
					return _failure("guest trace contains duplicate metadata")
				metadata = record
			"case":
				var id := str(record.case_id)
				if ids.has(id):
					return _failure("guest trace contains duplicate case %s" % id)
				ids[id] = true
				cases.append(record)
			_:
				return _failure("guest trace has unknown record %s" % str(record.record))
	if metadata.is_empty():
		return _failure("guest trace is missing metadata")
	var declared := _integer(metadata.declared_cases)
	if declared < 0 or cases.size() != declared:
		return _failure("guest trace is incomplete: %d/%d cases" % [cases.size(), declared])
	if cases.is_empty():
		return _failure("guest trace contains zero cases; VERIFIED NOTHING")
	return {"ok": true, "metadata": metadata, "cases": cases}

func _validate_record(record: Dictionary) -> String:
	if not record.has("record"):
		return "guest record has no record type"
	var allowed := METADATA_FIELDS if str(record.get("record", "")) == "metadata" else CASE_FIELDS
	for key in record:
		if not allowed.has(str(key)):
			return "guest %s has unknown field %s" % [str(record.get("record", "record")), str(key)]
	if str(record.record) == "metadata":
		for field in METADATA_FIELDS:
			if not record.has(field):
				return "guest metadata is missing %s" % field
		for field in ["schema", "rom_sha1"]:
			if typeof(record.get(field)) != TYPE_STRING:
				return "guest metadata has malformed %s" % field
		if str(record.schema) != SCHEMA:
			return "guest metadata has schema %s" % str(record.schema)
		for field in ["declared_cases", "entry_address", "tick_address", "tick_sample_address", "npc_object_slot"]:
			if _integer(record.get(field)) < 0:
				return "guest metadata has malformed %s" % field
		return ""
	if str(record.record) != "case":
		return "unknown guest record type %s" % str(record.record)
	if typeof(record.get("case_id")) != TYPE_STRING or str(record.case_id).is_empty():
		return "guest case has no case_id"
	for field in CASE_FIELDS:
		if not record.has(field):
			return "guest case is missing %s" % field
	if str(record.get("kind", "")) not in ["entry", "tick"]:
		return "guest case has an unknown kind"
	for field in ["collision_direction"]:
		if _integer(record.get(field)) < 0 or _integer(record.get(field)) > 0xFF:
			return "guest case has malformed %s" % field
	for state_name in ["initial", "sample"]:
		var state: Variant = record.get(state_name)
		if not state is Dictionary:
			return "guest case has malformed %s" % state_name
		var state_error := _validate_state(state)
		if not state_error.is_empty():
			return "%s.%s" % [state_name, state_error]
	if typeof(record.due) != TYPE_BOOL:
		return "guest case has malformed due"
	for field in ["recovery_calls", "damage_calls", "boundary_count", "sfx_calls"]:
		if _integer(record.get(field)) < 0:
			return "guest case has malformed %s" % field
	if _integer(record.last_sfx) < -1 or _integer(record.last_sfx) > 0xFF:
		return "guest case has malformed last_sfx"
	return ""

func _validate_state(state: Dictionary) -> String:
	for key in state:
		if not STATE_FIELDS.has(str(key)):
			return "unknown field %s" % str(key)
	for field in STATE_FIELDS:
		if not state.has(field) or _integer(state.get(field)) < 0 or _integer(state.get(field)) > 0xFFFF:
			return "missing or malformed %s" % field
	for field in ["behavior", "action", "speed", "saved_speed", "delay", "timer", "direction",
			"collision_flags", "source_collision_flags", "x", "y"]:
		if _integer(state.get(field)) > 0xFF:
			return "malformed %s" % field
	return ""

func _integer(value: Variant) -> int:
	if typeof(value) == TYPE_BOOL or (typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT):
		return -1
	var converted := int(value)
	return converted if float(value) == float(converted) else -1

func _parse_args(arguments: PackedStringArray) -> Dictionary:
	var guest := ""
	var out := ""
	var index := 0
	while index < arguments.size():
		if arguments[index] not in ["--guest", "--out"] or index + 1 >= arguments.size():
			return _failure("usage: --guest <jsonl> --out <jsonl>")
		if arguments[index] == "--guest":
			guest = arguments[index + 1]
		else:
			out = arguments[index + 1]
		index += 2
	if guest.is_empty() or out.is_empty():
		return _failure("usage: --guest <jsonl> --out <jsonl>")
	return {"ok": true, "guest": guest, "out": out}

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _write(record: Dictionary) -> void:
	_output.store_line(JSON.stringify(record))

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

func _fail(message: String) -> void:
	push_error(message)
	if _output != null:
		_output.close()
	quit(1)
