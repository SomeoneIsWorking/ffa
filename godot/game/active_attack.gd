class_name FfaActiveAttack
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## The attack-frame table stores normal holding streams at indices 0..3 and normal standing streams
## at 4..7, in east, west, north, south order. Special streams are retained by the asset decoder but
## are not selected by this normal attack owner until the corresponding player state is ported.
const NORMAL_STANDING_STREAM_BASE: int = 4
const NORMAL_HOLDING_STREAM_BASE: int = 0
const FACING_COUNT: int = 4

var definition: Dictionary = {}
var facing: int = 0
var source_position: Vector3 = Vector3.ZERO
var current_source_position: Vector3 = Vector3.ZERO
var current_record: Dictionary = {}
var current_step: int = -1
var speed_timer: int = 0
var active: bool = false

var _records: Array[Dictionary] = []

## FFA's attackSwordFrame1 stores normal holding streams at 0..3 and normal standing streams at
## 4..7, both in east, west, north, south order. Special streams are deliberately not selected by
## this normal attack owner yet.
static func normal_stream_index(attack_facing: int, holding_direction: bool) -> int:
	if attack_facing < 0 or attack_facing >= FACING_COUNT:
		return -1
	return (NORMAL_HOLDING_STREAM_BASE if holding_direction else NORMAL_STANDING_STREAM_BASE) + attack_facing

func begin(frame_definition: Dictionary, stream_records: Array[Dictionary], attack_facing: int,
		attack_source_position: Vector3) -> bool:
	if not frame_definition.get("ok", false) or attack_facing < 0 or attack_facing >= FACING_COUNT:
		return false
	if stream_records.is_empty() or int(frame_definition.get("speed_ticks", 0)) <= 0:
		return false
	definition = frame_definition
	facing = attack_facing
	source_position = attack_source_position
	_records = stream_records
	current_step = 0
	current_record = _records[0]
	current_source_position = _position_for_record(current_record)
	speed_timer = int(definition.speed_ticks)
	active = true
	return true

## Advances one FFA attack-update tick. The first record is installed by begin(), matching the
## ROM's timer initialization to one and immediate first-frame processing.
func tick() -> bool:
	if not active:
		return false
	if speed_timer > 0:
		speed_timer -= 1
	if speed_timer > 0:
		return false
	current_step += 1
	if current_step >= _records.size():
		active = false
		current_record = {}
		return true
	current_record = _records[current_step]
	current_source_position = _position_for_record(current_record)
	speed_timer = int(definition.speed_ticks)
	return true

func attack_probe() -> Dictionary:
	return {
		"object_id": int(definition.object_id),
		"collision_flags": int(definition.collision_flags),
		"range_pixels": int(definition.range_pixels),
		"position": current_source_position,
	}

func _position_for_record(record: Dictionary) -> Vector3:
	var source_x := int(record.source_x_offset) * VoxelScale.VOXEL_SIZE
	var source_y := int(record.source_y_offset) * VoxelScale.VOXEL_SIZE
	return source_position + Vector3(source_x, 0.0, source_y)
