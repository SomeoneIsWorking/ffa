extends SceneTree

const AttackObjects = preload("res://godot/game/player_attack_objects.gd")
const AttackRuntime = preload("res://godot/game/native_player_attack_runtime.gd")
const Decoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const CASE_COUNT := 335
const SLOT := 5
const ACTIVE_FIELDS := ["active", "function_state", "speed_timer", "direction", "x", "y",
	"collision_flags", "sprite_direction", "tile_collision_calls"]

class TestPlayer extends RefCounted:
	var position := Vector3(4, 0, 4)
	var facing := 0
	var last_input: RefCounted = InputFrame.new()

var _allow_collision := true
var _collision_calls := 0

func _init() -> void:
	var arguments := OS.get_cmdline_user_args()
	if arguments == PackedStringArray(["--selftest"]):
		_selftest()
		return
	if arguments.size() != 2 or arguments[0] != "--guest":
		_fail("usage: --guest <jsonl> or --selftest")
		return
	var rom := RomSource.load_base_rom()
	if not rom.ok:
		_fail(String(rom.error))
		return
	var decoded := Decoder.decode_item_animation_set(rom.bytes)
	if not decoded.ok:
		_fail(String(decoded.error))
		return
	var result := _compare_trace(arguments[1], decoded)
	if not result.ok:
		_fail(String(result.error))
		return
	var entry := _check_equipped_ice(decoded)
	if not entry.ok:
		_fail(String(entry.error))
		return
	print("Steerable attack oracle: %d/%d cases, %d ticks exact; decoded equipped Ice reaches state 8" %
		[result.cases, CASE_COUNT, result.ticks])
	print("Scope: normal-entry and state-8 active fields and tile-query counts; tile effects, inactive guest hardware records and GPU uploads are excluded")
	quit(0)

func _compare_trace(path: String, decoded: Dictionary) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("missing guest trace: %s; compared zero cases" % path)
	var ids: Dictionary = {}
	var current: Dictionary = {}
	var objects: RefCounted
	var case_tick := 0
	var ticks := 0
	var metadata_seen := false
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty() and file.eof_reached():
			break
		var row: Variant = JSON.parse_string(line)
		if not row is Dictionary:
			return _failure("guest trace contains invalid JSON")
		var row_error := _validate_row(row)
		if not row_error.is_empty():
			return _failure(row_error)
		match str(row.get("record", "")):
			"metadata":
				if metadata_seen or not ids.is_empty() or row.get("schema", "") != "ffa.steerable-attack/v1" or \
					int(row.get("declared_cases", -1)) != CASE_COUNT or \
					row.get("rom_sha1", "") != RomSource.BASE_ROM_SHA1 or int(row.get("object_slot", -1)) != SLOT:
					return _failure("guest metadata has the wrong schema, case count or order")
				metadata_seen = true
			"case":
				if not current.is_empty() and case_tick != current.input_directions.size():
					return _failure("case %s is missing declared ticks" % current.case_id)
				var id := str(row.get("case_id", ""))
				if not metadata_seen or id.is_empty() or ids.has(id) or row.get("input_directions", []).is_empty():
					return _failure("guest case has missing/duplicate identity or no inputs")
				ids[id] = true
				current = row
				case_tick = 0
				var frame: Dictionary = decoded.frames.get(int(row.animation_type), {})
				if frame.is_empty() or int(row.frame_pointer) != int(frame.rom_offset) or \
					int(row.stream_index) < 0 or int(row.stream_index) >= frame.programs.size() or \
					int(row.stream_pointer) != int(frame.programs[int(row.stream_index)].sprite_offset):
					return _failure("%s frame/stream provenance differs from the supplied image" % id)
				objects = AttackObjects.new()
				_allow_collision = bool(row.entry_collision_succeeds)
				_collision_calls = 0
				var player := Vector3(float(row.player_x) / 16, 0, float(row.player_y) / 16)
				if not objects.begin(int(row.animation_type), decoded.frames, int(row.stream_index), player,
					1, _project, int(row.window_y), _collision):
					return _failure("%s entry: %s" % [id, objects.last_error])
				var mismatch := _difference(row.normal_entry, _sample(objects))
				if not mismatch.is_empty():
					return _failure("%s normal entry: %s" % [id, mismatch])
				var initial: Dictionary = row.initial
				if bool(initial.active):
					objects.slots[SLOT].speed_timer = int(initial.speed_timer)
					objects.slots[SLOT].direction = int(initial.direction)
					objects.slots[SLOT].runtime_position = Vector2i(int(initial.x), int(initial.y))
					objects.slots[SLOT].position = Vector3(float(initial.x) / 16, 0, float(initial.y) / 16)
				_allow_collision = bool(row.collision_succeeds)
			"tick":
				if current.is_empty() or row.get("case_id", "") != current.case_id or \
					int(row.get("tick", -1)) != case_tick or case_tick >= current.input_directions.size() or \
					int(row.get("input_direction", -1)) != int(current.input_directions[case_tick]):
					return _failure("guest tick has an unknown case or a missing/reordered input")
				_collision_calls = 0
				if not objects.tick(decoded.frames, Vector3.ZERO, 1, int(row.input_direction)):
					return _failure("%s tick %d: %s" % [current.case_id, case_tick, objects.last_error])
				var mismatch := _difference(row.sample, _sample(objects))
				if not mismatch.is_empty():
					return _failure("%s tick %d: %s" % [current.case_id, case_tick, mismatch])
				case_tick += 1
				ticks += 1
			_:
				return _failure("unknown guest trace record")
	if ids.size() != CASE_COUNT or current.is_empty() or case_tick != current.input_directions.size():
		return _failure("incomplete trace: %d/%d cases and %d ticks" % [ids.size(), CASE_COUNT, ticks])
	return {"ok": true, "cases": ids.size(), "ticks": ticks}

func _check_equipped_ice(decoded: Dictionary) -> Dictionary:
	var runtime := AttackRuntime.new()
	runtime.configure_attack_object_seams(_project, _collision, {}, Callable())
	var player := TestPlayer.new()
	_allow_collision = true
	var started: Dictionary = runtime.start_spell(6, int(decoded.animation_types[6]), decoded.frames, player,
		{"will_used": 0, "attack_elements": 4, "magic_power": 12})
	if not started.ok:
		return started
	for _tick in 128:
		var advanced: Dictionary = runtime.tick(decoded.frames, player, Callable())
		if not advanced.ok:
			return advanced
		var slot: Dictionary = runtime.attack_objects.slots[SLOT]
		if bool(slot.active) and int(slot.function_state) == 8:
			return {"ok": true}
	return _failure("decoded equipped Ice did not reach state 8 in 128 ticks")

func _sample(objects: RefCounted) -> Dictionary:
	var slot: Dictionary = objects.slots[SLOT]
	if not bool(slot.active):
		return {"active": false, "function_state": 0, "tile_collision_calls": _collision_calls}
	var source: Vector2i = slot.runtime_position
	return {"active": true, "function_state": int(slot.function_state), "speed_timer": int(slot.speed_timer),
		"direction": int(slot.direction), "x": source.x, "y": source.y,
		"collision_flags": int(slot.collision_flags), "sprite_direction": int(slot.sprite_direction),
		"tile_collision_calls": _collision_calls}

func _difference(expected: Dictionary, actual: Dictionary) -> String:
	var fields := ACTIVE_FIELDS if bool(expected.get("active", true)) else ["active", "function_state", "tile_collision_calls"]
	for field in fields:
		if not expected.has(field) or not actual.has(field) or expected[field] != actual[field]:
			return "%s: guest=%s native=%s" % [field, str(expected.get(field)), str(actual.get(field))]
	return ""

func _validate_row(row: Dictionary) -> String:
	var fields: Dictionary
	match str(row.get("record", "")):
		"metadata":
			fields = {"schema": TYPE_STRING, "rom_sha1": TYPE_STRING, "declared_cases": TYPE_FLOAT,
				"object_slot": TYPE_FLOAT}
		"case":
			fields = {"case_id": TYPE_STRING, "animation_type": TYPE_FLOAT, "stream_index": TYPE_FLOAT,
				"stream_pointer": TYPE_FLOAT, "frame_pointer": TYPE_FLOAT, "player_x": TYPE_FLOAT,
				"player_y": TYPE_FLOAT, "window_y": TYPE_FLOAT, "collision_succeeds": TYPE_BOOL,
				"entry_collision_succeeds": TYPE_BOOL,
				"normal_entry": TYPE_DICTIONARY, "initial": TYPE_DICTIONARY, "input_directions": TYPE_ARRAY}
		"tick":
			fields = {"case_id": TYPE_STRING, "tick": TYPE_FLOAT, "input_direction": TYPE_FLOAT,
				"sample": TYPE_DICTIONARY}
		_:
			return "unknown guest trace record"
	for field in fields:
		if typeof(row.get(field)) != fields[field]:
			return "guest %s has missing or malformed %s" % [row.record, field]
		if fields[field] == TYPE_FLOAT and float(row[field]) != floorf(float(row[field])):
			return "guest %s is not an integer" % field
	for key in ["normal_entry", "initial", "sample"]:
		if not row.has(key):
			continue
		var state: Dictionary = row[key]
		if typeof(state.get("active")) != TYPE_BOOL:
			return "guest %s has no boolean active field" % key
		for field in ACTIVE_FIELDS.slice(1):
			if typeof(state.get(field)) != TYPE_FLOAT or float(state[field]) != floorf(float(state[field])):
				return "guest %s has missing or malformed %s" % [key, field]
	if row.has("input_directions"):
		for direction in row.input_directions:
			if typeof(direction) != TYPE_FLOAT or direction < 0 or direction > 15 or direction != floorf(direction):
				return "guest input sequence contains an invalid direction nibble"
	return ""

func _selftest() -> void:
	var state := {"active": true, "function_state": 8, "speed_timer": 3, "direction": 5,
		"x": 64, "y": 64, "collision_flags": 0x5a, "sprite_direction": 0x81, "tile_collision_calls": 1}
	if not _difference(state, state).is_empty():
		_fail("comparator rejected its identical positive fixture")
		return
	for field in ["x", "speed_timer", "direction", "sprite_direction", "tile_collision_calls"]:
		var mutation := state.duplicate()
		mutation[field] = int(mutation[field]) ^ 1
		if _difference(state, mutation).is_empty():
			_fail("comparator accepted changed %s" % field)
			return
	if _difference(state, {"active": false, "function_state": 0}).is_empty():
		_fail("comparator accepted premature removal")
		return
	if _validate_row({"record": "case", "case_id": "missing-input"}).is_empty():
		_fail("trace parser accepted a case missing source state and input")
		return
	print("Steerable comparator: equal state accepted; 6 changed position/timer/direction/sprite/collision/lifetime cases rejected")
	quit(0)

func _project(position: Vector3) -> Vector2i:
	return Vector2i(roundi(position.x * 16), roundi(position.z * 16))

func _collision(_flags: int, _source: Vector2i, _position: Vector3) -> Dictionary:
	_collision_calls += 1
	return {"ok": true, "allowed": _allow_collision}

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

func _fail(message: String) -> void:
	push_error(message)
	quit(1)
