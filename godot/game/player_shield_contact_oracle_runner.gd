extends SceneTree

const Reaction = preload("res://godot/game/player_shield_contact_reaction.gd")

const SCHEMA := "ffa.player-shield-contact/v1"
const CASE_COUNT := 8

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
		_fail("cannot write native shield-contact trace %s" % options.out)
		return
	_write({"record": "metadata", "schema": SCHEMA,
		"producer": "godot-native-shield-contact", "declared_cases": CASE_COUNT})
	for test_case: Dictionary in loaded.cases:
		var result := _run_case(test_case)
		if not result.ok:
			_fail("%s: %s" % [test_case.case_id, result.error])
			return
		_write(result.observation)
	_output.close()
	print("native shield contact oracle: %d/%d direction/outcome cases" %
		[loaded.cases.size(), CASE_COUNT])
	quit(0)

func _run_case(test_case: Dictionary) -> Dictionary:
	var direction := int(test_case.direction)
	var initial_target_direction := _reverse(direction)
	if initial_target_direction == 0:
		return {"ok": false, "error": "case direction is not cardinal"}
	var reaction := Reaction.resolve(direction, direction, initial_target_direction, 0x91, 6,
		bool(test_case.push_succeeds))
	if not reaction.ok:
		return reaction
	var initial := Vector2i(64, 64) + _direction_vector(direction) * 8
	var final_position: Vector2i = initial + reaction.source_delta
	return {"ok": true, "observation": {
		"record": "case", "case_id": str(test_case.case_id), "direction": direction,
		"push_succeeds": bool(reaction.push_succeeds), "push_direction": int(reaction.push_direction),
		"player_direction": int(reaction.player_direction),
		"npc_direction": int(reaction.target_direction),
		"npc_collision": int(reaction.target_collision_flags),
		"npc_y": final_position.y, "npc_x": final_position.x,
		"npc_delay": int(reaction.behavior_delay), "npc_damage_timer": int(reaction.damage_timer),
	}}

func _load_cases(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "cannot read guest shield-contact trace %s" % path}
	var cases: Array[Dictionary] = []
	var ids: Dictionary = {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var record: Variant = JSON.parse_string(line)
		if not record is Dictionary:
			return {"ok": false, "error": "guest shield-contact trace contains malformed JSON"}
		if record.get("record", "") != "case":
			continue
		var case_id := str(record.get("case_id", ""))
		if case_id.is_empty() or ids.has(case_id):
			return {"ok": false, "error": "guest trace has a missing or duplicate case ID"}
		ids[case_id] = true
		cases.append(record)
	if cases.size() != CASE_COUNT:
		return {"ok": false, "error": "guest trace contains %d/%d cases" % [cases.size(), CASE_COUNT]}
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

func _reverse(direction: int) -> int:
	match direction:
		Reaction.DIRECTION_EAST:
			return Reaction.DIRECTION_WEST
		Reaction.DIRECTION_WEST:
			return Reaction.DIRECTION_EAST
		Reaction.DIRECTION_NORTH:
			return Reaction.DIRECTION_SOUTH
		Reaction.DIRECTION_SOUTH:
			return Reaction.DIRECTION_NORTH
		_:
			return 0

func _direction_vector(direction: int) -> Vector2i:
	match direction:
		Reaction.DIRECTION_EAST:
			return Vector2i.RIGHT
		Reaction.DIRECTION_WEST:
			return Vector2i.LEFT
		Reaction.DIRECTION_NORTH:
			return Vector2i.UP
		_:
			return Vector2i.DOWN

func _write(record: Dictionary) -> void:
	_output.store_line(JSON.stringify(record))

func _fail(message: String) -> void:
	push_error(message)
	if _output != null:
		_output.close()
	quit(1)
