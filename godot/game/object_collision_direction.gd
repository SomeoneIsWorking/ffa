class_name FfaObjectCollisionDirection
extends RefCounted

## Shared semantic port of checkObjectsCollisionDirection at bank00:$039a. The routine swaps B/C
## before subtracting coordinates, so despite its disassembly comment it returns the original
## target's direction toward the original interacting object. Callers express that explicitly by
## passing source/target positions in the direction they need.

const EAST: int = 0x01
const WEST: int = 0x02
const NORTH: int = 0x04
const SOUTH: int = 0x08
const CARDINAL_DIRECTIONS: Array[int] = [EAST, WEST, NORTH, SOUTH]

static func between(source_position: Variant, target_position: Variant,
		same_position_direction: int) -> int:
	if not source_position is Vector3 or not target_position is Vector3:
		return 0
	if same_position_direction < 0 or same_position_direction > 0xFF:
		return 0
	var delta_x: float = target_position.x - source_position.x
	var delta_z: float = target_position.z - source_position.z
	if delta_x == 0.0 and delta_z == 0.0:
		return same_position_direction & 0x0F
	var horizontal := EAST if delta_x >= 0.0 else WEST
	var vertical := SOUTH if delta_z >= 0.0 else NORTH
	var x_distance := absf(delta_x)
	var z_distance := absf(delta_z)
	if x_distance == z_distance:
		return horizontal | vertical
	return horizontal if x_distance > z_distance else vertical

static func reverse(direction: int) -> int:
	var reversed := direction & 0x0F
	if (reversed & (EAST | WEST)) != 0:
		reversed ^= EAST | WEST
	if (reversed & (NORTH | SOUTH)) != 0:
		reversed ^= NORTH | SOUTH
	return reversed
