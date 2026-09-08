extends SceneTree

const PlayerShield = preload("res://godot/game/player_shield_block.gd")
const PlayerState = preload("res://godot/game/player_state.gd")
const Direction = preload("res://godot/game/object_collision_direction.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_test_shared_direction()
	_test_contact_gate()
	_test_projectile_gate()
	_test_invalid_inputs()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_shared_direction() -> void:
	var origin := Vector3(4.0, 0.0, 4.0)
	_check(Direction.between(origin, origin + Vector3.RIGHT, Direction.NORTH) == Direction.EAST,
		"shared collision direction reports the target to the east")
	_check(Direction.between(origin, origin + Vector3(-1.0, 0.0, -1.0), Direction.SOUTH) ==
		(Direction.WEST | Direction.NORTH), "equal axes preserve both diagonal direction bits")
	_check(Direction.between(origin, origin, Direction.SOUTH) == Direction.SOUTH,
		"same-position collision uses the source object's live direction")
	_check(Direction.between(origin, origin, 0x95) == 5 and
		Direction.between(origin, origin + Vector3.RIGHT, 0x95) == Direction.EAST,
		"source $03da masks the live direction byte and retains diagonal fallback")
	_check(Direction.reverse(Direction.EAST | Direction.NORTH) ==
		(Direction.WEST | Direction.SOUTH), "direction reversal preserves and reverses both axes")

func _test_contact_gate() -> void:
	var player := Vector3.ZERO
	var east_attacker := Vector3.RIGHT
	var blocked := PlayerShield.contact(player, PlayerState.Facing.EAST, east_attacker,
		Direction.WEST, 0x81, 0xC0, 0)
	_check(blocked.ok and blocked.shielded and blocked.collision_direction == Direction.EAST and
		blocked.element_overlap == 0x80, "frontal contact blocks only through the shared $80 element")
	var behind := PlayerShield.contact(player, PlayerState.Facing.WEST, east_attacker,
		Direction.WEST, 0x81, 0x80, 0)
	_check(behind.ok and not behind.shielded and not behind.directional,
		"contact behind the player's facing bypasses the shield")
	var wrong_element := PlayerShield.contact(player, PlayerState.Facing.EAST, east_attacker,
		Direction.WEST, 0x01, 0x01, 0)
	_check(wrong_element.ok and not wrong_element.shielded and wrong_element.element_overlap == 1,
		"contact overlap without bit $80 does not satisfy the source gate")
	var modal := PlayerShield.contact(player, PlayerState.Facing.EAST, east_attacker,
		Direction.WEST, 0x81, 0x80, 2)
	_check(modal.ok and not modal.shielded, "main game states two and above bypass contact shielding")
	var overlap := PlayerShield.contact(player, PlayerState.Facing.EAST, player,
		Direction.WEST, 0x80, 0x80, 0)
	_check(overlap.ok and overlap.shielded and overlap.collision_direction == Direction.EAST,
		"same-position contact reverses the hostile object's live direction before the player test")

func _test_projectile_gate() -> void:
	var player := Vector3.ZERO
	var west_projectile := Vector3.LEFT
	var blocked := PlayerShield.projectile(player, PlayerState.Facing.WEST, west_projectile,
		Direction.EAST, 0x83, 0x02, 0)
	_check(blocked.ok and blocked.shielded and blocked.element_overlap == 0x02,
		"projectiles block on any frontal shield/projectile element overlap")
	var no_overlap := PlayerShield.projectile(player, PlayerState.Facing.WEST, west_projectile,
		Direction.EAST, 0x81, 0x02, 0)
	_check(no_overlap.ok and not no_overlap.shielded,
		"projectiles outside the equipped shield mask reach damage")
	var empty_shield := PlayerShield.projectile(player, PlayerState.Facing.WEST, west_projectile,
		Direction.EAST, 0, 0, 0)
	_check(empty_shield.ok and not empty_shield.shielded,
		"an empty shield mask never blocks a projectile")

func _test_invalid_inputs() -> void:
	_check(not PlayerShield.contact(null, 0, Vector3.ZERO, Direction.EAST, 0x80, 0x80, 0).ok,
		"malformed shield positions are rejected")
	_check(not PlayerShield.projectile(Vector3.ZERO, 4, Vector3.ZERO,
		Direction.EAST, 1, 1, 0).ok, "player facings outside the cardinal index are rejected")
	_check(not PlayerShield.projectile(Vector3.ZERO, 0, Vector3.ZERO, 3, 1, 1, 0).ok,
		"non-cardinal hostile direction masks are rejected")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
