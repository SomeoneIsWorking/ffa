class_name FfaPlayerState
extends RefCounted

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const InputTracker = preload("res://godot/game/input_tracker.gd")
const AttackState = preload("res://godot/game/attack_state.gd")

## Guest-independent player state.  One call to tick is one FFA logic tick;
## scheduling real-time delta belongs to FfaFixedStepDriver.
enum Facing {
	EAST,
	WEST,
	NORTH,
	SOUTH,
}

const PLAYER_STEP: float = VoxelScale.VOXEL_SIZE

var position: Vector3
var facing: int = Facing.SOUTH
var runtime_direction_byte: int = 0x08
var walking: bool = false
var tick_count: int = 0
var last_input: RefCounted = InputFrame.new()
var attack: RefCounted = AttackState.new()

var _input_tracker: RefCounted = InputTracker.new()

func _init(start_position: Vector3 = Vector3.ZERO) -> void:
	position = start_position

## Samples the held joypad level, advances attack-edge state, and performs one
## deterministic movement tick.  floor_query(from, destination) must return a
## world-space floor height or null to reject the proposed step.
func tick(held_buttons: int, floor_query: Callable, attack_objects_active: bool = false,
		player_special_flags: int = 0) -> bool:
	var input_frame: RefCounted = _input_tracker.sample(held_buttons)
	return tick_frame(input_frame, floor_query, attack_objects_active, player_special_flags)

## Keep gameplay edge state synchronized while a modal owner consumes input without advancing a
## gameplay tick. Otherwise the menu-close button becomes a fresh attack on the following frame.
func synchronize_input(held_buttons: int) -> void:
	_input_tracker.reset(held_buttons)
	last_input = InputFrame.new(held_buttons & InputFrame.BUTTON_MASK, 0)

## Direct frame seam for deterministic tests and future input adapters.  The
## movement and attack rules are shared with tick; this is not a test duplicate.
func tick_frame(input_frame: RefCounted, floor_query: Callable, attack_objects_active: bool = false,
		player_special_flags: int = 0) -> bool:
	tick_count += 1
	walking = false
	last_input = input_frame
	var dispatch_requested: bool = attack.route_input(input_frame, attack_objects_active, player_special_flags)
	var direction: int = input_frame.direction_by_priority()
	if direction == InputFrame.Direction.NONE:
		return dispatch_requested

	var destination := position
	match direction:
		InputFrame.Direction.EAST:
			facing = Facing.EAST
			destination.x += PLAYER_STEP
		InputFrame.Direction.WEST:
			facing = Facing.WEST
			destination.x -= PLAYER_STEP
		InputFrame.Direction.NORTH:
			facing = Facing.NORTH
			destination.z -= PLAYER_STEP
		InputFrame.Direction.SOUTH:
			facing = Facing.SOUTH
			destination.z += PLAYER_STEP
	var direction_byte := 1 << facing

	if not floor_query.is_valid():
		push_error("FfaPlayerState.tick requires a valid floor query")
		return dispatch_requested
	var floor_value: Variant = floor_query.call(position, destination)
	if floor_value == null:
		runtime_direction_byte = 0x10 | direction_byte
		return dispatch_requested
	position = Vector3(destination.x, float(floor_value), destination.z)
	runtime_direction_byte = 0x90 | direction_byte
	walking = true
	return dispatch_requested

func apply_shield_contact_direction(value: int) -> bool:
	if value < 0 or value > 0xFF or (value & 0x0F) != (1 << facing):
		return false
	runtime_direction_byte = value
	return true

## Applies playerCollisionHandling's already-resolved script-on-touch position at the session
## boundary. The pure source helper owns collision arithmetic; PlayerState keeps its spatial and
## facing invariants together.
func apply_script_touch(position_value: Variant, direction_value: int) -> bool:
	if not position_value is Vector3 or not position_value.is_finite() or direction_value < 1 or \
			direction_value > 8 or (direction_value & (direction_value - 1)) != 0:
		return false
	var facing_value: int
	match direction_value:
		0x01:
			facing_value = Facing.EAST
		0x02:
			facing_value = Facing.WEST
		0x04:
			facing_value = Facing.NORTH
		0x08:
			facing_value = Facing.SOUTH
		_:
			return false
	position = position_value
	return set_facing(facing_value)

## Applies moveGridlessObject's accepted target position. Unlike normal directional input, a
## gridless source object may carry multiple low direction bits (for example the flying sword's
## `$65` control); presentation keeps the first source-priority axis while runtime state retains
## the complete source direction byte with bit 7 cleared.
func apply_gridless_position(position_value: Variant, direction_value: int, floor_query: Callable) -> bool:
	if not position_value is Vector3 or not position_value.is_finite() or not floor_query.is_valid():
		return false
	var direction_mask := direction_value & 0x0f
	var facing_value := _facing_from_direction_mask(direction_mask)
	if facing_value < 0:
		return false
	var floor_value: Variant = floor_query.call(position, position_value)
	if floor_value == null:
		return false
	position = Vector3(position_value.x, float(floor_value), position_value.z)
	facing = facing_value
	runtime_direction_byte = direction_value & 0x7f
	walking = false
	return true

func set_facing(value: int) -> bool:
	if value < Facing.EAST or value > Facing.SOUTH:
		return false
	facing = value
	runtime_direction_byte = 1 << facing
	return true

func _facing_from_direction_mask(direction_mask: int) -> int:
	if (direction_mask & 0x01) != 0:
		return Facing.EAST
	if (direction_mask & 0x02) != 0:
		return Facing.WEST
	if (direction_mask & 0x04) != 0:
		return Facing.NORTH
	if (direction_mask & 0x08) != 0:
		return Facing.SOUTH
	return -1

func finish_attack_dispatch(dispatcher_returned_nonzero: bool) -> int:
	return attack.finish_dispatch(dispatcher_returned_nonzero)
