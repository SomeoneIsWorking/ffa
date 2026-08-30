extends SceneTree

const Reaction = preload("res://godot/game/player_shield_contact_reaction.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_cardinal_outcomes()
	_test_preserved_bytes()
	_test_invalid_inputs()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_cardinal_outcomes() -> void:
	var cases := [
		[Reaction.DIRECTION_EAST, Vector2i(6, 0)],
		[Reaction.DIRECTION_WEST, Vector2i(-6, 0)],
		[Reaction.DIRECTION_NORTH, Vector2i(0, -6)],
		[Reaction.DIRECTION_SOUTH, Vector2i(0, 6)],
	]
	for test_case in cases:
		var direction: int = test_case[0]
		var result := Reaction.resolve(direction, direction, _reverse(direction), 0x91, 6, true)
		_check(result.ok and result.behavior_delay == 1 and result.damage_timer == 1 and
			result.target_collision_flags == 0xB1 and result.push_direction == (0x80 | direction) and
			result.target_direction == (0x90 | direction) and result.player_direction == (0x40 | direction) and
			result.source_delta == test_case[1],
			"successful shield push preserves the complete $469b-$46d0 transition for direction $%02x" % direction)

func _test_preserved_bytes() -> void:
	var blocked := Reaction.resolve(Reaction.DIRECTION_EAST, 0x91, Reaction.DIRECTION_WEST,
		0x97, 9, false)
	_check(blocked.ok and blocked.target_collision_flags == 0xB7 and
		blocked.target_direction == Reaction.DIRECTION_WEST and blocked.player_direction == 0x91 and
		blocked.source_delta == Vector2i.ZERO,
		"blocked pushes keep directions and position while preserving collision low bits")
	var succeeded := Reaction.resolve(Reaction.DIRECTION_EAST, 0x91, Reaction.DIRECTION_WEST,
		0x91, 6, true)
	_check(succeeded.ok and succeeded.player_direction == 0xD1,
		"successful pushes preserve existing player direction high bits before setting bit $40")

func _test_invalid_inputs() -> void:
	_check(not Reaction.resolve(3, 3, 1, 0x91, 6, true).ok,
		"diagonal player directions are rejected")
	_check(not Reaction.resolve(1, 2, 1, 0x91, 6, true).ok,
		"player object/facing direction disagreement is rejected")
	_check(not Reaction.resolve(1, 1, 0, 0x91, 6, true).ok,
		"target bytes without a cardinal direction are rejected")
	_check(not Reaction.resolve(1, 1, 2, 0x100, 6, true).ok,
		"bytes outside the unsigned range are rejected")

func _reverse(direction: int) -> int:
	match direction:
		Reaction.DIRECTION_EAST:
			return Reaction.DIRECTION_WEST
		Reaction.DIRECTION_WEST:
			return Reaction.DIRECTION_EAST
		Reaction.DIRECTION_NORTH:
			return Reaction.DIRECTION_SOUTH
		_:
			return Reaction.DIRECTION_NORTH

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
