extends SceneTree

const AttackObjects = preload("res://godot/game/player_attack_objects.gd")
const AttackRuntime = preload("res://godot/game/native_player_attack_runtime.gd")
const Decoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const StandingSword = preload("res://godot/game/standing_sword_special.gd")
const AttackStep = preload("res://godot/app/native_attack_step.gd")
const Player = preload("res://godot/game/player_state.gd")
const Will = preload("res://godot/game/will_charge.gd")
const CASE_COUNT := 355
const SLOT := 5
const ACTIVE_FIELDS := ["active", "function_state", "speed_timer", "direction", "x", "y",
	"collision_flags", "sprite_direction", "tile_collision_calls", "program_step"]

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
	var sword := Decoder.decode_animation_frame(rom.bytes, 1)
	if not sword.ok:
		_fail(String(sword.error))
		return
	decoded.frames[1] = sword
	var result := _compare_trace(arguments[1], decoded)
	if not result.ok:
		_fail(String(result.error))
		return
	var entry := _check_equipped_ice(decoded)
	if not entry.ok:
		_fail(String(entry.error))
		return
	print("Player attack oracle: %d/%d cases, %d ticks exact; decoded equipped Ice reaches state 8" %
		[result.cases, CASE_COUNT, result.ticks])
	print("Ordinary attack lifecycle: 20/20 launch/empty/waiting/retirement cases exact through native dispatch publication")
	print("Scope: normal entry, state-3/state-8 active fields, tile-query counts, and special timer expiry; tile effects, inactive hardware records and GPU uploads are excluded")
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
				if metadata_seen or not ids.is_empty() or row.get("schema", "") != "ffa.player-attack/v1" or \
					int(row.get("declared_cases", -1)) != CASE_COUNT or \
					row.get("rom_sha1", "") != RomSource.BASE_ROM_SHA1:
					return _failure("guest metadata has the wrong schema, case count or order")
				var timer_error := _compare_special_timer(row)
				if not timer_error.is_empty():
					return _failure(timer_error)
				var ordinary := _compare_ordinary_lifecycle(row.ordinary_lifecycle_cases, decoded.frames[1], decoded.frames)
				if not ordinary.ok:
					return ordinary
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
				if int(row.object_slot) != SLOT or frame.is_empty() or int(row.frame_pointer) != int(frame.rom_offset) or \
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
				var player := Vector3(float(current.player_x) / 16, 0, float(current.player_y) / 16)
				if not objects.tick(decoded.frames, player, 1, int(row.input_direction)):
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
		"tile_collision_calls": _collision_calls, "program_step": int(slot.step) + 1}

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
				"special_duration_ticks": TYPE_FLOAT, "special_timer_samples": TYPE_ARRAY,
				"ordinary_lifecycle_cases": TYPE_ARRAY}
		"ordinary":
			fields = {"case_id": TYPE_STRING, "phase": TYPE_STRING, "direction": TYPE_FLOAT,
				"collision_succeeds": TYPE_BOOL, "animation_type": TYPE_FLOAT, "stream_index": TYPE_FLOAT,
				"frame_pointer": TYPE_FLOAT, "stream_pointer": TYPE_FLOAT, "object_slot": TYPE_FLOAT,
				"initial_main_state": TYPE_FLOAT, "initial_functions": TYPE_ARRAY, "initial_speed_timers": TYPE_ARRAY,
				"initial_program_step": TYPE_FLOAT, "held_buttons": TYPE_FLOAT, "pressed_buttons": TYPE_FLOAT,
				"main_state": TYPE_FLOAT, "functions": TYPE_ARRAY, "speed_timers": TYPE_ARRAY,
				"program_step": TYPE_FLOAT, "dispatcher_calls": TYPE_FLOAT, "tile_collision_calls": TYPE_FLOAT}
		"case":
			fields = {"case_id": TYPE_STRING, "animation_type": TYPE_FLOAT, "stream_index": TYPE_FLOAT,
				"object_slot": TYPE_FLOAT, "kind": TYPE_STRING,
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
		"x": 64, "y": 64, "collision_flags": 0x5a, "sprite_direction": 0x81, "tile_collision_calls": 1,
		"program_step": 1}
	if not _difference(state, state).is_empty():
		_fail("comparator rejected its identical positive fixture")
		return
	for field in ["x", "speed_timer", "direction", "sprite_direction", "tile_collision_calls", "program_step"]:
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
	var timer := {"special_duration_ticks": 480.0, "special_timer_samples": [
		{"ticks": 0.0, "remaining": 480.0, "expired": false},
		{"ticks": 479.0, "remaining": 1.0, "expired": false},
		{"ticks": 480.0, "remaining": 0.0, "expired": true}]}
	if not _compare_special_timer(timer).is_empty():
		_fail("timer comparator rejected its complete positive fixture")
		return
	for mutation_index in 3:
		var mutation := timer.duplicate(true)
		match mutation_index:
			0: mutation.special_duration_ticks = 479.0
			1: mutation.special_timer_samples[2].expired = false
			2: mutation.special_timer_samples[1].ticks = 0.0
		if _compare_special_timer(mutation).is_empty():
			_fail("timer comparator accepted duration/expiry/coverage mutation %d" % mutation_index)
			return
	print("Player attack comparator: equal state accepted; 7 changed position/timer/direction/sprite/collision/step/lifetime cases rejected")
	print("Special timer comparator: complete fixture accepted; duration, expiry, and coverage mutations rejected")
	var ordinary := {"main_state": 2, "functions": [0, 0, 0, 0, 0, 1, 0], "speed_timer": 3,
		"program_step": 1, "dispatcher_calls": 1, "tile_collision_calls": 0}
	if not _ordinary_difference(ordinary, ordinary).is_empty():
		_fail("ordinary comparator rejected its equal fixture")
		return
	for field in ordinary:
		var mutation := ordinary.duplicate(true)
		if field == "functions": mutation.functions[5] = 0
		else: mutation[field] = int(mutation[field]) ^ 1
		if _ordinary_difference(ordinary, mutation).is_empty():
			_fail("ordinary comparator accepted changed %s" % field)
			return
	if _compare_ordinary_lifecycle([], {}, {}).ok or \
		_validate_row({"record": "ordinary", "case_id": "missing-state"}).is_empty():
		_fail("ordinary comparator accepted missing coverage or state")
		return
	print("Ordinary lifecycle comparator: equal fixture accepted; 6 state/slot/timer/step/call mutations and missing coverage/state rejected")
	quit(0)

func _compare_ordinary_lifecycle(rows: Array, frame: Dictionary, frames: Dictionary) -> Dictionary:
	if rows.size() != 20:
		return _failure("ordinary lifecycle compared %d/20 cases: incomplete source matrix" % rows.size())
	var seen: Dictionary = {}
	for raw in rows:
		if not raw is Dictionary:
			return _failure("ordinary lifecycle contains a non-object case")
		var row: Dictionary = raw.duplicate(true)
		var error := _validate_row(row.merged({"record": "ordinary"}))
		if not error.is_empty(): return _failure(error)
		var facing := [1, 2, 4, 8].find(int(row.direction))
		var phase := String(row.phase)
		var key := "%d:%s:%s" % [facing, phase, row.collision_succeeds]
		if facing < 0 or phase not in ["launch", "empty", "waiting", "final-retirement"] or \
			(not row.collision_succeeds and phase != "launch") or seen.has(key):
			return _failure("ordinary lifecycle has invalid or duplicate direction/phase/verdict")
		seen[key] = true
		if int(row.animation_type) != 1 or int(row.object_slot) != SLOT or int(row.stream_index) != 4 + facing or \
			int(row.frame_pointer) != int(frame.rom_offset) or \
			int(row.stream_pointer) != int(frame.programs[4 + facing].sprite_offset):
			return _failure("ordinary lifecycle source frame/stream provenance differs")
		for field in ["initial_functions", "initial_speed_timers", "functions", "speed_timers"]:
			if row[field].size() != 7: return _failure("ordinary lifecycle %s lacks seven slots" % field)
			for value in row[field]:
				if typeof(value) != TYPE_FLOAT or value < 0 or value > 255 or value != floorf(value):
					return _failure("ordinary lifecycle %s has invalid bytes" % field)
			row[field] = row[field].map(func(value: float) -> int: return int(value))
		var player := Player.new(Vector3(4, 0, 4))
		player.set_facing(facing)
		player.attack.main_state = int(row.initial_main_state)
		player.last_input = InputFrame.new(int(row.held_buttons), int(row.pressed_buttons))
		var runtime := AttackRuntime.new()
		_allow_collision = true
		if phase != "launch" and phase != "empty":
			var prepared := runtime.start(frame, frame.programs, frames, player, Will.new(), _project, _collision)
			if not prepared.ok: return prepared
			var steps := 0
			while runtime.is_active() and int(runtime.attack_objects.slots[SLOT].step) + 1 < int(row.initial_program_step) and steps < 256:
				if not runtime.attack_objects.tick(frames, player.position, int(row.direction)):
					return _failure(runtime.attack_objects.last_error)
				steps += 1
			if not runtime.is_active() or int(runtime.attack_objects.slots[SLOT].step) + 1 != int(row.initial_program_step):
				return _failure("ordinary lifecycle cannot reach its declared initial record")
			runtime.attack_objects.slots[SLOT].speed_timer = int(row.initial_speed_timers[SLOT])
		if _ordinary_functions(runtime) != row.initial_functions:
			return _failure("%s initial functions: guest=%s native=%s" %
				[row.case_id, row.initial_functions, _ordinary_functions(runtime)])
		_collision_calls = 0
		_allow_collision = bool(row.collision_succeeds)
		var dispatcher_calls := 0
		if phase == "launch":
			if not player.tick_frame(player.last_input, _floor, runtime.is_active()):
				return _failure("ordinary lifecycle launch input was refused")
			var started := runtime.start(frame, frame.programs, frames, player, Will.new(), _project, _collision)
			if not started.ok: return started
			AttackStep.publish(started, player, _ignore_probe)
		else:
			if not AttackStep.needs_advance(runtime, player):
				return _failure("ordinary lifecycle never scheduled its continuing dispatcher")
			dispatcher_calls += 1
			var advanced := AttackStep.advance(runtime, frames, player, _floor, null, _ignore_probe)
			if not advanced.ok: return advanced
		var slot: Dictionary = runtime.attack_objects.slots[SLOT]
		var actual := {"main_state": player.attack.main_state, "functions": _ordinary_functions(runtime),
			"speed_timer": int(slot.speed_timer) if slot.active else -1,
			"program_step": int(slot.step) + 1 if slot.active else 0,
			"dispatcher_calls": dispatcher_calls, "tile_collision_calls": _collision_calls}
		var expected := {"main_state": int(row.main_state), "functions": row.functions,
			"speed_timer": int(row.speed_timers[SLOT]) if row.functions[SLOT] != 0 else -1,
			"program_step": int(row.program_step), "dispatcher_calls": int(row.dispatcher_calls),
			"tile_collision_calls": int(row.tile_collision_calls)}
		var mismatch := _ordinary_difference(expected, actual)
		if not mismatch.is_empty(): return _failure("%s: %s" % [row.case_id, mismatch])
	return {"ok": true}

func _ordinary_functions(runtime: RefCounted) -> Array:
	var result: Array = []
	for slot in runtime.attack_objects.slots:
		result.append(int(slot.function_state) if slot.active else 0)
	return result

func _ordinary_difference(expected: Dictionary, actual: Dictionary) -> String:
	for field in ["main_state", "functions", "speed_timer", "program_step", "dispatcher_calls", "tile_collision_calls"]:
		if not expected.has(field) or not actual.has(field) or expected[field] != actual[field]:
			return "%s: guest=%s native=%s" % [field, expected.get(field), actual.get(field)]
	return ""

func _floor(_from: Vector3, to: Vector3) -> float:
	return to.y

func _ignore_probe(_probe: Dictionary) -> void:
	pass

func _project(position: Vector3) -> Vector2i:
	return Vector2i(roundi(position.x * 16), roundi(position.z * 16))

func _compare_special_timer(metadata: Dictionary) -> String:
	if int(metadata.special_duration_ticks) != StandingSword.DURATION_TICKS:
		return "native special duration differs from the real guest timer allocation"
	var special := StandingSword.new()
	special.begin()
	var tick := 0
	var samples: Array = metadata.special_timer_samples
	if samples.size() != 3:
		return "guest special timer needs initial, pre-expiry, and expiry samples"
	var checkpoints := [0, StandingSword.DURATION_TICKS - 1, StandingSword.DURATION_TICKS]
	for index in samples.size():
		var sample: Variant = samples[index]
		if not sample is Dictionary or typeof(sample.get("ticks")) != TYPE_FLOAT or \
			typeof(sample.get("remaining")) != TYPE_FLOAT or typeof(sample.get("expired")) != TYPE_BOOL or \
			float(sample.ticks) != floorf(float(sample.ticks)) or \
			float(sample.remaining) != floorf(float(sample.remaining)) or int(sample.ticks) != checkpoints[index]:
			return "malformed guest special timer sample"
		while tick < int(sample.ticks):
			var result := special.tick(InputFrame.A)
			if not result.ok:
				return String(result.error)
			tick += 1
		if special.remaining_ticks != int(sample.remaining) or special.active == bool(sample.expired):
			return "native special timer differs at guest tick %d" % tick
	if tick != StandingSword.DURATION_TICKS:
		return "guest special timer trace never reaches expiry"
	return ""

func _collision(_flags: int, _source: Vector2i, _position: Vector3) -> Dictionary:
	_collision_calls += 1
	return {"ok": true, "allowed": _allow_collision}

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

func _fail(message: String) -> void:
	push_error(message)
	quit(1)
