extends SceneTree

const Adapter = preload("res://godot/game/npc_collision_adapter.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var floor_query := Callable(self, "_floor_query")
	var east := Adapter.preflight(0xC4, 0x01, Vector3(4.0, 3.0, 4.0), 1, floor_query)
	_check(east.ok and east.allowed and east.nearest_8px == Vector2i(7, 6) and
		east.probe_8px == Vector2i(9, 6) and east.metatile_positions.size() == 2,
		"$5499 derives the east-facing nearest 8-pixel probe and its two metatiles")
	var south := Adapter.preflight(0xC4, 0x01, Vector3(4.0, 3.0, 4.0), 8, floor_query)
	_check(south.ok and south.allowed and south.probe_8px == Vector2i(7, 8),
		"$5499 preserves the south-facing signed offset transform")
	var no_collision := Adapter.preflight(0xC4, 0x00, Vector3(4.0, 3.0, 4.0), 1,
		Callable(self, "_rejecting_floor_query"))
	_check(no_collision.ok and no_collision.allowed and no_collision.reason == "no_collision_mode",
		"collision mode zero bypasses tile occupancy exactly as checkObjectTileCollisions does")
	var blocked_mode := Adapter.preflight(0xC4, 0x06, Vector3(4.0, 3.0, 4.0), 1, floor_query)
	_check(blocked_mode.ok and not blocked_mode.allowed and blocked_mode.reason == "blocked_collision_mode",
		"collision modes six and seven retain the evidenced unconditional block")
	var blocked_floor := Adapter.preflight(0xC4, 0x01, Vector3(4.0, 3.0, 4.0), 1,
		Callable(self, "_rejecting_floor_query"))
	_check(blocked_floor.ok and not blocked_floor.allowed and
		blocked_floor.reason == "authored_floor_occupancy",
		"nonzero collision modes consult authored occupancy instead of accepting a missing floor")
	var boundary := Adapter.preflight(0xD1, 0x01, Vector3(0.0, 3.0, 0.0), 2, floor_query)
	_check(boundary.ok and not boundary.allowed and boundary.reason == "playfield_boundary",
		"the 20x16 collision field rejects probes outside its bounded edge")
	var malformed := Adapter.preflight(0x90, 0x01, Vector3.ZERO, 1, floor_query)
	_check(not malformed.ok and "c4-$df" in malformed.error,
		"the adapter refuses action families outside its evidence-backed range")
	print("npc_collision_adapter_self_test: %d checks run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _rejecting_floor_query(_from: Vector3, _destination: Vector3) -> Variant:
	return null

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
