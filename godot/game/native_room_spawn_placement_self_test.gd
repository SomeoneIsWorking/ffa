extends SceneTree

const Placement = preload("res://godot/game/native_room_spawn_placement.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var land := Placement.new(_collision_data(0x0030), _definitions(), Vector2i(7, 5))
	var permitted := land.allow(0x10, Vector2i(6, 4), Vector2i(10, 8))
	var near_player := land.allow(0x10, Vector2i(6, 4), Vector2i(7, 5))
	_check(permitted.ok and permitted.allowed and near_player.ok and not near_player.allowed,
		"room placement preserves source collision before the four-tile player exclusion")
	var door := Placement.new(_collision_data(0), _definitions(), Vector2i(7, 5))
	var blocked_door := door.allow(0x10, Vector2i(6, 4), Vector2i(10, 8))
	_check(blocked_door.ok and not blocked_door.allowed and blocked_door.reason == "land",
		"map-$00 encoding-zero door path retains the source NPC type register")
	var water := Placement.new(_collision_data(0x0040), _definitions(), Vector2i(7, 5))
	var water_allowed := water.allow(0x11, Vector2i(6, 4), Vector2i(10, 8))
	_check(water_allowed.ok and water_allowed.allowed,
		"water NPC placement uses the source Y half-tile parity branch")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _collision_data(attribute: int) -> Dictionary:
	var attributes := PackedInt32Array([attribute])
	var room := PackedByteArray()
	room.resize(80)
	var rooms: Array = []
	for _index in 256:
		rooms.append(room.duplicate())
	return {"metatile_attributes": attributes, "rooms": rooms}

func _definitions() -> Dictionary:
	return {0x10: {"ok": true, "collision_byte": 0x91},
		0x11: {"ok": true, "collision_byte": 0x95}}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
