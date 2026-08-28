extends SceneTree

const ContactDamage = preload("res://godot/game/enemy_contact_damage.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_test_contact_reach()
	_test_player_hit_formula()
	_test_invalid_inputs()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_contact_reach() -> void:
	var player := Vector3.ZERO
	var edge := Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 8.0 * VoxelScale.VOXEL_SIZE)
	_check(ContactDamage.overlaps(player, edge), "eight-pixel contact edge is inclusive")
	_check(not ContactDamage.overlaps(player, edge + Vector3(VoxelScale.VOXEL_SIZE, 0.0, 0.0)),
		"contact beyond eight pixels is rejected")
	_check(ContactDamage.overlaps(player, Vector3(0.0, 1.0, 0.0)),
		"contact matching follows FFA's planar X/Z collision coordinates")

func _test_player_hit_formula() -> void:
	var minimum := ContactDamage.resolve(10, 10, 0)
	_check(minimum.ok and minimum.base_damage == 1 and minimum.random_contribution == 0 and
		minimum.damage == 1 and minimum.damage_timer == 0x3C,
		"playerHit clamps defense and keeps the mandatory one damage")
	var maximum := ContactDamage.resolve(10, 0, 0xFF)
	_check(maximum.ok and maximum.base_damage == 11 and maximum.random_contribution == 2 and
		maximum.damage == 13, "playerHit ports the high-byte random multiplication term")
	var over_defended := ContactDamage.resolve(0, 0xFF, 0xFF)
	_check(over_defended.ok and over_defended.base_damage == 1 and over_defended.damage == 1,
		"playerHit never produces a zero scalar after its mandatory increment")

func _test_invalid_inputs() -> void:
	var invalid_power := ContactDamage.resolve(-1, 0, 0)
	_check(not invalid_power.ok and "unsigned" in invalid_power.error,
		"negative touch power is rejected")
	var invalid_defense := ContactDamage.resolve(0, 0x100, 0)
	_check(not invalid_defense.ok and "unsigned" in invalid_defense.error,
		"defense above one byte is rejected")
	var invalid_random := ContactDamage.resolve(0, 0, 1.5)
	_check(not invalid_random.ok and "unsigned" in invalid_random.error,
		"non-byte random input is rejected")
	_check(not ContactDamage.overlaps(null, Vector3.ZERO), "malformed contact positions are rejected")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
