class_name FfaFlyingSwordSpecial
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## Owns bank01's full-Will sword state-3/state-4 transition around the retained attack-object
## executor. Object stepping stays in FfaPlayerAttackObjects; this owner only decides when the
## reverse stream begins and where the player follows its selected flying sword.
enum Phase {
	INACTIVE,
	OUTBOUND,
	RETURNING,
	COMPLETE,
}

const CARDINAL_DIRECTIONS := [0x01, 0x02, 0x04, 0x08]
const TRAILING_DISTANCE := 16.0 * VoxelScale.VOXEL_SIZE

var phase := Phase.INACTIVE
var origin := Vector3.ZERO
var outbound_direction := 0
var return_direction := 0
var last_error := ""

func begin(player_position: Variant, player_direction: Variant) -> bool:
	last_error = ""
	if not player_position is Vector3 or not player_position.is_finite():
		return _fail("flying sword needs a finite player origin")
	if int(player_direction) not in CARDINAL_DIRECTIONS:
		return _fail("flying sword needs one player direction")
	origin = player_position
	outbound_direction = int(player_direction)
	return_direction = 0
	phase = Phase.OUTBOUND
	return true

## bank01:$4da1 reverses the player direction, then useSpecialAttack selects the next special
## holding stream from that direction before switching from game state $03 to $04.
func begin_return() -> Dictionary:
	if phase != Phase.OUTBOUND:
		return _result_error("flying sword return requires an outbound sword")
	return_direction = reverse_direction(outbound_direction)
	phase = Phase.RETURNING
	return {"ok": true, "direction": return_direction}

## bank01:$4d35 computes selected - player and then moves the player to the selected object's
## trailing side by exactly sixteen source pixels. The object direction decides that side.
func follow_target(selected_probe: Variant) -> Dictionary:
	if phase != Phase.RETURNING:
		return _result_error("flying sword follow requires the return phase")
	if not selected_probe is Dictionary:
		return _result_error("flying sword follow needs a selected object probe")
	var position: Variant = selected_probe.get("position", null)
	var source_direction := int(selected_probe.get("direction", 0))
	var direction_mask := source_direction & 0x0f
	if not position is Vector3 or not position.is_finite() or direction_mask == 0:
		return _result_error("flying sword selected object is invalid")
	var target: Vector3 = position
	if (direction_mask & 0x01) != 0:
		target.x -= TRAILING_DISTANCE
	elif (direction_mask & 0x02) != 0:
		target.x += TRAILING_DISTANCE
	elif (direction_mask & 0x04) != 0:
		target.z += TRAILING_DISTANCE
	else:
		target.z -= TRAILING_DISTANCE
	return {"ok": true, "position": target, "direction": source_direction}

## Once the return object disappears, bank01:$4cb1 makes one final gridless move toward the saved
## origin and completes the special regardless of that move's collision result.
func finish_return() -> Dictionary:
	if phase != Phase.RETURNING:
		return _result_error("flying sword completion requires the return phase")
	phase = Phase.COMPLETE
	return {"ok": true, "position": origin}

static func reverse_direction(direction: int) -> int:
	match direction:
		0x01:
			return 0x02
		0x02:
			return 0x01
		0x04:
			return 0x08
		0x08:
			return 0x04
	return 0

func _result_error(message: String) -> Dictionary:
	last_error = message
	return {"ok": false, "error": message}

func _fail(message: String) -> bool:
	last_error = message
	return false
