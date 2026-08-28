class_name FfaVoxelScale
extends RefCounted

## The one world density used by the native Godot game.
##
## A Game Boy metatile is one world unit and contains sixteen source pixels.  The
## native player therefore advances exactly one voxel per fixed logic tick.
const VOXELS_PER_CELL: int = 16
const VOXEL_SIZE: float = 1.0 / float(VOXELS_PER_CELL)

static func is_aligned(value: float) -> bool:
	return is_equal_approx(value / VOXEL_SIZE, round(value / VOXEL_SIZE))

static func snap(value: float) -> float:
	return round(value / VOXEL_SIZE) * VOXEL_SIZE
