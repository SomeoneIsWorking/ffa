extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const PlayerBillboard = preload("res://godot/app/player_billboard.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const PlayerState = preload("res://godot/game/player_state.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const PlayerStatusRuntime = preload("res://godot/game/player_status_runtime.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

const SCHEMA := "ffa.player-status-consequence/v1"
const CASE_COUNT := 29

var _output: FileAccess
var _pose_set: Dictionary

func _init() -> void:
	var options := _parse_args(OS.get_cmdline_user_args())
	if not options.ok:
		_fail(options.error)
		return
	var loaded := _load_cases(options.guest)
	if not loaded.ok:
		_fail(loaded.error)
		return
	var rom := RomSource.load_base_rom()
	if not rom.ok:
		_fail(rom.error)
		return
	_pose_set = PlayerDecoder.decode_pose_set(rom.bytes)
	if not _pose_set.ok:
		_fail(_pose_set.error)
		return
	_output = FileAccess.open(options.out, FileAccess.WRITE)
	if _output == null:
		_fail("cannot write native player-status consequence trace %s" % options.out)
		return
	_write({"record": "metadata", "schema": SCHEMA,
		"producer": "godot-native-player-status", "declared_cases": CASE_COUNT})
	for test_case: Dictionary in loaded.cases:
		var result := _run_case(test_case)
		if not result.ok:
			_fail("%s: %s" % [test_case.case_id, result.error])
			return
		_write(result.observation)
	_output.close()
	print("native player-status consequence oracle: %d/%d cases" % [loaded.cases.size(), CASE_COUNT])
	quit(0)

func _run_case(test_case: Dictionary) -> Dictionary:
	match str(test_case.kind):
		"defense":
			return _run_defense(test_case)
		"route":
			return _run_route(test_case)
		"pose":
			return _run_pose(test_case)
	return _failure("unknown case kind %s" % test_case.get("kind", ""))

func _run_defense(test_case: Dictionary) -> Dictionary:
	var active := PlayerStatusRuntime.resolve_effective_defense(
		int(test_case.initial_base), PlayerStatus.MOOGLE)
	var updated := PlayerStatusRuntime.resolve_effective_defense(
		int(test_case.updated_base), PlayerStatus.MOOGLE)
	var cleared := PlayerStatusRuntime.resolve_effective_defense(int(test_case.updated_base), 0)
	if not active.ok or not updated.ok or not cleared.ok:
		return _failure("native defense projection rejected valid byte inputs")
	return {"ok": true, "observation": {
		"record": "case", "case_id": str(test_case.case_id), "kind": "defense",
		"initial_base": int(test_case.initial_base), "updated_base": int(test_case.updated_base),
		"active_effective": int(active.effective_defense),
		"updated_effective": int(updated.effective_defense),
		"cleared_effective": int(cleared.effective_defense),
	}}

func _run_route(test_case: Dictionary) -> Dictionary:
	var player := PlayerState.new(Vector3.ZERO)
	var input_frame := InputFrame.new(int(test_case.held), int(test_case.pressed))
	var action_dispatched: bool = player.tick_frame(input_frame,
		func(_from: Vector3, destination: Vector3) -> float: return destination.y,
		false, int(test_case.special_flags))
	var movement_routed := not player.position.is_equal_approx(Vector3.ZERO)
	if action_dispatched:
		player.finish_attack_dispatch(false)
	return {"ok": true, "observation": {
		"record": "case", "case_id": str(test_case.case_id), "kind": "route",
		"held": int(test_case.held), "pressed": int(test_case.pressed),
		"special_flags": int(test_case.special_flags), "action_dispatched": action_dispatched,
		"movement_routed": movement_routed,
		"direction": int(player.runtime_direction_byte & 0x0f) if movement_routed else 0,
		"final_main_state": int(player.attack.main_state),
	}}

func _run_pose(test_case: Dictionary) -> Dictionary:
	var billboard := PlayerBillboard.new()
	if billboard.load_from_pose_set(_pose_set) != OK:
		return _failure("production billboard rejected the supplied-ROM pose set")
	var player := PlayerState.new(Vector3.ZERO)
	if not player.set_facing(int(test_case.direction)):
		return _failure("invalid pose direction")
	player.walking = bool(test_case.requested_walking)
	var status_flags := PlayerStatus.MOOGLE if test_case.form == "moogle" else \
		PlayerStatus.STONE if test_case.form == "stone" else 0
	billboard.present(Vector3.ZERO, player, status_flags)
	var observation := {
		"record": "case", "case_id": str(test_case.case_id), "kind": "pose",
		"form": str(test_case.form), "direction": int(test_case.direction),
		"requested_walking": bool(test_case.requested_walking),
		"animation": int(billboard.current_animation),
	}
	billboard.free()
	return {"ok": true, "observation": observation}

func _load_cases(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("cannot read guest player-status trace %s" % path)
	var cases: Array[Dictionary] = []
	var metadata_count := 0
	var ids: Dictionary = {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var record: Variant = JSON.parse_string(line)
		if not record is Dictionary:
			return _failure("guest player-status trace contains malformed JSON")
		if record.get("record", "") == "metadata":
			if record.get("schema", "") != SCHEMA or \
					record.get("producer", "") != "sameboy-byte-identical-guest":
				return _failure("guest player-status trace has the wrong schema or producer")
			metadata_count += 1
			continue
		if record.get("record", "") != "case":
			return _failure("guest player-status trace contains an unknown record")
		var case_id := str(record.get("case_id", ""))
		if case_id.is_empty() or ids.has(case_id):
			return _failure("guest player-status trace has a missing or duplicate case ID")
		ids[case_id] = true
		cases.append(record)
	if metadata_count != 1 or cases.size() != CASE_COUNT:
		return _failure("guest trace contains %d metadata and %d/%d cases" %
			[metadata_count, cases.size(), CASE_COUNT])
	return {"ok": true, "cases": cases}

func _parse_args(arguments: PackedStringArray) -> Dictionary:
	var guest := ""
	var out := ""
	var index := 0
	while index < arguments.size():
		var argument := arguments[index]
		if argument != "--guest" and argument != "--out":
			return _failure("unknown argument %s" % argument)
		index += 1
		if index >= arguments.size():
			return _failure("%s requires a value" % argument)
		if argument == "--guest":
			guest = arguments[index]
		else:
			out = arguments[index]
		index += 1
	if guest.is_empty() or out.is_empty():
		return _failure("--guest and --out are required")
	return {"ok": true, "guest": guest, "out": out}

func _write(record: Dictionary) -> void:
	_output.store_line(JSON.stringify(record))

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

func _fail(message: String) -> void:
	push_error("player-status consequence oracle: " + message)
	if _output != null:
		_output.close()
	quit(1)
