extends SceneTree

const Coordinates = preload("res://godot/game/native_room_spawn_coordinates.gd")
const Topology = preload("res://godot/world/authored_world_topology.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var position := Coordinates.to_authored_xz(Vector2i(7, 5), Vector2i(6, 4))
	_check(position.ok and position.runtime_tile == Vector2i(7, 6) and
		position.position_xz == Vector2(73.5, 43.0),
		"createObject's +1/+2 raw-tile conversion maps source tile 6,4 to its runtime pixels")
	var edge := Coordinates.to_authored_xz(Vector2i(7, 5), Vector2i(18, 13))
	_check(edge.ok and edge.position_xz == Vector2(79.5, 47.5),
		"the final raw tile that survives createObject maps to the authored half-cell edge")
	var topology = Topology.load_from_directory("res://data/diorama/terrain", 0)
	if topology != null and position.ok:
		var source_pixels: Variant = topology.source_pixel_position(
			Vector3(position.position_xz.x, 0.0, position.position_xz.y))
		_check(source_pixels == Vector2i(56, 48),
			"topology's source-pixel projection inverts createObject's runtime conversion")
	else:
		_check(false, "authored topology loads for coordinate round-trip verification")
	_check(not Coordinates.to_authored_xz(Vector2i(-1, 0), Vector2i(2, 2)).ok and
		not Coordinates.to_authored_xz(Vector2i(0, 0), Vector2i(19, 13)).ok,
		"spawn conversion rejects rooms and raw tiles that cannot survive createObject")
	var runtime_position := Coordinates.runtime_pixels_to_authored_xz(Vector2i(7, 5), Vector2i(56, 48))
	_check(runtime_position.ok and runtime_position.position_xz == Vector2(73.5, 43.0),
		"runtime source pixels project directly without applying the spawn-only offset twice")
	_check(not Coordinates.runtime_pixels_to_authored_xz(Vector2i(7, 5), Vector2i(160, 48)).ok,
		"runtime projection refuses wrapped pixels outside the active source room")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
