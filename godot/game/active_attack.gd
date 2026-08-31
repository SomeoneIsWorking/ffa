class_name FfaActiveAttack
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")

## The attack-frame table stores normal holding streams at indices 0..3, normal standing streams at
## 4..7, special holding streams at 8..11, and special standing streams at 12..15, in east, west,
## north, south order.
const NORMAL_STANDING_STREAM_BASE: int = 4
const NORMAL_HOLDING_STREAM_BASE: int = 0
const SPECIAL_HOLDING_STREAM_BASE: int = 8
const SPECIAL_STANDING_STREAM_BASE: int = 12
const FACING_COUNT: int = 4
const FACING_DIRECTION_MASKS: Array[int] = [0x01, 0x02, 0x04, 0x08]

var definition: Dictionary = {}
var facing: int = 0
var source_position: Vector3 = Vector3.ZERO
var current_source_position: Vector3 = Vector3.ZERO
var current_record: Dictionary = {}
var current_step: int = -1
var speed_timer: int = 0
var active: bool = false

var _records: Array[Dictionary] = []

## FFA's useEquippedWeaponOrItem selects a stream family from the Will bar state, then selects
## holding versus standing from the direction input level. The returned index matches the ROM's
## 16-pointer attack-frame layout.
static func stream_index(attack_facing: int, holding_direction: bool, special_attack: bool) -> int:
	if attack_facing < 0 or attack_facing >= FACING_COUNT:
		return -1
	var holding_base := SPECIAL_HOLDING_STREAM_BASE if special_attack else NORMAL_HOLDING_STREAM_BASE
	var standing_base := SPECIAL_STANDING_STREAM_BASE if special_attack else NORMAL_STANDING_STREAM_BASE
	return (holding_base if holding_direction else standing_base) + attack_facing

static func normal_stream_index(attack_facing: int, holding_direction: bool) -> int:
	return stream_index(attack_facing, holding_direction, false)

static func special_stream_index(attack_facing: int, holding_direction: bool) -> int:
	return stream_index(attack_facing, holding_direction, true)

func begin(frame_definition: Dictionary, attack_program: Dictionary, attack_facing: int,
		attack_source_position: Vector3) -> bool:
	if not frame_definition.get("ok", false) or attack_facing < 0 or attack_facing >= FACING_COUNT:
		return false
	var stream_records: Variant = attack_program.get("records", [])
	if not stream_records is Array:
		return false
	if stream_records.is_empty() or int(frame_definition.get("speed_ticks", 0)) <= 0:
		return false
	var normalized_records: Array[Dictionary] = []
	for record in stream_records:
		if not record is Dictionary:
			return false
		normalized_records.append(record)
	definition = frame_definition
	facing = attack_facing
	source_position = attack_source_position
	_records = normalized_records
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
		"direction": FACING_DIRECTION_MASKS[facing],
	}

func _position_for_record(record: Dictionary) -> Vector3:
	var source_x := int(record.source_x_offset) * VoxelScale.VOXEL_SIZE
	var source_y := int(record.source_y_offset) * VoxelScale.VOXEL_SIZE
	return source_position + Vector3(source_x, 0.0, source_y)
