extends SceneTree

const TileCollision = preload("res://godot/game/attack_object_tile_collision.gd")

var _checks := 0
var _failures: Array[String] = []
var _floor_calls := 0
var _reject_floor := false

func _init() -> void:
	var collision := TileCollision.new(_collision_data(0x0100), Callable(self, "_room_for_anchor"),
		Callable(self, "_floor_for_probe"))
	var allowed := collision.preflight(0x4a, Vector2i(48, 64), Vector3(72.0, 3.0, 43.0))
	_check(allowed.ok and allowed.allowed and allowed.source_tile == Vector2i(6, 7) and
		allowed.authored_probe == Vector3(73.5, 3.0, 43.5),
		"$4A adds $08, applies pixelToTilePosition, and maps the clamped source metatile into the anchor room")
	var before_source_reject := _floor_calls
	var source_blocked := TileCollision.new(_collision_data(0), Callable(self, "_room_for_anchor"),
		Callable(self, "_floor_for_probe")).preflight(0x4a, Vector2i(48, 64), Vector3(72.0, 3.0, 43.0))
	_check(source_blocked.ok and not source_blocked.allowed and source_blocked.reason == "mode_2" and
		_floor_calls == before_source_reject,
		"the source projectile collision class rejects before touching authored floor occupancy")
	_reject_floor = true
	var authored_blocked := collision.preflight(0x4a, Vector2i(48, 64), Vector3(72.0, 3.0, 43.0))
	_check(authored_blocked.ok and not authored_blocked.allowed and
		authored_blocked.reason == "authored_floor_occupancy",
		"a source-permitted projectile still respects the authored physical world")
	print("FFA attack-object tile collision self-test: %d checks run, %d failed" % [_checks, _failures.size()])
	if not _failures.is_empty():
		push_error("; ".join(_failures))
	quit(1 if not _failures.is_empty() else 0)

func _collision_data(attribute: int) -> Dictionary:
	var room := PackedByteArray()
	room.resize(80)
	var rooms: Array = []
	for _index in 256:
		rooms.append(room.duplicate())
	return {"metatile_attributes": PackedInt32Array([attribute]), "rooms": rooms}

func _room_for_anchor(_anchor: Vector3) -> Vector2i:
	return Vector2i(7, 5)

func _floor_for_probe(_from: Vector3, _probe: Vector3) -> Variant:
	_floor_calls += 1
	return null if _reject_floor else 3.0

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
