extends SceneTree

const Roster = preload("res://godot/app/native_npc_roster.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var parsed := Roster.parse_text("# comment\nactor rabite 7 76.125 3.0 43.9375 south\n" +
		"actor rabite 8 80.0 3.0 44.5 east\n")
	_check(parsed.ok and parsed.entries.size() == 2 and parsed.entries[1].direction ==
		Dispatcher.DIRECTION_EAST, "native actor roster parses authored aligned instances")
	var duplicate := Roster.parse_text("actor rabite 7 0 0 0 south\nactor rabite 7 1 0 0 east\n")
	_check(not duplicate.ok, "native actor roster rejects duplicate runtime object IDs")
	var file_result := Roster.load_from_file()
	_check(file_result.ok and file_result.entries.size() == 6 and file_result.entries[0].object_id == 7 and
		file_result.entries[0].position.y == 0.0 and
		file_result.entries[3].kind == "goblin" and file_result.entries[4].kind == "jellyfish" and
		file_result.entries[5].kind == "swampman",
		"native actor roster loads the checked-in roster through both high-action families")
	var actor_ids := Roster.required_actor_ids(file_result.entries)
	_check(actor_ids.ok and actor_ids.actor_ids == [0x11, 0x12, 0x14, 0x15],
		"native actor roster exposes one sorted decoder dependency set")
	var unknown_ids := Roster.required_actor_ids([{"kind": "unknown"}])
	_check(not unknown_ids.ok, "native actor roster rejects an unmapped cache dependency")
	_check(Roster.validate_authored_floor(Vector3(4.0, 0.0, 4.0), Callable(self, "_zero_floor")).is_empty(),
		"native actor roster accepts an authored height equal to the gameplay floor")
	_check("disagrees" in Roster.validate_authored_floor(Vector3(4.0, 3.0, 4.0),
		Callable(self, "_zero_floor")), "native actor roster rejects a stale authored actor height")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

func _zero_floor(_from: Vector3, _destination: Vector3) -> float:
	return 0.0
