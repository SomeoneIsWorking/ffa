extends SceneTree

const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const Collision = preload("res://godot/game/npc_collision_adapter.gd")
var _checks := 0
var _failures := 0
var _queries := 0
var _allow := true
var _height_offset := 0.0

func _init() -> void:
	_test_stride_and_completion()
	_test_tiles_and_boundaries()
	_test_authored_floor()
	_test_invalid()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures else 0)

func _test_stride_and_completion() -> void:
	for backward in [false, true]:
		for direction in [1, 2, 4, 8, 5, 6, 9, 10]:
			var source := Vector2i(80, 80)
			var position := Vector3(5, 0, 5)
			var live_direction: int = direction
			var phase := 0
			_queries = 0
			for step in 4:
				var result := _step(backward, live_direction, phase, position, source, 2)
				_check(result.ok and not result.complete and result.action_result == (2 if step == 3 else 1),
					"stride two takes four source movement calls before grid completion")
				_check(result.has("tile_collision") == (step == 0),
					"only the aligned first call reaches the source tile query")
				position = result.position
				source = result.source_pixels
				live_direction = result.direction
				phase = result.action_result
				if step == 3:
					_check((int(result.object_direction_byte) & 0x80) == 0 and
						(not backward or result.object_direction_byte in [1, 2, 4, 8]),
						"aligned completion clears moving bit and backward restores prioritized facing")
			var terminal := _step(backward, live_direction, phase, position, source, 2)
			_check(terminal.ok and terminal.complete and terminal.position == position and
				terminal.preserve_object_direction and not terminal.has("tile_collision"),
				"phase two completes on the next due call without movement or tile work")
	var fast := _step(false, 1, 0, Vector3(5, 0, 5), Vector2i(80, 80), 9)
	_check(fast.ok and fast.source_pixels == Vector2i(89, 80),
		"explicit synthetic physical speed nine is not replaced by spawn stride two")
	var stationary := _step(false, 1, 0, Vector3(5, 0, 5), Vector2i(80, 80), 0)
	_check(stationary.ok and stationary.action_result == 2 and stationary.position == Vector3(5, 0, 5),
		"zero stride still returns the source aligned completion")

func _test_tiles_and_boundaries() -> void:
	_allow = false
	var blocked := _step(false, 5, 0, Vector3(5, 0, 5), Vector2i(80, 80), 2)
	_check(blocked.ok and blocked.action_result == 2 and blocked.object_direction_byte == 0x15 and
		blocked.source_pixels == Vector2i(80, 80), "blocked forward keeps low diagonal and animation bit")
	var backward := _step(true, 5, 0, Vector3(5, 0, 5), Vector2i(80, 80), 2)
	_check(backward.ok and backward.action_result == 2 and backward.object_direction_byte == 1,
		"blocked backward restores the source-priority axis")
	_queries = 0
	var unaligned := _step(false, 1, 1, Vector3(5, 0, 5), Vector2i(81, 80), 2)
	_check(unaligned.ok and unaligned.source_pixels == Vector2i(81, 80) and _queries == 1 and
		not unaligned.has("tile_collision") and unaligned.movement == "authored_obstruction",
		"unaligned motion still checks host-world obstruction without claiming a source tile query")
	_allow = true
	for edge in [{"source": Vector2i(152, 80), "direction": 1},
		{"source": Vector2i(8, 80), "direction": 2}, {"source": Vector2i(80, 16), "direction": 4},
		{"source": Vector2i(80, 128), "direction": 8}]:
		_queries = 0
		var result := _step(false, edge.direction, 0, Vector3(5, 0, 5), edge.source, 2)
		_check(result.ok and result.action_result == 2 and result.object_direction_byte == edge.direction and
			_queries == 0, "wrapper wall stop occurs before tile physics and retains only direction")
	var outside := _step(false, 1, 0, Vector3(5, 0, 5), Vector2i(153, 80), 2)
	_check(outside.ok and outside.source_pixels == Vector2i(155, 80),
		"source boundary routine is a zero-distance test, not an outside-coordinate clamp")
	var extended := _step(false, 1, 0, Vector3(5, 0, 5), Vector2i(152, 80), 2, 0xD1)
	_check(extended.ok and extended.source_pixels == Vector2i(154, 80),
		"collision bit40 extends the source playfield edge by eight pixels")
	var negative := Collision.query_tiles(Vector2i(-2, -2), 0x91, Vector3(5, 0, 5), Callable(self, "_floor"))
	_check(negative.ok and negative.metatile_positions == [Vector2i.ZERO, Vector2i.ZERO],
		"source attribute lookup clamps both negative byte coordinates before metatile conversion")
	var beyond := Collision.query_tiles(Vector2i(20, 16), 0x91, Vector3(5, 0, 5), Callable(self, "_floor"))
	_check(beyond.ok and beyond.metatile_positions == [Vector2i(9, 7), Vector2i(9, 7)],
		"positive out-of-room feet samples clamp to the final source metatile")

func _test_authored_floor() -> void:
	_height_offset = 0.5
	var source := Vector2i(81, 80)
	var raised := _step(false, 1, 1, Vector3(5, 2, 5), source, 2)
	_check(raised.ok and raised.position == Vector3(5.125, 2.5, 5) and
		not raised.has("tile_collision"), "mid-grid movement follows a raised authored floor")
	var rising := _step(false, 1, 1, raised.position, raised.source_pixels, 2)
	_check(rising.ok and rising.position == Vector3(5.25, 3, 5),
		"successive authored floor samples preserve slope continuity")
	_height_offset = 0
	_allow = false
	var blocked := _step(true, 2, 1, Vector3(5, 0, 5), source, 2)
	_check(blocked.ok and blocked.action_result == 2 and blocked.object_direction_byte == 1 and
		blocked.position == Vector3(5, 0, 5) and not blocked.has("tile_collision"),
		"mid-grid authored obstruction preserves position and restores backward facing")
	_allow = true

func _test_invalid() -> void:
	for invalid in [null, -1, 256, "2"]:
		_queries = 0
		var result := _step(false, 1, 0, Vector3.ZERO, Vector2i(80, 80), invalid)
		_check(not result.ok and _queries == 0, "missing or invalid explicit stride fails before callbacks")

func _step(backward: bool, direction: int, phase: int, position: Vector3, source: Vector2i,
		stride: Variant, flags: int = 0x91) -> Dictionary:
	return Dispatcher.dispatch(5 if backward else 4, direction, phase, position,
		Callable(self, "_floor"), {"actor_source": source, "object_speed": stride, "collision_flags": flags})

func _floor(_from: Vector3, destination: Vector3) -> Variant:
	_queries += 1
	return destination.y + _height_offset if _allow else null

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL " + description)
