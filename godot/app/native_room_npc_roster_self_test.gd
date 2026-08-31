extends SceneTree

const Roster = preload("res://godot/app/native_npc_roster.gd")
const Progression = preload("res://godot/game/progression_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var random_table := PackedByteArray()
	for value in 256:
		random_table.append(value)
	var random := RandomState.new(random_table, 0, 200)
	var progression := Progression.new()
	var roster := Roster.create_room(_activation(), _spawn_table(), Vector2i(10, 8),
		Callable(self, "_allowed_placement"), _definitions(), _stats(), {0: {"ok": true}}, random,
		progression, Callable(self, "_zero_floor"), null, null)
	_check(roster.ok and roster.roster.room == Vector2i(7, 5) and roster.roster.actors.size() == 1,
		"room roster binds one source spawn transaction to its activated room: %s" %
		String(roster.get("error", "unknown failure")))
	if roster.ok:
		var target: Dictionary = roster.roster.targets[0]
		var record: Dictionary = roster.roster.records[0]
		_check(target.object_id == 0x07 and target.position == Vector3(73.0, 0.0, 42.0) and
			record.entry.request.source_tile == Vector2i(6, 4),
			"room roster creates the first source runtime object at its authored source-tile position")
		_check(roster.roster.target_states().size() == 1 and roster.roster.clear().removed == 1 and
			roster.roster.actors.is_empty(),
			"room roster clears the shared runtime collection")
	_check(random.state0 == 2 and random.state1 == 200,
		"room actor construction consumes spawnNPC's two shared random bytes after source placement")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _activation() -> Dictionary:
	return {"room": Vector2i(7, 5), "table_index": 0,
		"spawn_types": PackedByteArray([0x10, 0, 0]), "spawn_columns": PackedByteArray([0])}

func _spawn_table() -> Dictionary:
	var rows: Array = []
	var column := {"min_count": 1, "max_count": 1,
		"choices": PackedByteArray([0x10, 0x10, 0x10, 0x10]), "random_location": false,
		"locations": [Vector2i(6, 4)]}
	for _row_index in 109:
		rows.append([column.duplicate(true), column.duplicate(true), column.duplicate(true)])
	return {"rows": rows}

func _definitions() -> Dictionary:
	return {0x10: {"ok": true, "stat_table_index": 0,
		"record_bytes": _record(24, {0: 0x91, 1: 0}),
		"behavior_bytes": PackedByteArray([0, 0, 0, 0]),
		"unknown_bytes": PackedByteArray([0, 0, 0, 0, 0, 0]),
		"source": {"cpu_address": 0x5F5A}}}

func _stats() -> Dictionary:
	return {0: {"ok": true, "record_bytes": _record(14, {0: 6, 1: 1}), "projectile_type": 0,
		"physical_defense": 0, "weakness_mask": 0, "immunity_mask": 0,
		"touch_damage_elements": 0, "touch_damage": 0, "touch_status_effect": 0,
		"source": {"cpu_address": 0x59FE}}}

func _record(size: int, values: Dictionary) -> PackedByteArray:
	var record := PackedByteArray()
	record.resize(size)
	for offset in values:
		record[int(offset)] = int(values[offset])
	return record

func _allowed_placement(_npc_type: int, _tile: Vector2i, _player_tile: Vector2i) -> Dictionary:
	return {"ok": true, "allowed": true}

func _zero_floor(_from: Vector3, _destination: Vector3) -> float:
	return 0.0

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
