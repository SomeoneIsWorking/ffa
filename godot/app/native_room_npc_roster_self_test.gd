extends SceneTree

const Roster = preload("res://godot/app/native_npc_roster.gd")
const Progression = preload("res://godot/game/progression_state.gd")

class RandomProbe extends RefCounted:
	var values := PackedByteArray([0x10, 0x20, 0x00, 0x00, 0x00, 0x30, 0x40, 0x50, 0x60])
	var cursor := 0
	func next_byte() -> Dictionary:
		if cursor >= values.size():
			return {"ok": false, "error": "exhausted"}
		var value := int(values[cursor])
		cursor += 1
		return {"ok": true, "value": value}

var _checks := 0
var _failures := 0

func _init() -> void:
	var random := RandomProbe.new()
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
		_check(target.object_id == 0x07 and target.position == Vector3(73.5, 0.0, 43.0) and
			record.entry.request.source_tile == Vector2i(6, 4),
			"room roster creates the first source runtime object at its authored source-tile position")
		_check(roster.roster.target_states().size() == 1 and roster.roster.clear().removed == 1 and
			roster.roster.actors.is_empty(),
			"room roster clears the shared runtime collection")
	var death_roster := Roster.create_room(_activation(), _spawn_table(), Vector2i(10, 8),
		Callable(self, "_allowed_placement"), _definitions(), _stats(), {0: {"ok": true}},
		RandomProbe.new(), Progression.new(), Callable(self, "_zero_floor"), null, null)
	_check(death_roster.ok and death_roster.roster.records[0].target.set_current_hp(1) and
		death_roster.roster.records[0].target.queue_damage(1),
		"room roster fixture can queue one source NPC death")
	if death_roster.ok:
		var dying: RefCounted = death_roster.roster.actors[0]
		_check(dying.begin_damage_reaction(1, _source_pixels(dying.position)).ok,
			"death fixture enters the production hit reaction")
		_check(dying.target_state.set_damage_timer(0x2c) and dying.target_state.set_behavior_delay(1),
			"reward discriminator starts at the due recovery threshold, not an arbitrary pending queue")
		var death_tick: Dictionary = death_roster.roster.tick(Callable(self, "_source_pixels"), Vector2i.ZERO, 1)
		var chest: RefCounted = death_roster.roster.death_chests[0] if death_roster.roster.death_chests.size() == 1 else null
		_check(death_tick.ok and death_roster.roster.actors.is_empty() and chest != null and
			chest.actor_id == 0x0c and chest.object_id == 7 and chest.runtime_slot == 0 and
			chest.position == Vector3(73.5, 0.0, 43.0) and chest.open_script_index == 0x0438 and
			death_roster.roster.room_object_collision_targets().size() == 1,
			"source death replaces its released object/runtime pair with the selected static chest")
		_check(death_roster.roster.death_chests[0].spawn_state.random_delay_byte == 0x30 and
			death_roster.roster.death_chests[0].spawn_state.random_hp_byte == 0x40,
			"death chest replacement consumes spawnNPC's two RNG bytes after the source reward roll")
		var replaced: Dictionary = death_roster.roster.replace_dynamic_death_chest(7, Callable(self, "_source_pixels"))
		var empty_chest: RefCounted = death_roster.roster.death_chests[0] if death_roster.roster.death_chests.size() == 1 else null
		_check(replaced.ok and empty_chest != null and empty_chest.actor_id == 0x0f and
			empty_chest.object_id == 7 and empty_chest.runtime_slot == 0 and
			empty_chest.position == Vector3(73.5, 0.0, 43.0) and empty_chest.open_script_index == -1 and
			empty_chest.collision_flags == 0xa9 and empty_chest.spawn_state.random_delay_byte == 0x50 and
			empty_chest.spawn_state.random_hp_byte == 0x60,
			"empty-chest conversion frees and recreates the source object/runtime pair at the same tile")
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
	return {0x10: _definition(0x10, 0x91, 0x0438), 0x0c: _definition(0x0c, 0x87, 0),
		0x0f: _definition(0x0f, 0xa9, 0)}

func _definition(actor_id: int, collision: int, chest_script_index: int) -> Dictionary:
	return {"ok": true, "actor_id": actor_id, "stat_table_index": 0,
		"record_bytes": _record(24, {0: collision, 1: 0, 22: chest_script_index & 0xff,
			23: chest_script_index >> 8}), "behavior_bytes": PackedByteArray([0, 0, 0, 0]),
		"unknown_bytes": PackedByteArray([0, 0, 0, 0, 0, 0]), "chest_script_index": chest_script_index,
		"source": {"cpu_address": 0x5F5A + actor_id * 24}}

func _stats() -> Dictionary:
	return {0: {"ok": true, "record_bytes": _record(14, {0: 6, 1: 1}), "projectile_type": 0,
		"physical_defense": 0, "weakness_mask": 0, "immunity_mask": 0,
		"touch_damage_elements": 0, "touch_damage": 0, "touch_status_effect": 0,
		"experience": 0, "gold": 0,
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

func _source_pixels(_position: Vector3) -> Vector2i:
	return Vector2i(56, 48)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
